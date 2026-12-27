// earsonics-iOS/Theme/Theme.swift
import SwiftUI
import EarsonicsCore

extension View {
    /// A rounded card on the background.
    func card(cornerRadius: CGFloat = 24, padding: CGFloat? = 16) -> some View {
        self
            .padding(padding.map { EdgeInsets(top: $0, leading: $0, bottom: $0, trailing: $0) } ?? EdgeInsets())
            .background(Palette.card, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            }
    }
}

/// A section's title with a one-line description under it, and an optional
/// "See all" link.
struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var seeAll: Route? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2.bold())
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(Palette.secondaryText)
                }
            }
            Spacer(minLength: 12)
            if let seeAll {
                NavigationLink(value: seeAll) {
                    Text("See all").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tint)
            }
        }
        .accessibilityElement(children: .combine)
    }
}


/// Large capsule buttons for Play and Shuffle on detail pages.
struct PlayShuffleButtons: View {
    let play: () -> Void
    let shuffle: () -> Void
    var isBusy = false
    /// What this page plays. While that's what's playing, Play becomes
    /// Pause (and Resume when paused) instead of starting it over.
    var context: PlayContext? = nil
    /// For mix lists, the page's name (see `PlaySource`).
    var source: String? = nil
    private let player = AudioPlayerService.shared

    private var isThisPlaying: Bool {
        guard player.currentSong != nil else { return false }
        if let source { return PlaySource.shared.isPlaying(source) }
        guard let context, context != .mix else { return false }
        return player.playQueue.context == context
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                if isThisPlaying { player.togglePlayPause() } else { play() }
            } label: {
                Group {
                    if isThisPlaying && player.isPlaying {
                        Label("Pause", systemImage: "pause.fill")
                    } else if isThisPlaying {
                        Label("Resume", systemImage: "play.fill")
                    } else {
                        Label("Play", systemImage: "play.fill")
                    }
                }
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            Button(action: shuffle) {
                Label("Shuffle", systemImage: "shuffle").labelStyle(.titleAndIcon).lineLimit(1).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .controlSize(.large)
        .disabled(isBusy)
        .overlay { if isBusy { ProgressView() } }
        // Not across a whole iPad page: they'd read as a banner.
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Play and Shuffle with smaller round buttons beside them, or below them
/// when the row would squeeze the labels.
struct PlayShuffleRow<Extras: View>: View {
    let play: () -> Void
    let shuffle: () -> Void
    var isBusy = false
    var context: PlayContext? = nil
    @ViewBuilder let extras: () -> Extras

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                PlayShuffleButtons(play: play, shuffle: shuffle, isBusy: isBusy, context: context).fixedSize()
                extras()
            }
            VStack(spacing: 12) {
                PlayShuffleButtons(play: play, shuffle: shuffle, isBusy: isBusy, context: context)
                HStack(spacing: 12) { extras() }
            }
        }
    }
}

extension Int {
    /// "1 song", "12 songs".
    func counted(_ singular: String, _ plural: String? = nil) -> String {
        "\(formatted()) \(self == 1 ? singular : (plural ?? singular + "s"))"
    }
}

/// "2h 35m" or "41m" for a total number of seconds.
func durationText(seconds: Int) -> String {
    let hours = seconds / 3600, minutes = (seconds % 3600) / 60
    return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
}
