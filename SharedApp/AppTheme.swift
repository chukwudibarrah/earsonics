// Shared/AppTheme.swift
import SwiftUI
import EarsonicsCore

extension EnvironmentValues {
    /// The user-selected highlight colour. Set once at the app root from
    /// `AppState.accentColor`; read wherever the accent is needed.
    @Entry var appAccent: Color = AccentColorChoice.orange.color
}
