import AppKit
import ApplicationServices

/// 参与扫描的 App 快照。
///
/// `NSWorkspace` 只能在主线程用，AX 调用会阻塞，所以先在主线程把需要的事实取成纯值，
/// 再交给后台队列并行读取，避免在后台线程碰 AppKit。
struct MenuBarRunningApp: Hashable, Sendable {
    let pid: pid_t
    let bundleID: String
    let name: String?
}

/// 通过辅助功能读取各进程的菜单栏图标（macOS 27）。
///
/// macOS 27 把图标统一画在 `MenuBarAgent` 进程里，`CGWindowList` 不再描述它们；
/// 每个进程通过 `AXExtrasMenuBar` 发布自己的图标。AX 调用可能被卡住的进程拖住，
/// 因此放到独立队列并行读，并对每个进程设置 0.25 s 消息超时。
enum MenuBarItemInventory {
    struct Item: Hashable, Sendable {
        let bundleID: String
        /// 触发 CoreGraphics 之外同时保留 App 名称，省得列表再查一次 NSWorkspace。
        let appName: String?
        let title: String?
        let frame: CGRect
    }

    struct Scan: Sendable {
        let items: [Item]
        let duration: TimeInterval
        /// 读取耗时超过消息超时（可能卡住）的 App，仅用于诊断。
        let unresponsive: [String]
        let appCount: Int

        var itemCounts: [String: Int] {
            items.reduce(into: [String: Int]()) { $0[$1.bundleID, default: 0] += 1 }
        }
    }

    private static let queue = DispatchQueue(
        label: "com.qoder.menutools.menu-bar-inventory", qos: .userInitiated
    )
    private static let messagingTimeout: Float = 0.25

    // MARK: 主线程取快照

    @MainActor
    static func runningApps() -> [MenuBarRunningApp] {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        var seen = Set<pid_t>()
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.processIdentifier != selfPID,
                  let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty,
                  seen.insert(app.processIdentifier).inserted else { return nil }
            return MenuBarRunningApp(
                pid: app.processIdentifier, bundleID: bundleID, name: app.localizedName
            )
        }
    }

    @MainActor
    static func apps(forBundleIDs bundleIDs: Set<String>) -> [MenuBarRunningApp] {
        bundleIDs.compactMap { bundleID in
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
                return nil
            }
            return MenuBarRunningApp(
                pid: app.processIdentifier, bundleID: bundleID, name: app.localizedName
            )
        }
    }

    @MainActor
    static func menuBarAgentPID() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: menuBarAgentBundleID)
            .first?.processIdentifier
    }

    // MARK: 扫描

    static func scan(_ apps: [MenuBarRunningApp]) async -> Scan {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: scanSync(apps)) }
        }
    }

    static func scanSync(_ apps: [MenuBarRunningApp]) -> Scan {
        let start = Date()
        let collector = Collector()
        DispatchQueue.concurrentPerform(iterations: apps.count) { index in
            let app = apps[index]
            let began = Date()
            let found = items(of: app) ?? []
            let slow = Date().timeIntervalSince(began) > Double(messagingTimeout) ? app.bundleID : nil
            collector.add(found, slow: slow)
        }
        let (collected, unresponsive) = collector.result
        return Scan(
            items: collected.sorted { $0.frame.minX < $1.frame.minX },
            duration: Date().timeIntervalSince(start),
            unresponsive: unresponsive,
            appCount: apps.count
        )
    }

    /// 只统计指定 App 的图标数，用于校验断言是否真的生效（不扫描全量，快很多）。
    static func itemCounts(_ apps: [MenuBarRunningApp]) async -> [String: Int] {
        await withCheckedContinuation { continuation in
            queue.async {
                var counts = [String: Int]()
                for app in apps {
                    counts[app.bundleID] = items(of: app)?.count ?? 0
                }
                continuation.resume(returning: counts)
            }
        }
    }

    /// MenuBarAgent 自己发布的就是系统图标（时钟、电量、Wi‑Fi……）的帧，用于点击转发。
    static func systemItemFrames(pid: pid_t) async -> [CGRect] {
        await withCheckedContinuation { continuation in
            queue.async {
                let frames = items(ofPID: pid)?.map(\.frame).filter { $0.width > 0 } ?? []
                continuation.resume(returning: frames)
            }
        }
    }

    // MARK: AX 读取

    private static func items(of app: MenuBarRunningApp) -> [Item]? {
        items(ofPID: app.pid)?.map { item in
            Item(bundleID: app.bundleID, appName: app.name, title: item.title, frame: item.frame)
        }
    }

    private static func items(ofPID pid: pid_t) -> [Item]? {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        guard let bar: AXUIElement = attribute(element, "AXExtrasMenuBar"),
              let children: [AXUIElement] = attribute(bar, kAXChildrenAttribute) else {
            return nil
        }
        return children.map { child in
            let title: String? = attribute(child, kAXTitleAttribute)
                ?? attribute(child, kAXDescriptionAttribute)
            return Item(
                bundleID: "",
                appName: nil,
                title: title.flatMap { $0.isEmpty ? nil : $0 },
                frame: frame(of: child) ?? .zero
            )
        }
    }

    private static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value as? T
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position: AXValue = attribute(element, kAXPositionAttribute),
              let size: AXValue = attribute(element, kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position, .cgPoint, &origin)
        AXValueGetValue(size, .cgSize, &extent)
        return CGRect(origin: origin, size: extent)
    }

    /// `concurrentPerform` 的并行结果收集器。
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [Item] = []
        private var slow: [String] = []

        func add(_ found: [Item], slow bundleID: String?) {
            lock.withLock {
                items += found
                if let bundleID { slow.append(bundleID) }
            }
        }

        var result: ([Item], [String]) {
            lock.withLock { (items, slow.sorted()) }
        }
    }
}
