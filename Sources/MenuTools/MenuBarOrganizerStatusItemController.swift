import AppKit

/// 可选的独立菜单栏开关图标（上游 Bar27 的主入口）。
///
/// MenuTools 默认只有一个状态项（打开主面板）。菜单栏整理默认不额外占位，
/// 用户可在设置里开启这个「一键显示/隐藏」图标；开启后左键切换、右键出菜单。
@MainActor
final class MenuBarOrganizerStatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let state: @MainActor () -> MenuBarRevealState
    private let onToggle: @MainActor () -> Void
    private let onRevealAll: @MainActor () -> Void
    private let onArrange: @MainActor () -> Void

    init(
        state: @escaping @MainActor () -> MenuBarRevealState,
        onToggle: @escaping @MainActor () -> Void,
        onRevealAll: @escaping @MainActor () -> Void,
        onArrange: @escaping @MainActor () -> Void
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.state = state
        self.onToggle = onToggle
        self.onRevealAll = onRevealAll
        self.onArrange = onArrange
        super.init()

        statusItem.autosaveName = "MenuTools.MenuBarOrganizer"
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel(L("plugin.menu-bar-organizer.title"))
        }
        update()
    }

    func update() {
        let collapsed = state() == .collapsed
        // 不用双箭头：那是 macOS 27 自带的溢出按钮图标，容易混淆。
        let symbol = collapsed ? "menubar.arrow.down.rectangle" : "menubar.arrow.up.rectangle"
        statusItem.button?.image = NSImage(
            systemSymbolName: symbol, accessibilityDescription: L("plugin.menu-bar-organizer.title")
        )
        statusItem.button?.toolTip = collapsed
            ? L("menuBar.organizer.statusItem.revealTooltip", MenuBarToggleHotKey.defaultShortcut.displayName)
            : L("menuBar.organizer.statusItem.hideTooltip", MenuBarToggleHotKey.defaultShortcut.displayName)
    }

    func remove() {
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.option) == true {
            showMenu()
        } else {
            onToggle()
            update()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        let collapsed = state() == .collapsed
        let toggle = menu.addItem(
            withTitle: collapsed
                ? L("menuBar.organizer.action.reveal")
                : L("menuBar.organizer.action.hide"),
            action: #selector(toggleFromMenu),
            keyEquivalent: ""
        )
        toggle.target = self
        let revealAll = menu.addItem(
            withTitle: L("menuBar.organizer.action.revealAll"),
            action: #selector(revealAllFromMenu),
            keyEquivalent: ""
        )
        revealAll.target = self
        menu.addItem(.separator())
        let arrange = menu.addItem(
            withTitle: L("menuBar.organizer.action.arrange"),
            action: #selector(arrangeFromMenu),
            keyEquivalent: ","
        )
        arrange.target = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func toggleFromMenu() {
        onToggle()
        update()
    }

    @objc private func revealAllFromMenu() {
        onRevealAll()
        update()
    }

    @objc private func arrangeFromMenu() {
        onArrange()
    }
}
