// Views/Shared/PlayToggle.swift
import SwiftUI
import EarsonicsCore

/// A page's Play button label: Play, or Pause and Resume while the page's
/// own list is what's playing (see `PlaySource`).
struct PlayToggleLabel: View {
    let isThisPlaying: Bool
    var title = "Play"
    private let player = AudioPlayerService.shared

    var body: some View {
        if isThisPlaying && player.isPlaying {
            Label("Pause", systemImage: "pause.fill")
        } else if isThisPlaying {
            Label("Resume", systemImage: "play.fill")
        } else {
            Label(title, systemImage: "play.fill")
        }
    }
}
