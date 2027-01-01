// earsonics-iOS/NowPlaying/PlayerControls.swift
import SwiftUI
import EarsonicsCore

// Controls shared by the full Now Playing screen, the iPad player card and
// the iPhone mini player.

/// Elapsed and remaining time with a draggable position.
struct Scrubber: View {
    /// Tells the full screen's slider apart from the iPad card's.
    var identifier = "player.position"
    private let player = AudioPlayerService.shared
    @State private var dragValue: Double?
    @State private var settle: Task<Void, Never>?

    var body: some View {
        let total = max(player.duration, 1)   // a slider needs a range, even with nothing playing
        let current = dragValue ?? player.currentTime
        VStack(spacing: 4) {
            Slider(value: Binding(get: { min(current, total) }, set: drag), in: 0...total) { editing in
                if !editing, let value = dragValue { commit(value) }
            }
            .accessibilityLabel("Position")
            .accessibilityIdentifier(identifier)
            .accessibilityValue("\(Self.time(current)) of \(Self.time(player.duration))")
            HStack {
                Text(Self.time(current))
                Spacer()
                Text("-" + Self.time(max(player.duration - current, 0)))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    /// The slider doesn't always report the end of a drag, so a seek also
    /// happens once the thumb has rested for a moment.
    private func drag(to value: Double) {
        dragValue = value
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            commit(value)
        }
    }

    private func commit(_ value: Double) {
        settle?.cancel()
        player.seek(to: value)
        // Keep showing where it was dragged until playback gets there: a
        // song that's still streaming takes a moment to reach a later spot,
        // and the thumb shouldn't jump back meanwhile.
        settle = Task {
            // Converted (MP3) streams can only seek as far as they've
            // downloaded, so a long jump can take a while.
            let deadline = Date.now.addingTimeInterval(30)
            repeat {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
            } while abs(player.currentTime - value) > 2 && Date.now < deadline
            dragValue = nil
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Shuffle, previous, play/pause, next and repeat.
struct TransportControls: View {
    private let player = AudioPlayerService.shared

    var body: some View {
        HStack {
            Button("Shuffle", systemImage: "shuffle") { player.toggleShuffle() }
                .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityValue(player.isShuffled ? "On" : "Off")
            Spacer()
            Button("Previous", systemImage: "backward.fill") { player.skipPrevious() }
                .font(.title)
                .accessibilityIdentifier("nowPlaying.previous")
            Spacer()
            Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.circle.fill" : "play.circle.fill") {
                player.togglePlayPause()
            }
            .font(.system(size: 72))
            .contentTransition(.symbolEffect(.replace))
            .accessibilityIdentifier("nowPlaying.playPause")
            Spacer()
            Button("Next", systemImage: "forward.fill") { player.skipNext() }
                .font(.title)
                .accessibilityIdentifier("nowPlaying.next")
            Spacer()
            Button("Repeat", systemImage: player.repeatMode == .one ? "repeat.1" : "repeat") { player.cycleRepeat() }
                .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .accessibilityValue(player.repeatMode == .off ? "Off" : player.repeatMode == .all ? "All" : "One")
        }
        .labelStyle(.iconOnly)
        .symbolButton(size: 44)
        .font(.title3)
    }
}

/// The heart for the playing song.
struct FavouriteButton: View {
    let song: Song
    var font: Font = .title2
    /// For UI tests: the album's heart shares its labels, and the pages
    /// behind Now Playing stay in the element tree.
    var identifier = "songFavourite"
    private var isStarred: Bool { LibraryStore.shared.isStarred(.song, id: song.id, fetched: song.starred) }

    var body: some View {
        Button(isStarred ? "Remove from Favourites" : "Add to Favourites", systemImage: isStarred ? "heart.fill" : "heart") {
            Task { await LibraryStore.shared.toggleStar(.song, id: song.id, isStarred: isStarred) }
        }
        .labelStyle(.iconOnly)
        .font(font)
        .foregroundStyle(isStarred ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .sensoryFeedback(.selection, trigger: isStarred)
        .symbolButton()
        .contentTransition(.symbolEffect(.replace))
        .accessibilityIdentifier(identifier)
    }
}


/// Adds the playing song to a playlist, or to a new one.
struct AddToPlaylistButton: View {
    let song: Song
    var font: Font = .title2
    @State private var asksForName = false
    @State private var newName = ""

    var body: some View {
        Menu {
            ForEach(LibraryStore.shared.playlists) { playlist in
                Button(playlist.name, systemImage: "music.note.list") {
                    Task { await PlaylistAdder.shared.add(songIDs: [song.id], to: playlist) }
                }
            }
            if !LibraryStore.shared.playlists.isEmpty { Divider() }
            Button("New Playlist…", systemImage: "plus") { asksForName = true }
        } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
                .labelStyle(.iconOnly)
                .font(font)
                .foregroundStyle(.secondary)
        }
        .menuOrder(.fixed)
        .iconMenu()
        // Menus take the accent colour; match the heart beside it.
        .tint(.secondary)
        .task { await LibraryStore.shared.loadPlaylists() }
        .alert("New Playlist", isPresented: $asksForName) {
            TextField("Name", text: $newName)
            Button("Create") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                newName = ""
                guard !name.isEmpty else { return }
                Task {
                    _ = await PlaylistAdder.shared.create(name: name, songIDs: [song.id])
                    await LibraryStore.shared.loadPlaylists(force: true)
                }
            }
            Button("Cancel", role: .cancel) { newName = "" }
        } message: {
            Text("“\(song.title)” is added to it.")
        }
    }
}

/// The ••• menu for the playing song. Pages open in the current tab (Now
/// Playing closes first); a link inside the full-screen cover had nowhere to
/// go.
struct NowPlayingMenu: View {
    let song: Song
    @Environment(\.openRoute) private var openRoute
    private let player = AudioPlayerService.shared
    private var isStarred: Bool { LibraryStore.shared.isStarred(.song, id: song.id, fetched: song.starred) }

    var body: some View {
        Button(isStarred ? "Remove from Favourites" : "Add to Favourites", systemImage: isStarred ? "heart.slash" : "heart") {
            Task { await LibraryStore.shared.toggleStar(.song, id: song.id, isStarred: isStarred) }
        }
        RatingMenu(song: song)
        AddToPlaylistMenu(songIDs: [song.id])
        SongDownloadMenuItem(song: song)
        Divider()
        Button("Shuffle", systemImage: player.isShuffled ? "checkmark" : "shuffle") { player.toggleShuffle() }
        Button(player.repeatMode.menuTitle, systemImage: player.repeatMode == .one ? "repeat.1" : "repeat") {
            player.cycleRepeat()
        }
        Menu("Sleep Timer", systemImage: "moon.zzz") { SleepTimerMenuItems() }
        Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") { Task { await player.startRadio(from: song) } }
        Divider()
        if let albumId = song.albumId {
            Button("Go to Album", systemImage: "square.stack") {
                openRoute(.albumID(id: albumId, name: song.album ?? ""))
            }
        }
        if let artistId = song.artistId {
            Button("Go to Artist", systemImage: "music.mic") {
                openRoute(.artistID(id: artistId, name: song.artist ?? ""))
            }
        }
    }
}

extension RepeatMode {
    /// What the repeat menu item says: the mode it's in now.
    var menuTitle: String {
        switch self {
        case .off: "Repeat: Off"
        case .all: "Repeat: All"
        case .one: "Repeat: One"
        }
    }
}

extension EnvironmentValues {
    /// Opens a page in the current tab, closing Now Playing first (set by
    /// the tab view).
    @Entry var openRoute: (Route) -> Void = { _ in }
}
