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
                .symbolButton()
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: 560)
        .blocksClicksBehind()
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// Offers to carry on with what another device was playing.
    func offersToContinue() -> some View { modifier(ContinueOffer()) }
}

private struct ContinueOffer: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var continueOffer: AudioPlayerService.ContinueOffer?
    private let player = AudioPlayerService.shared

    func body(content: Content) -> some View {
        content
        // Back in the app and not playing: offer what another device was
        // playing, if it's newer (see `AudioPlayerService.continueOffer`).
        // Also checks each minute while open and idle, since the app may
        // never leave the foreground.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            try? await Task.sleep(for: .seconds(1.5))   // let a launch restore finish first
            while !Task.isCancelled {
                if continueOffer == nil, let offer = await player.continueOffer() {
                    withAnimation(.snappy) { continueOffer = offer }
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .overlay(alignment: .top) {
            if let offer = continueOffer {
                ContinueBanner(offer: offer) {
                    player.accept(offer)
                    withAnimation(.snappy) { continueOffer = nil }
                } dismiss: {
                    withAnimation(.snappy) { continueOffer = nil }
                }
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: player.isPlaying) { _, playing in
            if playing { withAnimation(.snappy) { continueOffer = nil } }
        }
    }
}
