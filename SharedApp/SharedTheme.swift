// SharedApp/SharedTheme.swift
import SwiftUI
import UIKit

// The look shared by the iPhone/iPad and Apple TV apps: the appearance
// choice, the midnight palette, the screen background, icon tiles and count
// pills. Each app adds its own sizes and controls on top.

/// The look the user picked in Settings. Dark by default: the app's midnight
/// palette is designed around it.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, dark, light

    static let key = "appearance"
    static let defaultValue = AppearanceChoice.dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "System"
        case .dark:   "Dark"
        case .light:  "Light"
        }
    }

    /// nil follows the system setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .dark:   .dark
        case .light:  .light
        }
    }
}

/// Colours that adapt to light and dark: a deep midnight navy in dark mode,
/// soft blue-greys in light mode.
enum Palette {
    static let background = Color(light: 0xF2F4F9, dark: 0x070A13)
    /// Where the background gradient starts, at the top of the screen.
    static let backgroundGlow = Color(light: 0xFFFFFF, dark: 0x141B33)
    static let card = Color(light: 0xFFFFFF, dark: 0x111727)
    /// Chips, icon tiles and pills on a card.
    static let raised = Color(light: 0xE9ECF4, dark: 0x1C2440)
    static let hairline = Color(light: 0xDDE1EC, dark: 0x232B45)
    /// Subtitles and supporting text, tinted towards the palette.
    static let secondaryText = Color(light: 0x4E5870, dark: 0xA3AFD2)
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        // `@Sendable`, so not tied to the main actor (this target's default):
        // SwiftUI can resolve colours on its own render thread, and a
        // main-actor closure there fails Swift's isolation check and crashes
        // the app (seen on tvOS 27.2 when playing or changing servers).
        self.init(uiColor: UIColor { @Sendable traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    /// `nonisolated`: called from the colour provider above, on any thread.
    nonisolated convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

extension View {
    /// The screen background: a soft glow at the top fading into the base
    /// colour. Only the background reaches under the bars.
    func appBackground() -> some View {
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
