// earsonics-iOS/Widgets/WidgetThemePublisher.swift
import Foundation
import WidgetKit

/// Saves the user's appearance and accent for the widgets and the Control
/// Center control (see `WidgetTheme`), and has them redrawn, whenever either
/// changes in Settings.
@MainActor
final class WidgetThemePublisher {
    static let shared = WidgetThemePublisher()

    private var started = false
    private var saved = ShelfStorage.loadTheme()

    func start() {
        guard !started else { return }
        started = true
        publish()
        Task { [weak self] in
            // Both choices are kept in the app's defaults; this fires for any
            // change there, and `publish` saves only a different theme.
            for await _ in NotificationCenter.default.notifications(named: UserDefaults.didChangeNotification) {
                self?.publish()
            }
        }
    }

    private func publish() {
        let defaults = UserDefaults.standard
        let theme = WidgetTheme(
            appearance: defaults.string(forKey: AppearanceChoice.key).flatMap(AppearanceChoice.init(rawValue:))
                ?? AppearanceChoice.defaultValue,
            accent: defaults.string(forKey: AppState.Keys.accent).flatMap(AccentColorChoice.init(rawValue:))
                ?? .orange)
        guard theme != saved else { return }
        do {
            try ShelfStorage.saveTheme(theme)
        } catch {
            return
        }
        saved = theme
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}
