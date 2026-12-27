// earsonics-Mac/VolumeSlider.swift
import SwiftUI
import EarsonicsCore

/// The app's own volume, with a mute button (the Mac's keys and menu bar set
/// the whole system's). In the player card and Now Playing.
struct VolumeSlider: View {
    @Bindable private var player = AudioPlayerService.shared

    var body: some View {
        HStack(spacing: 8) {
            Button(player.outputVolume > 0 ? "Mute" : "Unmute", systemImage: symbol) { player.toggleMute() }
                .labelStyle(.iconOnly)
                // As wide as the widest symbol, so the slider stays put.
                .symbolButton(size: 28)
                .foregroundStyle(player.outputVolume > 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .help(player.outputVolume > 0 ? "Mute" : "Unmute")
            Slider(value: $player.outputVolume, in: 0...1)
                .controlSize(.small)
                .accessibilityLabel("Volume")
            Image(systemName: "speaker.wave.3.fill")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private var symbol: String {
        switch player.outputVolume {
        case 0:       "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default:      "speaker.wave.3.fill"
        }
    }
}
