// earsonics-iOS/NowPlaying/NowPlayingView.swift
import SwiftUI
import AVKit
import MediaPlayer
import EarsonicsCore

/// The full Now Playing screen, opened from the mini player. Narrow windows
/// stack everything, swapping the artwork for lyrics or the queue; with room
/// (iPad, an unfolded iPhone Duo, landscape) the controls sit beside a
/// lyrics or queue panel.
struct NowPlayingView: View {
    enum Panel { case lyrics, queue }

    /// Closes it where it isn't presented by the system (the Mac's window).
    var close: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let player = AudioPlayerService.shared
    @State private var panel: Panel?
    /// The screen's height: on a short one (a folded iPhone Duo, the
    /// smallest iPhones) an open panel gets the room and the controls shrink.
    @State private var height: CGFloat = 1000
    private static let shortHeight: CGFloat = 760

    var body: some View {
        Group {
            if let song = player.currentSong {
                if horizontalSizeClass == .regular {
                    HStack(spacing: 32) {
                        VStack(spacing: 28) {
                            header
                            Spacer(minLength: 0)
                            // Cover and controls stay together, centred in
                            // the column; the cover grows with the window.
                            Artwork(id: song.coverArt, pixels: 1000, cornerRadius: 24)
                                .aspectRatio(1, contentMode: .fit)
                                .frame(maxWidth: 520)
                                .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
                                .coverTakesRoomFirst()
                            controls(for: song)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: 540)
                        // The queue unless lyrics were asked for: many songs
                        // have no lyrics, and the queue is always there.
                        panelView(panel ?? .queue)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(28)
                } else {
                    VStack(spacing: 20) {
                        header
                        if let panel, height < Self.shortHeight {
                            panelView(panel)
                                .frame(maxHeight: .infinity)
                            compactControls(for: song)
                        } else if let panel {
                            panelView(panel)
                                .frame(maxHeight: .infinity)
                            controls(for: song)
                        } else {
                            Artwork(id: song.coverArt, pixels: 900, cornerRadius: 24)
                                .aspectRatio(1, contentMode: .fit)
                                .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
                                .frame(maxHeight: .infinity)
                            controls(for: song)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .background { NowPlayingBackground(coverArt: player.currentSong?.coverArt) }
        #if os(iOS)
        .preferredColorScheme(.dark)
        #endif
        // The queue ended or was cleared: nothing left to show.
        .onChange(of: player.currentSong == nil) { _, isEmpty in if isEmpty { closeView() } }
    }

    private func closeView() { if let close { close() } else { dismiss() } }

    private var header: some View {
        HStack {
            Button("Close", systemImage: "chevron.down") { closeView() }
                .keyboardShortcut(.cancelAction)
                .labelStyle(.iconOnly)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
            Spacer()
            VStack(spacing: 2) {
                Text("Now Playing").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                SleepTimerStatus()
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
            }
            Spacer()
            if let song = player.currentSong {
                Menu {
                    NowPlayingMenu(song: song)
                } label: {
                    Image(systemName: "ellipsis").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
                }
                .iconMenu()
                .accessibilityLabel("More")
                .accessibilityIdentifier("nowPlaying.more")
            }
        }
        .symbolButton(size: 44)
    }

    @ViewBuilder private func controls(for song: Song) -> some View {
        VStack(spacing: 22) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title).font(.title2.bold()).lineLimit(1)
                    Text(song.artist ?? "").font(.title3).foregroundStyle(.secondary).lineLimit(1)
                    StarRating(song: song)
                        // The first star lines up with the title.
                        .padding(.leading, -6)
                }
                Spacer(minLength: 12)
                HStack(spacing: 18) {
                    AddToPlaylistButton(song: song)
                    FavouriteButton(song: song, identifier: "nowPlaying.favourite")
                }
            }
            Scrubber(identifier: "nowPlaying.position")
            TransportControls()
            HStack {
                panelButton(.lyrics, symbol: "quote.bubble", label: "Lyrics")
                Spacer()
                RoutePicker()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("AirPlay")
                Spacer()
                panelButton(.queue, symbol: "list.bullet", label: "Queue")
            }
            #if os(macOS)
            VolumeSlider()
            #else
            SystemVolumeSlider()
                .frame(height: 34)
            #endif
        }
    }

    /// One strip under an open panel on a short screen: the song, previous,
    /// play/pause and next, the position, and the panel buttons.
    @ViewBuilder private func compactControls(for song: Song) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.headline).lineLimit(1)
                    Text(song.artist ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                FavouriteButton(song: song, font: .title3, identifier: "nowPlaying.favourite")
                Button("Previous", systemImage: "backward.fill") { player.skipPrevious() }
                    .font(.title3)
                    .accessibilityIdentifier("nowPlaying.previous")
                Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.circle.fill" : "play.circle.fill") {
                    player.togglePlayPause()
                }
                .font(.system(size: 44))
                .contentTransition(.symbolEffect(.replace))
                .accessibilityIdentifier("nowPlaying.playPause")
                Button("Next", systemImage: "forward.fill") { player.skipNext() }
                    .font(.title3)
                    .accessibilityIdentifier("nowPlaying.next")
            }
            .labelStyle(.iconOnly)
            .symbolButton(size: 36)
            Scrubber(identifier: "nowPlaying.position")
            HStack {
                panelButton(.lyrics, symbol: "quote.bubble", label: "Lyrics")
                Spacer()
                RoutePicker()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("AirPlay")
                Spacer()
                panelButton(.queue, symbol: "list.bullet", label: "Queue")
            }
        }
    }

    private func panelButton(_ target: Panel, symbol: String, label: String) -> some View {
        let isOn = panel == target || (horizontalSizeClass == .regular && panel == nil && target == .queue)
        return Button(label, systemImage: symbol) {
            withAnimation(.snappy) { panel = (panel == target) ? nil : target }
        }
        .labelStyle(.iconOnly)
        #if os(macOS)
        .symbolButton(size: 44)
        #else
        .buttonStyle(.borderless)
        #endif
        .font(.title3)
        .frame(width: 44, height: 44)
        .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private func panelView(_ panel: Panel) -> some View {
        switch panel {
        case .lyrics: LyricsPanel()
        case .queue:  QueuePanel()
        }
    }
}

/// The cover, blurred and darkened, filling the screen behind everything.
private struct NowPlayingBackground: View {
    let coverArt: String?

    var body: some View {
        ZStack {
            Color.black
            Artwork(id: coverArt, pixels: 300, cornerRadius: 0)
                .scaledToFill()
                .blur(radius: 60)
                .opacity(0.6)
            LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

/// The system AirPlay / output picker (AirPlay 2 speakers, HomePod,
/// Bluetooth).
#if os(macOS)
private struct RoutePicker: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.isRoutePickerButtonBordered = false
        return view
    }

    func updateNSView(_ view: AVRoutePickerView, context: Context) {
        // On the Mac the picker sends one player's sound to a speaker, and
        // songs take turns on two (see `AudioPlayerService.playingDeck`).
        _ = AudioPlayerService.shared.currentSong
        view.player = AudioPlayerService.shared.playingDeck
        view.setRoutePickerButtonColor(.secondaryLabelColor, for: .normal)
        view.setRoutePickerButtonColor(NSColor(context.environment.appAccent), for: .active)
    }
}

#else
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        view.tintColor = .secondaryLabel
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.activeTintColor = UIColor(context.environment.appAccent)
    }
}

/// The system volume slider (follows the hardware buttons and the output).
private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        MPVolumeView()
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
#endif
