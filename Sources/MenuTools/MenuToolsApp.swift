import SwiftUI

@MainActor
private final class MenuToolsApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        BuiltInPluginManager.shared.stopAllPlugins()
    }

    /// 支持 `menutools://` 链接触发窗口操作，便于脚本、快捷指令与 Raycast 调用。
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let action = MenuToolsURL.action(for: url) else { continue }
            MenuToolsURLActionHandler.perform(action)
        }
    }
}

/// 全局设置的存取 Key
enum SettingsKey {
    static let menuBarIcon = "menuBarIcon"
    static let menuBarShowTitle = "menuBarShowTitle"   // 菜单栏是否同时显示标题
    static let menuBarMetric = "menuBarMetric"         // 菜单栏显示内容（跨模块统一选择器）
    static let togglesShowTitle = "togglesShowTitle"   // 面板快捷开关是否显示标题
    static let preferredTerminal = "preferredTerminal"
    static let autoCheckUpdate = "autoCheckUpdateEnabled"
    static let appLanguage = "appLanguage"
    // 平滑滚动
    static let scrollEnabled = "scrollEnabled"
    static let scrollSmoothV = "scrollSmoothVertical"
    static let scrollSmoothH = "scrollSmoothHorizontal"
    static let scrollInvertV = "scrollInvertVertical"
    static let scrollInvertH = "scrollInvertHorizontal"
    static let scrollGain = "scrollGain"
    static let scrollDuration = "scrollDuration"
    static let scrollMinStep = "scrollMinStep"
    static let scrollTouchpad = "scrollTouchpadEmulation"
    static let scrollAccelKey = "scrollAccelModifier"   // 加速键修饰符（Cocoa rawValue）
    static let scrollShiftKey = "scrollShiftModifier"   // 转换键
    static let scrollDisableKey = "scrollDisableModifier" // 禁用键
    // 截图
    static let screenshotMode = "screenshot.mode"
    static let screenshotCopy = "screenshot.copyToClipboard"
    static let screenshotEdit = "screenshot.openEditor"
    static let screenshotLastRegion = "screenshot.lastRegion"
    // 保留旧存储键，升级后不丢失已有的长截图区域选择设置。
    static let screenshotLongSelectRegion = "screenshot.longSelectWindow"
    static let screenshotSaveToDisk = "screenshot.saveToDisk"
    static let screenshotDirectory = "screenshot.directory"
    static let screenshotFormat = "screenshot.format"
    static let screenshotNamingTemplate = "screenshot.namingTemplate"
    static let screenshotHistory = "screenshot.history"
    static let screenshotOCRShortcut = "screenshot.ocrShortcut"
    static let clipboardHistoryLimit = "clipboard.historyLimit"
    // 菜单栏图标整理（macOS 27）
    static let menuBarOrganizerLayout = "menuBar.organizer.layout.v1"
    static let menuBarOrganizerBackend = "menuBar.organizer.backend"
    static let menuBarOrganizerHoverReveal = "menuBar.organizer.hoverReveal"
    static let menuBarOrganizerAutoRehide = "menuBar.organizer.autoRehide"
    static let menuBarOrganizerHotKeyEnabled = "menuBar.organizer.hotKeyEnabled"
    static let menuBarOrganizerExtraStatusItem = "menuBar.organizer.extraStatusItem"
    static let menuBarOrganizerConcealSystemItems = "menuBar.organizer.concealSystemItems"
    static let menuBarOrganizerClickBridge = "menuBar.organizer.clickBridge"
    static let menuBarNativeDisallowed = "menuBar.native.disallowed.v1"
}

/// 可选的菜单栏图标（SF Symbols）
enum MenuBarIcon: String, CaseIterable, Identifiable {
    case wrench = "wrench.and.screwdriver.fill"
    case terminal = "terminal.fill"
    case sparkles = "sparkles"
    case bolt = "bolt.fill"
    case cube = "cube.transparent"
    case moon = "moon.stars.fill"
    case gear = "gearshape.fill"
    case paw = "pawprint.fill"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wrench: return L("icon.wrench")
        case .terminal: return L("icon.terminal")
        case .sparkles: return L("icon.sparkles")
        case .bolt: return L("icon.bolt")
        case .cube: return L("icon.cube")
        case .moon: return L("icon.moon")
        case .gear: return L("icon.gear")
        case .paw: return L("icon.paw")
        }
    }

    static let `default` = MenuBarIcon.wrench
}

@main
struct MenuToolsApp: App {
    @NSApplicationDelegateAdaptor(MenuToolsApplicationDelegate.self) private var appDelegate

    init() {
        // Sparkle 必须由主 App 持有并在应用启动时启动，自动检查和安装流程才能跨面板生命周期工作。
        _ = SparkleUpdateService.shared
        // 使用 AppKit 原生状态项接收鼠标点击，面板内容仍由 SwiftUI 渲染。
        MenuBarStatusItemController.shared.start()
        // 所有可选功能统一由插件管理器启动，禁用后不会创建对应后台监听。
        BuiltInPluginManager.shared.startEnabledPlugins()
        // 迁移到 SQLite 时留下的旧 JSON 与 .migrated 安全备份已过保留期就直接清掉，
        // 否则会在数据目录里长期占上百 MB（本机实测 112 MB）。
        MigrationResidueCleaner.cleanExpiredInDefaultDirectory()
    }

    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}
