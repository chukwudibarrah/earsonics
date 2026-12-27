// earsonics-iOS/NowPlaying/PlayerCard.swift
import SwiftUI
import EarsonicsCore

/// The player on a wide window (iPad, an unfolded iPhone Duo): a floating
/// glass card in the bottom corner instead of a bar across the whole width.
/// Expanded, it has everything needed without opening Now Playing; collapsed,
/// a small pill. Tap the cover or the title to open Now Playing.
struct PlayerCard: View {
    let open: () -> Void
    @AppStorage("playerCardCollapsed") private var isCollapsed = false
    private let player = AudioPlayerService.shared

    var body: some View {
        if let song = player.currentSong {
            Group {
                if isCollapsed {
                    collapsed(song)
                } else {
                    expanded(song)
                }
            }
            .animation(.snappy, value: isCollapsed)
        }
    }

    private func expanded(_ song: Song) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                songButton(song, artSize: 64, titleFont: .headline)
                Spacer(minLength: 8)
                AddToPlaylistButton(song: song, font: .title3)
                FavouriteButton(song: song, font: .title3)
                Button("Collapse Player", systemImage: "chevron.down") { isCollapsed = true }
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Palette.raised, in: Circle())
                    .symbolButton(size: 36)
            }
            HStack {
                Button("Shuffle", systemImage: "shuffle") { player.toggleShuffle() }
                    .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityValue(player.isShuffled ? "On" : "Off")
                Spacer()
                Button("Previous", systemImage: "backward.fill") { player.skipPrevious() }
                    .font(.title2)
                Spacer()
                playPause(size: 52)
                Spacer()
                Button("Next", systemImage: "forward.fill") { player.skipNext() }
                    .font(.title2)
                Spacer()
                Button("Repeat", systemImage: player.repeatMode == .one ? "repeat.1" : "repeat") { player.cycleRepeat() }
                    .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                    .accessibilityValue(player.repeatMode == .off ? "Off" : player.repeatMode == .all ? "All" : "One")
            }
            .labelStyle(.iconOnly)
            .symbolButton()
            .font(.title3)
            .padding(.horizontal, 6)
            Scrubber()
            #if os(macOS)
            VolumeSlider()
            #endif
        }
        .padding(18)
        .frame(width: 430)
        .blocksClicksBehind()
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("playerCard")
    }

    private func collapsed(_ song: Song) -> some View {
        HStack(spacing: 12) {
            songButton(song, artSize: 44, titleFont: .subheadline.weight(.semibold))
            Spacer(minLength: 6)
            HStack(spacing: 18) {
                Button("Previous", systemImage: "backward.fill") { player.skipPrevious() }
                playPause(size: 36)
                Button("Next", systemImage: "forward.fill") { player.skipNext() }
                Button("Expand Player", systemImage: "chevron.up") { isCollapsed = false }
                    .font(.body.weight(.semibold))
            }
            .labelStyle(.iconOnly)
            .symbolButton()
            .font(.title3)
        }
        .padding(.vertical, 10)
        .padding(.leading, 10)
        .padding(.trailing, 18)
        .frame(width: 400)
        .blocksClicksBehind()
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("playerCard")
    }

    /// The cover and title, which open Now Playing.
    private func songButton(_ song: Song, artSize: CGFloat, titleFont: Font) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Artwork(id: song.coverArt, pixels: 200, cornerRadius: artSize * 0.22)
                    .frame(width: artSize, height: artSize)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(titleFont).lineLimit(1)
                    Text(song.artist ?? "").font(.subheadline).foregroundStyle(Palette.secondaryText).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Now playing: \(song.title), \(song.artist ?? "")")
        .accessibilityHint("Opens Now Playing")
    }

    private func playPause(size: CGFloat) -> some View {
        Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
            player.togglePlayPause()
        }
        .labelStyle(.iconOnly)
        .font(.system(size: size * 0.4, weight: .bold))
        .foregroundStyle(.black)
        .frame(width: size, height: size)
        .background(.tint, in: Circle())
        .contentTransition(.symbolEffect(.replace))
        .symbolButton(size: size)
    }
}
