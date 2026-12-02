import AppKit
import Testing
@testable import MenuTools

@Test("相邻桌面按当前桌面的顺序选择且不跨越边界")
func adjacentDesktopSelection() {
    let spaces: [UInt64] = [101, 102, 103]
    #expect(WindowDesktopNavigation.target(in: spaces, current: 102, offset: 1) == 103)
    #expect(WindowDesktopNavigation.target(in: spaces, current: 102, offset: -1) == 101)
    #expect(WindowDesktopNavigation.target(in: spaces, current: 103, offset: 1) == nil)
    #expect(WindowDesktopNavigation.target(in: spaces, current: 999, offset: -1) == nil)
}

@Test("左右显示器按物理位置选择，不依赖系统数组顺序")
func directionalDisplaySelection() {
    let screens = [
        CGRect(x: 1000, y: 0, width: 1000, height: 800),
        CGRect(x: -1200, y: 0, width: 1200, height: 900),
        CGRect(x: 0, y: 0, width: 1000, height: 800)
    ]
    #expect(WindowDisplayNavigation.targetIndex(in: screens, currentIndex: 2, direction: -1) == 1)
    #expect(WindowDisplayNavigation.targetIndex(in: screens, currentIndex: 2, direction: 1) == 0)
    #expect(WindowDisplayNavigation.targetIndex(in: screens, currentIndex: 1, direction: -1) == nil)
}

@Test("跨显示器后窗口保持在目标屏幕可用范围")
func directionalDisplayFrame() {
    let target = CGRect(x: 1000, y: 100, width: 700, height: 500)
    let source = CGRect(x: 100, y: 50, width: 900, height: 600)
    let frame = WindowDisplayNavigation.frame(source, centeredIn: target)
    #expect(frame == target)
}

@Test("跨屏窗口按最大交叠面积归属显示器")
func overlappingWindowUsesLargestDisplayIntersection() {
    let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800),
                   CGRect(x: 1000, y: 0, width: 1000, height: 800)]
    let window = CGRect(x: 900, y: 100, width: 600, height: 400)
    #expect(WindowDisplayNavigation.currentIndex(for: window, in: screens) == 1)
}
