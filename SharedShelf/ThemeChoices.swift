// SharedShelf/ThemeChoices.swift
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// The app's look, shared with the widgets (which follow the user's choices;
// see `WidgetTheme`): the appearance and accent choices, and the midnight
// palette.

/// The look the user picked in Settings. Dark by default: the app's midnight
/// palette is designed around it.
nonisolated enum AppearanceChoice: String, CaseIterable, Identifiable {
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

/// The palette of highlight colours the user can pick from in Settings.
/// The chosen colour drives focus outlines, the now-playing glow and
/// play/pause indicators throughout the app.
nonisolated enum AccentColorChoice: String, CaseIterable, Identifiable {
    case orange, red, pink, purple, blue, teal, green, yellow

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .orange: .orange
        case .red:    .red
        case .pink:   .pink
        case .purple: .purple
        case .blue:   .blue
        case .teal:   .teal
        case .green:  .green
        case .yellow: .yellow
        }
    }

    var displayName: String { rawValue.capitalized }
}

/// Colours that adapt to light and dark: a deep midnight navy in dark mode,
/// soft blue-greys in light mode.
nonisolated enum Palette {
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

nonisolated extension Color {
    init(light: UInt32, dark: UInt32) {
        // `@Sendable`, so not tied to the main actor (this target's default):
        // SwiftUI can resolve colours on its own render thread, and a
        // main-actor closure there fails Swift's isolation check and crashes
        // the app (seen on tvOS 27.2 when playing or changing servers).
        #if canImport(UIKit)
        self.init(uiColor: UIColor { @Sendable traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { @Sendable appearance in
            NSColor(rgb: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
        #endif
    }
}

#if canImport(UIKit)
private typealias SystemColor = UIColor
#else
private typealias SystemColor = NSColor
#endif

private nonisolated extension SystemColor {
    /// `nonisolated`: called from the colour provider above, on any thread.
    nonisolated convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

/// The user's appearance and accent, saved by the app for its widgets
/// (which can't read the app's settings) in the shared container.
nonisolated struct WidgetTheme: Codable, Equatable, Sendable {
    var appearance: AppearanceChoice
    var accent: AccentColorChoice

    /// The app's own defaults, until it has saved the user's choices.
    static let standard = WidgetTheme(appearance: AppearanceChoice.defaultValue, accent: .orange)
}

nonisolated extension AppearanceChoice: Codable {}
nonisolated extension AccentColorChoice: Codable {}

nonisolated extension ShelfStorage {
    private static var themeURL: URL? { directory?.appendingPathComponent("theme.json") }

    /// The theme the app last saved, or its defaults.
    static func loadTheme() -> WidgetTheme {
        guard let url = themeURL, let data = try? Data(contentsOf: url),
              let theme = try? JSONDecoder().decode(WidgetTheme.self, from: data) else { return .standard }
        return theme
    }

    static func saveTheme(_ theme: WidgetTheme) throws {
        guard let directory, let url = themeURL else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(theme).write(to: url, options: .atomic)
    }
}
