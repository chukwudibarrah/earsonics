// Widgets/AppTheme.swift
import SwiftUI
import WidgetKit

extension View {
    /// The app's look, as the user set it in the app (see `WidgetTheme`):
    /// its appearance (unless that follows the system), the midnight
    /// palette behind, and the accent colour. In place of the widget's
    /// `containerBackground`.
    func appTheme(_ theme: WidgetTheme = ShelfStorage.loadTheme()) -> some View {
        modifier(AppThemeModifier(theme: theme))
    }
}

private struct AppThemeModifier: ViewModifier {
    let theme: WidgetTheme

    /// `color` in the chosen appearance. The background is drawn outside
    /// the content, in the system's appearance, whatever the content's
    /// environment says, so its colours are worked out here.
    private func fixed(_ color: Color) -> Color {
        guard let scheme = theme.appearance.colorScheme else { return color }
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        return Color(color.resolve(in: environment))
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let themed = content
            .tint(theme.accent.color)
            .containerBackground(for: .widget) {
                // As the app's screens: a glow at the top fading into the base colour.
                LinearGradient(colors: [fixed(Palette.backgroundGlow), fixed(Palette.background)],
                               startPoint: .top, endPoint: .bottom)
            }
        if let scheme = theme.appearance.colorScheme {
            themed.environment(\.colorScheme, scheme)
        } else {
            themed
        }
    }
}
