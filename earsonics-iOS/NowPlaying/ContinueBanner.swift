// earsonics-iOS/NowPlaying/ContinueBanner.swift
import SwiftUI
import EarsonicsCore

/// Offers to carry on with what another device was playing, when this app
/// comes back and isn't playing (see `AudioPlayerService.continueOffer`).
struct ContinueBanner: View {
    let offer: AudioPlayerService.ContinueOffer
    let accept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Artwork(id: offer.song.coverArt, pixels: 150, cornerRadius: 10)
                .frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text("Continue from \(offer.deviceName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                Text(offer.song.title).font(.headline).lineLimit(1)
                Text(offer.song.artist ?? "").font(.subheadline).foregroundStyle(Palette.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Continue", action: accept)
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("continueBanner.continue")
            Button("Not Now", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: 560)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
    }
}
