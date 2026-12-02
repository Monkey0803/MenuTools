import Foundation
import Testing
@testable import MenuTools

private let rowsSelfBundleID = "com.qoder.menutools"

@Test("应用列表包含已分区但当前不在菜单栏里的应用")
func organizerRowsIncludeAssignedAppsThatAreNotInTheBar() throws {
    var layout = MenuBarLayout()
    layout.assign("gone", to: .hidden)
    layout.assign("b", to: .alwaysHidden)

    let rows = MenuBarOrganizerRows.make(
        scanned: [("b", "Bravo"), ("b", nil), ("a", "Alpha"), (rowsSelfBundleID, "MenuTools"), (menuBarAgentBundleID, nil)],
        running: ["a", "b", rowsSelfBundleID],
        layout: layout,
        selfBundleID: rowsSelfBundleID,
        displayName: { $0 == "gone" ? "Zulu" : nil }
    )

    #expect(rows.map(\.bundleID) == ["a", "b", "gone"])
    #expect(rows[1] == MenuBarAppRow(
        bundleID: "b", name: "Bravo", itemCount: 2, isRunning: true, section: .alwaysHidden
    ))
    #expect(rows[2] == MenuBarAppRow(
        bundleID: "gone", name: "Zulu", itemCount: 0, isRunning: false, section: .hidden
    ))
}

@Test("没有辅助功能权限时，正在运行的应用仍然可以分区")
func organizerRowsIncludeRunningAppsWithoutAccessibility() {
    var layout = MenuBarLayout()
    layout.assign("com.example.hidden", to: .hidden)

    let rows = MenuBarOrganizerRows.make(
        scanned: [],
        running: ["com.example.running", "com.example.hidden", rowsSelfBundleID],
        layout: layout,
        selfBundleID: rowsSelfBundleID,
        includeUnscannedRunning: true,
        displayName: { _ in nil }
    )

    #expect(rows.map(\.bundleID) == ["com.example.hidden", "com.example.running"])
    #expect(rows.allSatisfy { $0.itemCount == 0 })
}

@Test("有辅助功能权限时，没有菜单栏图标的运行中应用不进入列表")
func organizerRowsSkipRunningAppsWithoutIcons() {
    var layout = MenuBarLayout()
    layout.assign("com.example.assigned", to: .hidden)

    let rows = MenuBarOrganizerRows.make(
        scanned: [("com.example.icon", "Icon")],
        running: ["com.example.icon", "com.example.assigned", "com.example.plain", rowsSelfBundleID],
        layout: layout,
        selfBundleID: rowsSelfBundleID,
        displayName: { _ in nil }
    )

    // Finder、程序坞这类没有菜单栏图标的应用不该塞满整理页；已分区的仍要保留。
    #expect(rows.map(\.bundleID) == ["com.example.assigned", "com.example.icon"])
    #expect(rows.allSatisfy { $0.isRunning })
}

@Test("名称缺失时回退 bundleID，排序稳定且同名时按标识排序")
func organizerRowsFallBackToBundleIDAndSortStably() {
    let rows = MenuBarOrganizerRows.make(
        scanned: [("x.two", nil), ("x.one", nil)],
        running: [],
        layout: MenuBarLayout(),
        selfBundleID: rowsSelfBundleID,
        displayName: { _ in "同名" }
    )
    #expect(rows.map(\.bundleID) == ["x.one", "x.two"])

    let bare = MenuBarOrganizerRows.make(
        scanned: [("x.id", nil)],
        running: [],
        layout: MenuBarLayout(),
        selfBundleID: rowsSelfBundleID,
        displayName: { _ in nil }
    )
    #expect(bare.first?.name == "x.id")
}

@Test("同一次扫描里空名称不会覆盖先读到的名称")
func organizerRowsKeepFirstNonEmptyName() {
    let rows = MenuBarOrganizerRows.make(
        scanned: [("com.example.a", nil), ("com.example.a", "Alpha")],
        running: ["com.example.a"],
        layout: MenuBarLayout(),
        selfBundleID: rowsSelfBundleID,
        displayName: { _ in "不应使用" }
    )
    #expect(rows.count == 1)
    #expect(rows.first?.name == "Alpha")
    #expect(rows.first?.itemCount == 2)
}
