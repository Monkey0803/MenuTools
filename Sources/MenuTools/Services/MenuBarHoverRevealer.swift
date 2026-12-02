import AppKit
import ApplicationServices

/// 悬停菜单栏空白处显示被隐藏的图标（移植自 Bar27 的 HoverRevealer，GPLv3）。
///
/// 断言生效时 MenuBarAgent 仍保留本 App 的图标，但「用空格/点击找隐藏图标」是更自然的手势。
/// 空白处的判定：AX 命中测试返回 `AXMenuBar`（菜单栏本身）而不是某个 `AXMenuBarItem`。
/// 判定会走 AX，可能阻塞几十毫秒，所以只在指针位于菜单栏、且没有按下鼠标时，放到后台队列执行。
@MainActor
final class MenuBarHoverRevealer {
    private var timer: Timer?
    private var trigger = MenuBarDwellTrigger(threshold: 0.35)
    private var probing = false
    private let onReveal: () -> Void
    private static let queue = DispatchQueue(
        label: "com.qoder.menutools.menu-bar-hover", qos: .userInitiated
    )

    init(onReveal: @escaping () -> Void) {
        self.onReveal = onReveal
    }

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        trigger = MenuBarDwellTrigger(threshold: trigger.threshold)
    }

    private func tick() {
        // 按住鼠标（拖拽或点击中）不算悬停停驻。
        guard MenuBarMenuState.isPointerInMenuBar, NSEvent.pressedMouseButtons == 0 else {
            _ = trigger.update(hovering: false, now: Date())
            return
        }
        guard !probing, let point = Self.pointerInScreenCoordinates() else { return }
        probing = true
        Self.queue.async { [weak self] in
            let empty = Self.isEmptyMenuBarArea(at: point)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.probing = false
                    if self.trigger.update(hovering: empty, now: Date()) {
                        self.onReveal()
                    }
                }
            }
        }
    }

    /// AX 的屏幕坐标原点在主屏左上角，AppKit 的在左下角。
    private static func pointerInScreenCoordinates() -> CGPoint? {
        guard let primary = NSScreen.screens.first else { return nil }
        let location = NSEvent.mouseLocation
        return CGPoint(x: location.x, y: primary.frame.maxY - location.y)
    }

    nonisolated private static func isEmptyMenuBarArea(at point: CGPoint) -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success,
              let element else { return false }
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        return (role as? String) == (kAXMenuBarRole as String)
    }
}
