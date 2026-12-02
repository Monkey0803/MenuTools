//  读取/改写 MenuBarAgent 的原生开关「在菜单栏中显示」（macOS 27：设置 > 控制中心）。
//  格式与规则移植自 Bar27（GPLv3），其来源为 Ice PR #995（TrackedApplications27.swift，
//  GPLv3）、Barometer 与 Thaw。preference 是扁平数组，交替存放「键, 值」：
//  键为 `{"bundle": {"_0": bundleID}}`，值为 `{location, menuItemLocations, isAllowed}`。
//  只改 bundle 键对应值的 `isAllowed`，其余内容原样保留。

import Foundation

enum MenuBarTrackedApplications {
    struct Entry: Equatable, Sendable {
        let bundleID: String?
        let isAllowed: Bool?
        /// 该条目「值」在原始数组里的下标，写回时按它定位。
        let valueIndex: Int
    }

    static func entries(in array: [Any]) -> [Entry] {
        stride(from: 0, to: max(array.count - 1, 0), by: 2).map { keyIndex in
            Entry(
                bundleID: bundleID(ofKey: array[keyIndex]),
                isAllowed: (array[keyIndex + 1] as? [String: Any])?["isAllowed"] as? Bool,
                valueIndex: keyIndex + 1
            )
        }
    }

    static func bundleID(ofKey key: Any) -> String? {
        guard let key = key as? [String: Any],
              key.count == 1,
              let bundle = key["bundle"] as? [String: Any] else { return nil }
        return bundle["_0"] as? String
    }

    /// 每个 bundle 的 `isAllowed`；重复条目按「任一打开即打开」处理，与系统行为一致。
    static func allowedStates(in array: [Any]) -> [String: Bool] {
        var states = [String: Bool]()
        for entry in entries(in: array) {
            guard let id = entry.bundleID, let allowed = entry.isAllowed else { continue }
            states[id] = (states[id] ?? false) || allowed
        }
        return states
    }

    /// 图标实际归属的开关键：优先自身，否则取最内层的容器 App
    /// （`Main.app/Contents/Helpers/Helper.app` 的图标在系统里记在 Main 名下）。
    static func trackedKey(for bundleID: String, states: [String: Bool], containers: [String]) -> String? {
        if states[bundleID] != nil { return bundleID }
        return containers.first { states[$0] != nil }
    }

    /// 只改 `isAllowed`；值里的其他字段、adhoc 项、未知键全部原样保留。
    static func settingAllowed(
        _ allowed: Bool,
        for bundleIDs: Set<String>,
        in array: [Any]
    ) -> (array: [Any], changed: Set<String>) {
        guard !bundleIDs.isEmpty else { return (array, []) }
        var result = array
        var changed = Set<String>()
        for entry in entries(in: array) {
            guard let id = entry.bundleID,
                  bundleIDs.contains(id),
                  let current = entry.isAllowed,
                  current != allowed,
                  var value = array[entry.valueIndex] as? [String: Any] else { continue }
            value["isAllowed"] = allowed
            result[entry.valueIndex] = value
            changed.insert(id)
        }
        return (result, changed)
    }

    static func decode(_ data: Data) -> [Any]? {
        try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any]
    }

    static func encode(_ array: [Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: array, format: .binary, options: 0)
    }
}

/// 需要写回偏好开关的差集。
///
/// 绝不复活用户的自主选择：只关「原本打开」的，只重开「本功能自己关掉过」的（`recorded`）。
struct MenuBarNativeTogglePlan: Equatable, Sendable {
    let toDisallow: Set<String>
    let toAllow: Set<String>
    /// 要隐藏但系统开关里还没有的 App（系统元素，或图标尚未创建）：后续重试。
    let untracked: Set<String>

    static func make(
        concealed: Set<String>,
        states: [String: Bool],
        recorded: Set<String>
    ) -> MenuBarNativeTogglePlan {
        MenuBarNativeTogglePlan(
            toDisallow: concealed.filter { states[$0] == true },
            toAllow: recorded.subtracting(concealed),
            untracked: concealed.filter { states[$0] == nil }
        )
    }
}
