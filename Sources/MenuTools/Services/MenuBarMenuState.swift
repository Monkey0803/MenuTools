import AppKit

/// 菜单栏相关的系统状态（只读）。
///
/// 自动重隐不能在用户正在看菜单、或指针还停在菜单栏上时执行，否则会把刚展开的图标藏掉。
enum MenuBarMenuState {
    /// 屏幕上是否存在 popUpMenu 层级的窗口（任意 App 的菜单展开都算）。
    static var isMenuOpen: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return windows.contains { ($0[kCGWindowLayer as String] as? Int) == menuLevel }
    }

    static var isPointerInMenuBar: Bool {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return false }
        return point.y >= screen.visibleFrame.maxY
    }
}
