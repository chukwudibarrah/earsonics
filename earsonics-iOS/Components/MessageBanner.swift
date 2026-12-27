// earsonics-iOS/Components/MessageBanner.swift
import SwiftUI
import EarsonicsCore

/// The app-wide message (an action's outcome, or why it failed).
struct MessageBanner: View {
    /// Tells the UI tests which banner they see (the app's own stays in the
    /// element tree, hidden, while Now Playing covers it).
    var identifier = "message"
    private let messages = Messages.shared

    var body: some View {
        if let banner = messages.banner {
            Text(banner)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassEffect()
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
                .accessibilityIdentifier(identifier)
        }
    }
}
