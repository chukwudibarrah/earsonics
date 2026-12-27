// SharedApp/SharedTheme.swift
import SwiftUI

// The look shared by the apps: the screen
// background, icon tiles and count pills, on the midnight palette (in
// SharedShelf/ThemeChoices.swift, shared with the widgets). Each app adds its own
// sizes and controls on top.

extension View {
    /// The screen background: a soft glow at the top fading into the base
    /// colour. Only the background reaches under the bars.
    func appBackground() -> some View {
        #if os(macOS)
        // A page here is only as wide as what's on it, and so would this be.
        frame(maxWidth: .infinity, maxHeight: .infinity).glowBackground()
        #else
        glowBackground()
        #endif
    }

    private func glowBackground() -> some View {
        background {
            LinearGradient(colors: [Palette.backgroundGlow, Palette.background],
                           startPoint: .top, endPoint: .init(x: 0.5, y: 0.45))
                .ignoresSafeArea()
        }
    }
}

/// A rounded tile holding an SF Symbol, for list rows.
struct IconTile: View {
    let systemImage: String
    var size: CGFloat = 48

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.tint)
            .frame(width: size, height: size)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A small capsule with a count, e.g. "138 songs".
struct CountPill: View {
    let text: String
    /// Larger on the TV.
    var font: Font = .caption.weight(.semibold)

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Palette.raised, in: Capsule())
    }
}
