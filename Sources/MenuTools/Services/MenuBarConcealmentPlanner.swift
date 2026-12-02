import CoreGraphics
import Foundation

/// 一次「把布局翻译成隐藏动作」的结果。
///
/// 断言按允许名单工作：`allowedBundleIDs` 之外的 App 都会被 MenuBarAgent 藏起来。
/// `nil` 表示不需要断言（没有任何要隐藏的 App）。
struct MenuBarConcealmentPlan: Equatable, Sendable {
    let allowedBundleIDs: [String]
    let concealedBundleIDs: [String]
}

enum MenuBarConcealmentPlanner {
    /// - Parameters:
    ///   - runningBundleIDs: 当前运行的 App。断言是允许名单，应用启动后必须重新规划，
    ///     否则新启动的 App 会不在名单里被误藏。
    ///   - selfBundleID: MenuTools 自己必须始终允许，否则面板和设置页会一起消失。
    static func plan(
        layout: MenuBarLayout,
        state: MenuBarRevealState,
        runningBundleIDs: Set<String>,
        selfBundleID: String
    ) -> MenuBarConcealmentPlan? {
        let candidates = runningBundleIDs.subtracting([selfBundleID, menuBarAgentBundleID])
        let concealed = candidates
            .filter { MenuBarConcealmentPolicy.isConcealed(layout.section(for: $0), in: state) }
        guard !concealed.isEmpty else { return nil }
        let allowed = runningBundleIDs.subtracting(concealed).union([selfBundleID])
        return MenuBarConcealmentPlan(
            allowedBundleIDs: allowed.sorted(),
            concealedBundleIDs: concealed.sorted()
        )
    }
}

enum MenuBarConcealmentPolicy {
    /// 某个分区在给定显示状态下是否应被隐藏。
    static func isConcealed(_ section: MenuBarItemSection, in state: MenuBarRevealState) -> Bool {
        switch state {
        case .collapsed: section != .visible
        case .revealed: section == .alwaysHidden
        case .revealedAll: false
        }
    }
}

/// 断言生效期间，MenuBarAgent 会吞掉落在系统图标（时钟、电量、Wi‑Fi……）上的点击，
/// 只有这些点击需要由我们截下来、临时撤断言、再重放。
enum MenuBarClickBridgeRule {
    static func shouldBridge(click: CGPoint, systemItemFrames: [CGRect], assertionActive: Bool) -> Bool {
        guard assertionActive else { return false }
        return systemItemFrames.contains { $0.insetBy(dx: -1, dy: -1).contains(click) }
    }
}

/// 自动重新隐藏：等延迟到点，且没有菜单正在展开、指针也不在菜单栏上。
enum MenuBarAutoRehideRule {
    static func shouldRehide(
        state: MenuBarRevealState,
        elapsed: TimeInterval,
        delay: TimeInterval,
        menuOpen: Bool,
        pointerInMenuBar: Bool
    ) -> Bool {
        state == .revealed && delay > 0 && elapsed >= delay && !menuOpen && !pointerInMenuBar
    }
}

/// 悬停在菜单栏空白处一段时间后显示一次；离开空白区后重新计时。
struct MenuBarDwellTrigger: Sendable {
    let threshold: TimeInterval
    private var since: Date?
    private var fired = false

    init(threshold: TimeInterval) {
        self.threshold = threshold
    }

    mutating func update(hovering: Bool, now: Date) -> Bool {
        guard hovering else {
            since = nil
            fired = false
            return false
        }
        let start = since ?? now
        since = start
        guard !fired, now.timeIntervalSince(start) >= threshold else { return false }
        fired = true
        return true
    }
}
