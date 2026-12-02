import CoreGraphics
import Foundation
import Testing
@testable import MenuTools

private let selfBundleID = "com.qoder.menutools"

private func selfLayout(hidden: [String], alwaysHidden: [String]) -> MenuBarLayout {
    var layout = MenuBarLayout()
    for id in hidden { layout.assign(id, to: .hidden) }
    for id in alwaysHidden { layout.assign(id, to: .alwaysHidden) }
    return layout
}

@Test("折叠时隐藏两个隐藏分区，展开时只保留始终隐藏，全部显示时不设断言")
func concealmentPlannerRespectsRevealState() throws {
    let layout = selfLayout(hidden: ["hidden.app"], alwaysHidden: ["always.app"])
    let running: Set<String> = ["hidden.app", "always.app", "visible.app", selfBundleID, menuBarAgentBundleID]

    let collapsed = try #require(MenuBarConcealmentPlanner.plan(
        layout: layout, state: .collapsed, runningBundleIDs: running, selfBundleID: selfBundleID
    ))
    #expect(collapsed.concealedBundleIDs == ["always.app", "hidden.app"])
    #expect(collapsed.allowedBundleIDs == [menuBarAgentBundleID, selfBundleID, "visible.app"].sorted())

    let revealed = try #require(MenuBarConcealmentPlanner.plan(
        layout: layout, state: .revealed, runningBundleIDs: running, selfBundleID: selfBundleID
    ))
    #expect(revealed.concealedBundleIDs == ["always.app"])
    #expect(revealed.allowedBundleIDs == [menuBarAgentBundleID, "hidden.app", selfBundleID, "visible.app"].sorted())

    #expect(MenuBarConcealmentPlanner.plan(
        layout: layout, state: .revealedAll, runningBundleIDs: running, selfBundleID: selfBundleID
    ) == nil)
}

@Test("没有可隐藏的应用时不设断言；自身与菜单栏服务永不进入隐藏名单")
func concealmentPlannerNeverConcealsSelfOrAgent() throws {
    #expect(MenuBarConcealmentPlanner.plan(
        layout: MenuBarLayout(), state: .collapsed,
        runningBundleIDs: ["a", selfBundleID], selfBundleID: selfBundleID
    ) == nil)

    let onlyReserved = selfLayout(hidden: [selfBundleID, menuBarAgentBundleID], alwaysHidden: [selfBundleID])
    #expect(MenuBarConcealmentPlanner.plan(
        layout: onlyReserved, state: .collapsed,
        runningBundleIDs: [selfBundleID, menuBarAgentBundleID], selfBundleID: selfBundleID
    ) == nil)

    // 已分区但未运行的应用不参与隐藏名单（断言按运行中的应用计算）
    let partiallyRunning = selfLayout(hidden: ["not.running"], alwaysHidden: [])
    #expect(MenuBarConcealmentPlanner.plan(
        layout: partiallyRunning, state: .collapsed,
        runningBundleIDs: ["live.app"], selfBundleID: selfBundleID
    ) == nil)
}

@Test("分区在不同显示状态下的可见性")
func concealmentPolicyMatchesRevealState() {
    #expect(MenuBarConcealmentPolicy.isConcealed(.visible, in: .collapsed) == false)
    #expect(MenuBarConcealmentPolicy.isConcealed(.hidden, in: .collapsed))
    #expect(MenuBarConcealmentPolicy.isConcealed(.alwaysHidden, in: .collapsed))
    #expect(MenuBarConcealmentPolicy.isConcealed(.hidden, in: .revealed) == false)
    #expect(MenuBarConcealmentPolicy.isConcealed(.alwaysHidden, in: .revealed))
    #expect(!MenuBarConcealmentPolicy.isConcealed(.hidden, in: .revealedAll))
    #expect(!MenuBarConcealmentPolicy.isConcealed(.alwaysHidden, in: .revealedAll))
}

@Test("只在断言生效且点击落在系统图标帧内时才转发")
func clickBridgeOnlyBridgesSystemItemsUnderAssertion() {
    let frames = [CGRect(x: 100, y: 0, width: 30, height: 24)]

    #expect(MenuBarClickBridgeRule.shouldBridge(
        click: CGPoint(x: 110, y: 10), systemItemFrames: frames, assertionActive: true
    ))
    #expect(!MenuBarClickBridgeRule.shouldBridge(
        click: CGPoint(x: 110, y: 10), systemItemFrames: frames, assertionActive: false
    ))
    #expect(!MenuBarClickBridgeRule.shouldBridge(
        click: CGPoint(x: 200, y: 10), systemItemFrames: frames, assertionActive: true
    ))
    // 图标边缘 1pt 容错
    #expect(MenuBarClickBridgeRule.shouldBridge(
        click: CGPoint(x: 99, y: 10), systemItemFrames: frames, assertionActive: true
    ))
    #expect(!MenuBarClickBridgeRule.shouldBridge(
        click: CGPoint(x: 90, y: 10), systemItemFrames: [], assertionActive: true
    ))
}

@Test("自动重隐要等到延迟到点，且没有菜单打开、指针不在菜单栏")
func autoRehideWaitsForDelayAndInteraction() {
    #expect(MenuBarAutoRehideRule.shouldRehide(
        state: .revealed, elapsed: 11, delay: 10, menuOpen: false, pointerInMenuBar: false
    ))
    #expect(!MenuBarAutoRehideRule.shouldRehide(
        state: .revealed, elapsed: 9, delay: 10, menuOpen: false, pointerInMenuBar: false
    ))
    #expect(!MenuBarAutoRehideRule.shouldRehide(
        state: .revealed, elapsed: 11, delay: 10, menuOpen: true, pointerInMenuBar: false
    ))
    #expect(!MenuBarAutoRehideRule.shouldRehide(
        state: .revealed, elapsed: 11, delay: 10, menuOpen: false, pointerInMenuBar: true
    ))
    #expect(!MenuBarAutoRehideRule.shouldRehide(
        state: .collapsed, elapsed: 11, delay: 10, menuOpen: false, pointerInMenuBar: false
    ))
    // 0 表示永不重隐
    #expect(!MenuBarAutoRehideRule.shouldRehide(
        state: .revealed, elapsed: 111, delay: 0, menuOpen: false, pointerInMenuBar: false
    ))
}

@Test("悬停空白菜单栏一次只触发一次，离开后重新计时")
func dwellTriggerFiresOncePerHover() {
    var trigger = MenuBarDwellTrigger(threshold: 0.4)
    let t0 = Date(timeIntervalSinceReferenceDate: 0)
    let steps: [(Bool, TimeInterval)] = [(true, 0), (true, 0.3), (true, 0.45), (true, 2), (false, 2.1), (true, 2.2), (true, 2.7)]
    let fired = steps.map { trigger.update(hovering: $0.0, now: t0 + $0.1) }
    #expect(fired == [false, false, true, false, false, false, true])
}
