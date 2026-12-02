import AppKit
import Testing
@testable import MenuTools

// 旧标识保留以兼容用户已有的快捷键和 URL 配置，行为已改为跨显示器移动。
@Test("旧收纳标识仍能解码，但已不再把窗口推出屏幕")
func legacyStashLayoutKeepsWindowVisible() {
    let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
    let size = CGSize(width: 600, height: 400)
    for layout in [WindowLayout.stashLeft, .stashRight] {
        let frame = WindowLayoutCalculator.frame(
            for: layout, in: screen, preferredSize: size,
            options: WindowManagerOptions(screenPadding: 0, windowGap: 0)
        )
        #expect(screen.contains(frame))
        #expect(frame.size == size)
        #expect(WindowLayout(rawValue: layout.rawValue) == layout)
    }
}

@Test("左右显示器动作不参与布局循环")
func directionalDisplaysAreNotPartOfCycles() {
    #expect(WindowLayoutCycle.next(after: .stashLeft) == nil)
    #expect(WindowLayoutCycle.next(after: .stashRight) == nil)
}
