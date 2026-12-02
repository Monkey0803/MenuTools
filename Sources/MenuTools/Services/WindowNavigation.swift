import AppKit
import Foundation

/// 选择当前显示器上的相邻桌面；到达首尾时不循环。
enum WindowDesktopNavigation {
    static func target(in spaces: [UInt64], current: UInt64, offset: Int) -> UInt64? {
        guard let index = spaces.firstIndex(of: current),
              spaces.indices.contains(index + offset) else { return nil }
        return spaces[index + offset]
    }
}

/// 按屏幕实际坐标选择左右显示器，不受 NSScreen.screens 排序影响。
enum WindowDisplayNavigation {
    static func currentIndex(for window: CGRect, in screens: [CGRect]) -> Int? {
        screens.indices.max { lhs, rhs in
            let left = screens[lhs].intersection(window)
            let right = screens[rhs].intersection(window)
            let leftArea = left.isNull ? 0 : left.width * left.height
            let rightArea = right.isNull ? 0 : right.width * right.height
            return leftArea < rightArea
        }.flatMap { index in
            screens[index].intersects(window) ? index : nil
        }
    }

    static func targetIndex(in screens: [CGRect], currentIndex: Int, direction: Int) -> Int? {
        guard screens.indices.contains(currentIndex), direction != 0 else { return nil }
        let origin = screens[currentIndex]
        return screens.indices
            .filter { index in
                index != currentIndex &&
                (screens[index].midX - origin.midX) * CGFloat(direction) > 0
            }
            .min { lhs, rhs in
                let a = screens[lhs]
                let b = screens[rhs]
                let aDistance = abs(a.midX - origin.midX)
                let bDistance = abs(b.midX - origin.midX)
                if aDistance != bDistance { return aDistance < bDistance }
                return abs(a.midY - origin.midY) < abs(b.midY - origin.midY)
            }
    }

    static func frame(_ source: CGRect, centeredIn target: CGRect) -> CGRect {
        let width = min(source.width, target.width)
        let height = min(source.height, target.height)
        return CGRect(x: target.midX - width / 2, y: target.midY - height / 2,
                      width: width, height: height)
    }
}
