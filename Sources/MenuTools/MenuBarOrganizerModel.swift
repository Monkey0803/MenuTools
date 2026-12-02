import Foundation

/// macOS 27 统一绘制菜单栏图标的系统进程。
///
/// 这些图标（时钟、电量、Wi‑Fi、控制中心……）属于 MenuBarAgent，不属于对应 App，
/// 因此它永远不能出现在隐藏名单里；断言则按「允许名单」工作，必须把它放进去。
/// 放在文件级而不是 `@MainActor` 类型里：AX/事件回调需要在非隔离上下文读取。
let menuBarAgentBundleID = "com.apple.MenuBarAgent"

/// 单个 App 在菜单栏上的分区。
///
/// macOS 27 起隐藏粒度是「一个 App 的全部图标」：系统自己负责排序，我们只决定谁可见，
/// 因此不需要（也无法）做逐图标的拖拽排序。
enum MenuBarItemSection: String, Codable, CaseIterable, Sendable {
    case visible
    case hidden
    case alwaysHidden
}

/// 用户当前希望看到哪一组图标。
enum MenuBarRevealState: String, Codable, Sendable {
    /// 只显示 `visible`。
    case collapsed
    /// 显示 `visible` + `hidden`，`alwaysHidden` 依旧隐藏。
    case revealed
    /// 全部显示（不设任何隐藏）。
    case revealedAll
}

/// 持久化的 bundleID → 分区映射；未出现的 App 视为 `visible`。
struct MenuBarLayout: Codable, Equatable, Sendable {
    var version = 1
    var sections: [String: MenuBarItemSection]

    init(sections: [String: MenuBarItemSection] = [:]) {
        self.sections = sections
    }

    func section(for bundleID: String) -> MenuBarItemSection {
        sections[bundleID] ?? .visible
    }

    /// 改回 `visible` 时删除键，保证存储里只留「非默认」的分区，布局 JSON 不会越滚越大。
    mutating func assign(_ bundleID: String, to section: MenuBarItemSection) {
        if section == .visible {
            sections.removeValue(forKey: bundleID)
        } else {
            sections[bundleID] = section
        }
    }

    /// 剔除本 App、MenuBarAgent、空标识与多余的 `visible` 项。
    ///
    /// 隐藏 MenuTools 自己会让面板与设置页一起消失（LSUIElement 没有 Dock 图标可点），
    /// 所以即使备份文件或旧版本写入了这些键，也必须在加载/保存前清掉。
    func sanitized(selfBundleID: String) -> MenuBarLayout {
        var result = self
        result.sections = sections.filter { bundleID, section in
            !bundleID.isEmpty
                && bundleID != selfBundleID
                && bundleID != menuBarAgentBundleID
                && section != .visible
        }
        return result
    }
}

/// 布局的持久化：UserDefaults 里的一段 JSON。
///
/// 损坏或缺失时返回空布局——宁可不隐藏任何图标，也不要因为解析失败而崩溃或误藏。
struct MenuBarLayoutStore {
    static var defaultsKey: String { SettingsKey.menuBarOrganizerLayout }

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> MenuBarLayout {
        guard let data = defaults.data(forKey: Self.defaultsKey),
              let layout = try? JSONDecoder().decode(MenuBarLayout.self, from: data) else {
            return MenuBarLayout()
        }
        return layout
    }

    @discardableResult
    func save(_ layout: MenuBarLayout) -> Bool {
        guard let data = try? JSONEncoder().encode(layout) else { return false }
        defaults.set(data, forKey: Self.defaultsKey)
        return true
    }
}

/// 隐藏方式。
enum MenuBarHidingBackend: String, CaseIterable, Sendable {
    /// 系统「在菜单栏中显示」开关：干净、系统图标点击不受影响，但需要完整磁盘访问。
    case native
    /// 私有断言（assessment mode）：不需要额外权限，但仅在 Developer ID 签名下被系统采纳，
    /// 且生效期间要自己转发时钟/电量/Wi‑Fi 的点击。
    case assessment
}

/// 后端选择规则（纯逻辑，便于回归「写入失败后不要反复回切」）。
enum MenuBarBackendResolution {
    static func resolve(
        preferred: MenuBarHidingBackend?,
        nativeWritable: Bool,
        nativeWriteFailed: Bool
    ) -> MenuBarHidingBackend {
        if preferred == .assessment { return .assessment }
        return nativeWritable && !nativeWriteFailed ? .native : .assessment
    }
}

/// 系统能力与私有接口可用性。
enum MenuBarSupport: Equatable, Sendable {
    /// macOS 27+ 且 `MenuBarClientCore` 可用：两种后端都能用。
    case available
    /// macOS 27 以下：功能整体不启用（系统的按 App 隐藏模型不存在）。
    case requiresMacOS27
    /// macOS 27+ 但私有框架被移除：只能用原生开关（若可读）。
    case frameworkUnavailable
}

struct MenuBarCapabilityFacts: Equatable, Sendable {
    var osMajorVersion: Int
    var privateFrameworkAvailable: Bool
}

enum MenuBarCapability {
    static func support(facts: MenuBarCapabilityFacts) -> MenuBarSupport {
        guard facts.osMajorVersion >= 27 else { return .requiresMacOS27 }
        return facts.privateFrameworkAvailable ? .available : .frameworkUnavailable
    }
}

/// 断言的实际状态。
enum MenuBarAssertionStatus: String, Equatable, Sendable {
    /// 当前没有断言（全部显示，或已在用原生开关）。
    case inactive
    /// 断言已激活，且（可验证时）确认图标确实从 AX 里消失。
    case active
    /// 断言「调用成功但没有效果」：签名不是 Developer ID 时 macOS 会这样静默忽略。
    case ineffective
    /// 没有辅助功能权限，无法验证断言是否奏效。
    case unverified
}
