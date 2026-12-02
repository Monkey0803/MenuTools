import Foundation

@MainActor
private final class ClosureBuiltInPluginRuntime: BuiltInPluginRuntime {
    private let startAction: @MainActor () throws -> Void
    private let stopAction: @MainActor () -> Void

    init(
        start: @escaping @MainActor () throws -> Void = {},
        stop: @escaping @MainActor () -> Void = {}
    ) {
        startAction = start
        stopAction = stop
    }

    func start() throws {
        try startAction()
    }

    func stop() {
        stopAction()
    }
}

@MainActor
enum BuiltInPluginCatalog {
    static func makeManager(userDefaults: UserDefaults = .standard) -> BuiltInPluginManager {
        BuiltInPluginManager(registrations: registrations(), userDefaults: userDefaults)
    }

    static func registrations() -> [BuiltInPluginRegistration] {
        [
            registration(
                id: .systemControls,
                category: .system,
                symbol: "switch.2",
                permissions: [.automation],
                stop: { CaffeinateService.shared.stop() }
            ),
            registration(
                id: .systemInsights,
                category: .system,
                symbol: "gauge.with.dots.needle.67percent",
                permissions: [.bluetooth],
                // 网络状态卡片属于本插件，它的后台采样也由本插件启停。
                start: { NetworkStatusService.shared.beginMonitoring() },
                stop: {
                    NetworkStatusService.shared.endMonitoring()
                    BLEBatteryMonitor.shared.stop()
                }
            ),
            // 本机资源（CPU / 内存 / 磁盘 / 进程）独立成插件：
            // 「系统信息」只管网络、电池、显示器与蓝牙设备电量。
            registration(
                id: .systemResources,
                category: .system,
                symbol: "cpu",
                start: { SystemResourceService.shared.refreshBackgroundSampling() },
                stop: { SystemResourceService.shared.endMonitoring() }
            ),
            registration(
                id: .systemStorage,
                category: .system,
                symbol: "internaldrive.fill"
            ),
            // macOS 27 的菜单栏图标整理：隐藏/显示按 App 分组，隐藏方式可用系统开关或私有断言。
            registration(
                id: .menuBarOrganizer,
                category: .system,
                symbol: "menubar.rectangle",
                permissions: [.accessibility],
                start: { MenuBarOrganizerService.shared.start() },
                stop: { MenuBarOrganizerService.shared.stop() }
            ),
            registration(
                id: .networkTraffic,
                category: .system,
                symbol: "arrow.up.arrow.down.circle",
                permissions: [.notifications],
                start: { NetworkTrafficService.shared.start() },
                stop: { NetworkTrafficService.shared.stop() }
            ),
            registration(
                id: .clipboard,
                category: .productivity,
                symbol: "clipboard",
                start: {
                    ClipboardHistoryService.shared.startMonitoring()
                    ClipboardShortcutService.shared.start()
                    ClipboardAutoSyncService.shared.start()
                },
                stop: {
                    ClipboardShortcutService.shared.stop()
                    ClipboardHistoryService.shared.stopMonitoring()
                    ClipboardAutoSyncService.shared.stop()
                }
            ),
            registration(
                id: .textActions,
                category: .productivity,
                symbol: "text.cursor",
                permissions: [.accessibility],
                defaultEnabled: false,
                start: { TextActionService.shared.start() },
                stop: { TextActionService.shared.stop() }
            ),
            registration(
                id: .translation,
                category: .productivity,
                symbol: "character.bubble",
                permissions: [.accessibility],
                start: { TranslationShortcutService.shared.start() },
                stop: {
                    TranslationShortcutService.shared.stop()
                    TranslationWindowController.shared.close()
                }
            ),
            registration(
                id: .appVolume,
                category: .media,
                symbol: "speaker.wave.2.bubble",
                permissions: [.systemAudioRecording, .accessibility],
                start: {
                    AppVolumeService.shared.start()
                    AppVolumeShortcutService.shared.start()
                },
                stop: {
                    AppVolumeShortcutService.shared.stop()
                    AppVolumeService.shared.stop()
                }
            ),
            registration(
                id: .screenshot,
                category: .productivity,
                symbol: "camera.viewfinder",
                permissions: [.screenRecording, .accessibility],
                start: {
                    ScreenshotHistoryStore.shared.pruneMissingFiles()
                    ScreenshotShortcutService.shared.start()
                    ScreenshotRegionOCRService.shared.start()
                },
                stop: {
                    ScreenshotShortcutService.shared.stop()
                    ScreenshotRegionOCRService.shared.stop()
                    ScreenshotService.shared.cancelLongCapture()
                    ScreenshotService.shared.cancelEditing()
                }
            ),
            registration(
                id: .windowManagement,
                category: .productivity,
                symbol: "macwindow.on.rectangle",
                permissions: [.accessibility],
                start: {
                    WindowShortcutService.shared.start()
                    WindowManagementService.shared.start()
                },
                stop: {
                    WindowShortcutService.shared.stop()
                    WindowManagementService.shared.stop()
                }
            ),
            registration(
                id: .appLauncher,
                category: .productivity,
                symbol: "app.badge",
                permissions: [.accessibility],
                start: { AppShortcutService.shared.start() },
                stop: { AppShortcutService.shared.stop() }
            ),
            // 场景与全局快捷键对这两者有真实依赖：
            //  - 「工作模式」打开收藏 App 需要启动器插件（停用后该动作会静默变成空操作）；
            //  - 场景的防休眠由系统控制插件的 stop 收尾（停用会静默取消正在生效的防休眠）。
            registration(
                id: .automation,
                category: .productivity,
                symbol: "wand.and.stars",
                permissions: [.accessibility, .automation],
                dependencies: [.appLauncher, .systemControls],
                start: { GlobalShortcutService.shared.start() },
                stop: { GlobalShortcutService.shared.stop() }
            ),
            registration(
                id: .finderTools,
                category: .productivity,
                symbol: "contextualmenu.and.cursorarrow",
                permissions: [.automation],
                start: { RightClickCommandHandler.activate() },
                stop: { RightClickCommandHandler.deactivate() }
            ),
            registration(
                id: .smoothScroll,
                category: .productivity,
                symbol: "computermouse",
                permissions: [.accessibility],
                start: { SmoothScrollEngine.shared.activateIfEnabled() },
                stop: { SmoothScrollEngine.shared.stop() }
            )
        ]
    }

    private static func registration(
        id: BuiltInPluginID,
        category: BuiltInPluginCategory,
        symbol: String,
        permissions: Set<BuiltInPluginPermission> = [],
        dependencies: Set<BuiltInPluginID> = [],
        defaultEnabled: Bool = true,
        start: @escaping @MainActor () throws -> Void = {},
        stop: @escaping @MainActor () -> Void = {}
    ) -> BuiltInPluginRegistration {
        BuiltInPluginRegistration(
            manifest: BuiltInPluginManifest(
                id: id,
                category: category,
                titleKey: "plugin.\(id.rawValue).title",
                descriptionKey: "plugin.\(id.rawValue).description",
                symbol: symbol,
                requiredPermissions: permissions,
                dependencies: dependencies,
                defaultEnabled: defaultEnabled
            ),
            runtime: ClosureBuiltInPluginRuntime(start: start, stop: stop)
        )
    }
}

@MainActor
extension BuiltInPluginManager {
    static let shared = BuiltInPluginCatalog.makeManager()
}
