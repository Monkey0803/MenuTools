//  通过 macOS 27 的系统开关「在菜单栏中显示」隐藏图标（原生方式）。
//  规则与调用方式移植自 Bar27（GPLv3）的 NativeAllowListBackend；上游改编自 Ice PR #995
//  （NativeAllowListConcealer27.swift，GPLv3）。
//
//  MenuBarAgent 把这个开关存在 `group.com.apple.controlcenter` 的 `trackedApplications`
//  偏好里。必须走 CoreFoundation 的「带容器」私有调用：`defaults write` 不会唤醒 MenuBarAgent。
//  相比断言：系统图标点击保持原样，不需要点击转发；代价是需要完整磁盘访问。

import AppKit

@MainActor
enum MenuBarNativeBackend {
    enum Failure: Error, CustomStringConvertible {
        case unavailable
        case unreadable
        case notSynchronized

        var description: String {
            switch self {
            case .unavailable: return L("menuBar.organizer.error.cfprefsUnavailable")
            case .unreadable: return L("menuBar.organizer.error.preferenceUnreadable")
            case .notSynchronized: return L("menuBar.organizer.error.preferenceNotSynchronized")
            }
        }
    }

    private static var recordedKey: String { SettingsKey.menuBarNativeDisallowed }

    /// 本功能关掉、尚未恢复的 App；写在 UserDefaults 里，便于崩溃后下次启动时恢复。
    static var recorded: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: recordedKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: recordedKey) }
    }

    static var isAvailable: Bool { (try? read()) != nil }

    static let plistURL = URL(
        fileURLWithPath: NSHomeDirectory()
            + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist"
    )

    /// 直接读受保护的 plist 会触发系统「想访问其他 App 的数据」授权提示。
    static func requestAccess() {
        _ = try? Data(contentsOf: plistURL)
    }

    static func states() throws -> [String: Bool] {
        MenuBarTrackedApplications.allowedStates(in: try read())
    }

    /// 本 App 在系统开关里是否仍被允许（用户可能自己在系统设置里关掉了它）。
    static func selfAllowed() -> Bool? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        return (try? states())?[bundleID]
    }

    /// 显式把本 App 在系统开关里打开（只在用户点击「修复」时调用，不静默篡改用户选择）。
    @discardableResult
    static func allowSelf() throws -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        var array = try read()
        let result = MenuBarTrackedApplications.settingAllowed(true, for: [bundleID], in: array)
        guard !result.changed.isEmpty else { return false }
        array = result.array
        try write(array)
        recorded = recorded.subtracting([bundleID])
        return true
    }

    /// 关掉 `concealed` 里的 App（按图标真正归属的 bundleID），并恢复本功能此前关掉的。
    /// 返回系统开关尚未跟踪的 App（系统元素，或图标还没创建），由调用方决定是否回退断言。
    @discardableResult
    static func apply(concealed: Set<String>) throws -> Set<String> {
        var array = try read()
        let states = MenuBarTrackedApplications.allowedStates(in: array)

        var keys = Set<String>()
        var untracked = Set<String>()
        for bundleID in concealed {
            if let key = MenuBarTrackedApplications.trackedKey(
                for: bundleID, states: states, containers: containingBundleIDs(of: bundleID)
            ) {
                keys.insert(key)
            } else {
                untracked.insert(bundleID)
            }
        }
        let concealedKeys = keys
        let plan = MenuBarNativeTogglePlan.make(
            concealed: concealedKeys, states: states, recorded: recorded
        )

        // 先记账再写偏好：两步之间崩溃时，下次启动仍能把自己关掉的开关打开。
        recorded = recorded.union(plan.toDisallow)
        let off = MenuBarTrackedApplications.settingAllowed(false, for: plan.toDisallow, in: array)
        let on = MenuBarTrackedApplications.settingAllowed(true, for: plan.toAllow, in: off.array)
        array = on.array
        if !off.changed.isEmpty || !on.changed.isEmpty {
            try write(array)
            if !off.changed.isEmpty {
                NSLog("[MenuBarOrganizer] native switch disabled: %@", off.changed.sorted().joined(separator: " "))
            }
            if !on.changed.isEmpty {
                NSLog("[MenuBarOrganizer] native switch restored: %@", on.changed.sorted().joined(separator: " "))
            }
        }

        let final = MenuBarTrackedApplications.allowedStates(in: array)
        // 记账收敛为「确实被关着」的项，避免 recorded 无限增长。
        recorded = recorded.intersection(concealedKeys).filter { final[$0] == false }
        return untracked
    }

    /// 恢复本功能关掉过的全部开关（启动、停用插件、「全部显示」）。
    static func releaseAll() {
        guard !recorded.isEmpty else { return }
        do {
            try apply(concealed: [])
        } catch {
            NSLog("[MenuBarOrganizer] failed to restore native switch: %@", String(describing: error))
        }
    }

    /// 图标归属的容器 App（`Main.app/Contents/Helpers/Helper.app` → [Main.app, …]），由内向外。
    static func containingBundleIDs(of bundleID: String) -> [String] {
        let runningURL = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first?.bundleURL
        guard var url = runningURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return []
        }
        var result = [String]()
        while url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
            if url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier {
                result.append(id)
            }
        }
        return result
    }

    // MARK: 带容器的 CoreFoundation 偏好调用

    private typealias CopyWithContainer = @convention(c) (
        CFString, CFString, CFString, CFString, CFString
    ) -> Unmanaged<CFPropertyList>?
    private typealias SetWithContainer = @convention(c) (
        CFString, CFPropertyList?, CFString, CFString, CFString, CFString
    ) -> Void
    private typealias SynchronizeWithContainer = @convention(c) (
        CFString, CFString, CFString, CFString
    ) -> Bool

    private static let calls: (copy: CopyWithContainer, set: SetWithContainer, sync: SynchronizeWithContainer)? = {
        guard let handle = dlopen(
            "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_NOW
        ),
            let copy = dlsym(handle, "_CFPreferencesCopyValueWithContainer"),
            let set = dlsym(handle, "_CFPreferencesSetValueWithContainer"),
            let sync = dlsym(handle, "_CFPreferencesSynchronizeWithContainer") else { return nil }
        return (
            unsafeBitCast(copy, to: CopyWithContainer.self),
            unsafeBitCast(set, to: SetWithContainer.self),
            unsafeBitCast(sync, to: SynchronizeWithContainer.self)
        )
    }()

    private static let preferenceKey = "trackedApplications" as CFString
    private static let applicationID = "group.com.apple.controlcenter" as CFString
    private static var container: CFString {
        (NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter") as CFString
    }

    private static func read() throws -> [Any] {
        guard let calls else { throw Failure.unavailable }
        guard let value = calls.copy(
            preferenceKey, applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container
        )?.takeRetainedValue(),
            let data = value as? Data,
            let array = MenuBarTrackedApplications.decode(data) else {
            throw Failure.unreadable
        }
        return array
    }

    private static func write(_ array: [Any]) throws {
        guard let calls else { throw Failure.unavailable }
        calls.set(
            preferenceKey,
            try MenuBarTrackedApplications.encode(array) as CFData,
            applicationID,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost,
            container
        )
        guard calls.sync(applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container) else {
            throw Failure.notSynchronized
        }
    }
}
