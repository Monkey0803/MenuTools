// Adapted from OpenClip PopupThemeModel.swift (PopupCardChromeModifier),
// commit da0528352c124a5f8bd0b17f95bc827630e68788.
// Copyright (c) 2026 Ganesh M and OpenClip Contributors. AGPL-3.0.
import SwiftUI

struct OpenClipPopupChrome: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .background(classicSurfaceBackground(in: shape))
            .clipShape(shape)
            .overlay(outerBorder(shape))
            .overlay(rimHighlight(shape))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.14),
                    radius: PopupMetrics.cardShadowContactRadius,
                    x: 0, y: PopupMetrics.cardShadowContactYOffset)
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.16),
                    radius: PopupMetrics.cardShadowAmbientRadius,
                    x: 0, y: PopupMetrics.cardShadowAmbientYOffset)
    }

    private func classicSurfaceBackground(in shape: RoundedRectangle) -> some View {
        shape.fill(Color(red: colorScheme == .dark ? 0.15 : 0.94,
                         green: colorScheme == .dark ? 0.15 : 0.94,
                         blue: colorScheme == .dark ? 0.165 : 0.96))
    }

    private func outerBorder(_ shape: RoundedRectangle) -> some View {
        shape.stroke(LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.20), Color.white.opacity(0.08)]
                : [Color.black.opacity(0.16), Color.black.opacity(0.06)],
            startPoint: .top, endPoint: .bottom
        ), lineWidth: 1)
    }

    private func rimHighlight(_ shape: RoundedRectangle) -> some View {
        shape.inset(by: 0.5).stroke(LinearGradient(
            colors: [Color.white.opacity(colorScheme == .dark ? 0.32 : 0.65), .white.opacity(0)],
            startPoint: .top, endPoint: .bottom
        ), lineWidth: 1)
        .allowsHitTesting(false)
    }
}

extension View {
    func popupSurface(cornerRadius: CGFloat) -> some View {
        modifier(OpenClipPopupChrome(cornerRadius: cornerRadius))
    }
}
