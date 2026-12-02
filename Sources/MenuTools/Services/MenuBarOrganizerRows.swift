import Foundation

/// 「整理菜单栏」窗口/设置页里的一行：一个 App 及其分区。
struct MenuBarAppRow: Equatable, Sendable, Identifiable {
    let bundleID: String
    let name: String
    /// 当前在菜单栏上看到的图标数（0 表示没在菜单栏出现或 App 未运行）。
    let itemCount: Int
    let isRunning: Bool
    let section: MenuBarItemSection

    var id: String { bundleID }
}

enum MenuBarOrganizerRows {
    /// 候选 = AX 扫到的 App ∪ 正在运行的 App ∪ 已经分过区的 App。
    ///
    /// 第三个来源不能省：被隐藏的 App 在断言生效后可能不再出现在 AX 里，没有它用户就再也
    /// 无法把它改回「显示」。第二个来源让没有辅助功能权限的用户也能完成分区（原生开关
    /// 隐藏本身不需要 AX）。
    /// - Parameter includeUnscannedRunning: 没有辅助功能权限时用运行中应用兜底，
    ///   否则列表会被 Finder、程序坞这类没有菜单栏图标的应用塞满。
    static func make(
        scanned: [(bundleID: String, name: String?)],
        running: [String],
        layout: MenuBarLayout,
        selfBundleID: String,
        includeUnscannedRunning: Bool = false,
        displayName: (String) -> String?
    ) -> [MenuBarAppRow] {
        let reserved: Set<String> = [selfBundleID, menuBarAgentBundleID]

        var counts = [String: Int]()
        var names = [String: String]()
        for item in scanned where !reserved.contains(item.bundleID) && !item.bundleID.isEmpty {
            counts[item.bundleID, default: 0] += 1
            if names[item.bundleID] == nil, let name = item.name, !name.isEmpty {
                names[item.bundleID] = name
            }
        }

        let runningSet = Set(running).subtracting(reserved)
        var ids = Set(counts.keys).union(layout.sections.keys)
        if includeUnscannedRunning {
            ids.formUnion(runningSet)
        }
        ids.subtract(reserved)

        return ids.map { id in
            MenuBarAppRow(
                bundleID: id,
                name: names[id] ?? displayName(id) ?? id,
                itemCount: counts[id] ?? 0,
                isRunning: runningSet.contains(id),
                section: layout.section(for: id)
            )
        }
        .sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.bundleID < rhs.bundleID : order == .orderedAscending
        }
    }
}
