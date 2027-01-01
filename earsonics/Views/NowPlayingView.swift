// Views/NowPlayingView.swift
import SwiftUI
import EarsonicsCore

struct NowPlayingView: View {
    @Environment(AppState.self) var appState
    private let player = AudioPlayerService.shared
    var dismiss: () -> Void = {}
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var lyrics: [StructuredLyrics] = []
    @State private var plainLyrics: Lyrics? = nil
    @State private var lyricsLoading = false
    private var playlists: [Playlist] { LibraryStore.shared.playlists }

    private var isStarred: Bool {
        guard let song = player.currentSong else { return false }
        return LibraryStore.shared.isStarred(.song, id: song.id, fetched: song.starred)
    }
    @State private var showNewPlaylistAlert = false
    @State private var showSleepTimer = false
    @State private var showAddToPlaylist = false
    @State private var showMore = false
    @State private var showRating = false
    @State private var newPlaylistName = ""

    var body: some View {
        ZStack {
            // The blurred artwork is an overlay so it can't affect layout: as
            // a ZStack sibling, its fill-scaled image made this whole screen
            // taller than the display, pushing top-aligned content (the lyrics
            // and queue headers, with their Back buttons) off the top.
            Color.black
                .overlay {
                    CoverArtView(id: player.currentSong?.coverArt, size: 100)
                        .scaleEffect(1.8)
                        .blur(radius: 60)
                        .opacity(0.45)
                }
                .clipped()
                .ignoresSafeArea()

            if player.currentSong == nil {
                // Normally never seen — the overlay closes itself when the
                // queue empties (see onChange below) — but it must still offer
                // something focusable, or Menu would exit the app.
                VStack(spacing: 24) {
                    Image(systemName: "music.note.tv")
                        .font(.system(size: 100)).foregroundColor(.secondary)
                    Text("Nothing playing").font(.largeTitle).bold()
                    Text("Browse your library and start playing music.")
                        .font(.title3).foregroundColor(.secondary)
                    Button("Close") { dismiss() }
                        .buttonStyle(AccentPillButtonStyle())
                }
            } else if showQueue {
                QueueView { showQueue = false }
                    .transition(.move(edge: .trailing))
            } else if showLyrics {
                LyricsView(
                    structured: lyrics,
                    plain: plainLyrics,
                    currentTime: player.currentTime,
                    onSeek: { player.seek(to: $0) },
                    onDismiss: { showLyrics = false }
                )
                .transition(.move(edge: .trailing))
            } else {
                mainPlayerView.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: showQueue)
        .animation(.easeInOut(duration: 0.3), value: showLyrics)
        // Menu steps back one level at a time — lyrics/queue → player →
        // close — wherever focus is inside this screen.
        .onExitCommand {
            if showLyrics {
                showLyrics = false
            } else if showQueue {
                showQueue = false
            } else {
                dismiss()
            }
        }
        .onChange(of: player.currentSong?.id) {
            // Queue cleared or playback stopped: nothing left to show here.
            guard player.currentSong != nil else {
                dismiss()
                return
            }
            // Lyrics and queue stay open across track changes; lyrics follow
            // the new track.
            Task { await loadLyrics() }
        }
        .task {
            async let playlistsLoaded: Void = LibraryStore.shared.loadPlaylists()
            await loadLyrics()
            await playlistsLoaded
        }
        .confirmationDialog("Sleep timer", isPresented: $showSleepTimer, titleVisibility: .visible) {
            SleepTimerMenuItems()
        } message: {
            Text("Stops the music at the end of this song, or after a while.")
        }
        // Radio, and going to the song's album or artist (see `TVNavigator`).
        .confirmationDialog(player.currentSong?.title ?? "", isPresented: $showMore, titleVisibility: .visible) {
            if let song = player.currentSong {
                Button("Rate") { showRating = true }
                Button("Start radio") { Task { await player.startRadio(from: song) } }
                if song.albumId != nil {
                    Button("Go to album") { Task { await TVNavigator.shared.goToAlbum(of: song) } }
                }
                if song.artistId != nil {
                    Button("Go to artist") { Task { await TVNavigator.shared.goToArtist(of: song) } }
                }
            }
        }
        .confirmationDialog("Rate this song", isPresented: $showRating, titleVisibility: .visible) {
            if let song = player.currentSong { RatingChoices(song: song) }
        } message: {
            if let song = player.currentSong {
                Text("\(song.title): \(Rating.title(LibraryStore.shared.rating(of: song)).lowercased())")
            }
        }
        .confirmationDialog("Add to playlist", isPresented: $showAddToPlaylist, titleVisibility: .visible) {
            Button("New playlist…") {
                newPlaylistName = ""
                showNewPlaylistAlert = true
            }
            ForEach(playlists) { playlist in
                Button(playlist.name) {
                    if let song = player.currentSong {
                        Task { await PlaylistAdder.shared.add(songIDs: [song.id], to: playlist) }
                    }
                }
            }
        }
        .alert("New playlist", isPresented: $showNewPlaylistAlert) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                if !newPlaylistName.isEmpty {
                    Task {
                        if let song = player.currentSong {
                            _ = await PlaylistAdder.shared.create(name: newPlaylistName, songIDs: [song.id])
                        }
                        newPlaylistName = ""
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                newPlaylistName = ""
            }
        }
    }

    // MARK: - Main Player Layout
    var mainPlayerView: some View {
        HStack(alignment: .center, spacing: 60) {
            // Left: Cover Art
            CoverArtView(id: player.currentSong?.coverArt, size: 600)
                .frame(width: 400, height: 400)
                .cornerRadius(20)
                .shadow(color: .black.opacity(0.6), radius: 40, y: 20)

            // Right: Info + Controls
            VStack(alignment: .leading, spacing: 24) {

                // Track info + dismiss button row
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let song = player.currentSong {
                            Text(song.title)
                                .font(.largeTitle).bold().lineLimit(2)
                            Text(song.artist ?? "")
                                .font(.title2).foregroundColor(.secondary)
                            Text(song.album ?? "")
                                .font(.headline).foregroundColor(.secondary)
                            let rating = LibraryStore.shared.rating(of: song)
                            if rating > 0 {
                                Text(Rating.stars(rating))
                                    .font(.headline)
                                    .foregroundColor(appState.accentColor)
                                    .accessibilityLabel(Rating.title(rating))
                                    .accessibilityIdentifier("nowPlaying.rating")
                            }
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 12) {
                        // Dismiss — clearly interactive button, no allowsHitTesting wrapping
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.down.circle.fill")
                                .font(.title).foregroundColor(.white.opacity(0.7))
                        }
                        .buttonStyle(AccentIconButtonStyle())
                        .accessibilityLabel("Close player")

//                        if let song = player.currentSong { FormatBadge(song: song) }

                        // Star button — tappable
                        Button {
                            if let song = player.currentSong {
                                Task { await LibraryStore.shared.toggleStar(.song, id: song.id, isStarred: isStarred) }
                            }
                        } label: {
                            Image(systemName: isStarred ? "heart.fill" : "heart")
                                .foregroundColor(isStarred ? .red : .white.opacity(0.7))
                                .font(.title2)
                        }
                        .buttonStyle(AccentIconButtonStyle())
                        .accessibilityLabel(isStarred ? "Remove from Favourites" : "Add to Favourites")
                    }
                }

                // Progress bar + timestamps
                VStack(spacing: 8) {
                    ProgressSlider(value: player.currentTime, total: player.duration) { player.seek(to: $0) }
                    HStack {
                        Text(formatTime(player.currentTime))
                            .font(.callout.monospacedDigit()).foregroundColor(.secondary)
                        Spacer()
                        if let error = player.playbackError {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        } else if player.isBuffering {
                            HStack(spacing: 6) {
                                ProgressView().scaleEffect(0.7)
                                Text("Buffering").font(.callout).foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Text(formatTime(player.duration))
                            .font(.callout.monospacedDigit()).foregroundColor(.secondary)
                    }
                }

                // Transport controls — use .buttonStyle(CardlessButtonStyle()) + .focusable()
                // They live inside a full-screen view with TabView disabled,
                // so the focus engine will find ONLY these buttons
                HStack(spacing: 60) {
                    TransportButton(icon: "shuffle", label: "Shuffle", isToggled: player.isShuffled) { player.toggleShuffle() }
                    TransportButton(icon: "backward.fill", label: "Previous") { player.skipPrevious() }
                    PlayPauseButton(isPlaying: player.isPlaying) { player.togglePlayPause() }
                    TransportButton(icon: "forward.fill", label: "Next") { player.skipNext() }
                    RepeatTransportButton(mode: player.repeatMode) { player.cycleRepeat() }
                }

                // Secondary: Queue, Lyrics, Sleep timer, Add to playlist
                HStack(spacing: 36) {
                    SecondaryActionButton(title: "Queue", icon: "list.bullet.indent") {
                        withAnimation { showQueue = true }
                    }
                    SecondaryActionButton(title: "Lyrics", icon: "text.quote") {
                        withAnimation { showLyrics = true }
                    }
                    .disabled(lyrics.isEmpty && plainLyrics?.value == nil)

                    // All alike: the choices open a sheet, which works
                    // better with the remote than a menu, and looks the same.
                    SecondaryActionButton(title: player.sleepTimer == nil ? "Sleep timer" : sleepTimerTitle,
                                          icon: player.sleepTimer == nil ? "moon.zzz" : "moon.fill") {
                        showSleepTimer = true
                    }
                    SecondaryActionButton(title: "Add to playlist", icon: "text.badge.plus") {
                        showAddToPlaylist = true
                    }
                    SecondaryActionButton(title: "More", icon: "ellipsis") {
                        showMore = true
                    }
                }
                // Down reaches this row from any control above, even one
                // right over Lyrics when the song has none.
                .focusSection()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 80)
        .padding(.vertical, 50)
    }

    /// "End of song" or "23 min left".
    private var sleepTimerTitle: String {
        switch player.sleepTimer {
        case .endOfSong?: return "End of song"
        case .minutes?:
            let left = max(0, (player.sleepTimerEnds ?? .now).timeIntervalSinceNow)
            return "\(max(1, Int((left / 60).rounded(.up)))) min left"
        case nil: return "Sleep timer"
        }
    }

    private func loadLyrics() async {
        guard let song = player.currentSong else { return }
        lyricsLoading = true
        async let structured = try? SubsonicClient.shared.getLyricsBySongId(id: song.id)
        async let plain = try? SubsonicClient.shared.getLyrics(artist: song.artist, title: song.title)
        lyrics = await structured ?? []
        plainLyrics = await plain
        lyricsLoading = false
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "--:--" }
        return String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

// MARK: - Secondary Action Button
struct SecondaryActionButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.callout)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 20).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10)
                    .fill(Color.clear))
                .foregroundColor(isFocused ? appAccent : .white.opacity(0.85))
                .animation(.easeInOut(duration: 0.12), value: isFocused)
        }
        .buttonStyle(CardlessButtonStyle())
        .focused($isFocused)
    }
}

// MARK: - Transport Button
struct TransportButton: View {
    let icon: String
    /// Spoken by VoiceOver (the button shows only an icon).
    let label: String
    var isToggled: Bool = false
    let action: () -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 30))
                    .foregroundColor((isFocused || isToggled) ? appAccent : .white.opacity(0.85))
                    .frame(width: 72, height: 72)
                    .background(Color.clear)
                    .clipShape(Circle())
                
                Circle()
                    .fill(isToggled ? appAccent : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .animation(.easeInOut(duration: 0.12), value: isFocused)
        }
        .buttonStyle(CardlessButtonStyle())
        .focused($isFocused)
        .accessibilityLabel(label)
        .accessibilityValue(isToggled ? "On" : "")
    }
}

// MARK: - Play/Pause Button
struct PlayPauseButton: View {
    let isPlaying: Bool
    let action: () -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.clear)
                    .frame(width: 86, height: 86)
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 36, weight: .black))
                    .foregroundColor(isFocused ? appAccent : .white.opacity(0.85))
            }
            .animation(.easeInOut(duration: 0.12), value: isFocused)
        }
        .buttonStyle(CardlessButtonStyle())
        .focused($isFocused)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }
}

// MARK: - Repeat Button
struct RepeatTransportButton: View {
    let mode: RepeatMode
    let action: () -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    ZStack {
                        Circle()
                            .fill(Color.clear)
                            .frame(width: 72, height: 72)
                        Image(systemName: mode.icon)
                            .font(.system(size: 30))
                            .foregroundColor((isFocused || mode != .off) ? appAccent : .white.opacity(0.85))
                    }
                    if mode == .one {
                        Text("1")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white).padding(3)
                            .background(appAccent).clipShape(Circle())
                            .offset(x: -16, y: 16)
                    }
                }
                
                Circle()
                    .fill(mode != .off ? appAccent : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .animation(.easeInOut(duration: 0.12), value: isFocused)
        }
        .buttonStyle(CardlessButtonStyle())
        .focused($isFocused)
        .accessibilityLabel("Repeat")
        .accessibilityValue(mode == .off ? "Off" : mode == .all ? "All" : "One")
    }
}

// MARK: - Progress Slider
struct ProgressSlider: View {
    let value: Double
    let total: Double
    let onSeek: (Double) -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.appAccent) private var appAccent

    var progress: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, value / total))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(isFocused ? 0.35 : 0.2))
                    .frame(height: isFocused ? 10 : 6)
                Capsule().fill(isFocused ? appAccent : Color.white)
                    .frame(width: geo.size.width * CGFloat(progress), height: isFocused ? 10 : 6)
                Circle().fill(Color.white)
                    .frame(width: isFocused ? 26 : 16, height: isFocused ? 26 : 16)
                    .shadow(radius: 4)
                    .offset(x: geo.size.width * CGFloat(progress) - (isFocused ? 13 : 8))
            }
            .animation(.easeInOut(duration: 0.12), value: isFocused)
        }
        .frame(height: 30)
        .focusable()
        .focused($isFocused)
        .onMoveCommand { direction in
            switch direction {
            case .left:  onSeek(max(0, value - 10))
            case .right: onSeek(min(total, value + 10))
            default: break
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Self.spoken(value)) of \(Self.spoken(total))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSeek(min(total, value + 10))
            case .decrement: onSeek(max(0, value - 10))
            @unknown default: break
            }
        }
    }

    /// "2 minutes 5 seconds", for VoiceOver.
    private static func spoken(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "unknown" }
        return Duration.seconds(Int(seconds)).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}
