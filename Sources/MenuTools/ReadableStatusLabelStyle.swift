import SwiftUI

/// 状态图标保留提示色，正文使用系统文字色，避免在浅色玻璃背景上难以辨认。
struct ReadableStatusLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon
                .foregroundStyle(tint)
            configuration.title
                .foregroundStyle(.primary)
        }
    }
}
