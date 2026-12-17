// earsonics-iOS/Intents/PlaybackIntents.swift
import AppIntents
import EarsonicsCore

// Siri and Shortcuts: "Play my favourites in earsonics", "Shuffle my music in
// earsonics", "Play my downloads in earsonics", and a playlist by name.
// Audio playback intents, so Siri starts the music without opening the app
// (on the phone or in CarPlay). Pausing, skipping and resuming already work
// through the system's media controls.
//
// The intent type names and the playlist entity's id are what saved
// shortcuts store: don't rename them.

/// Why an intent couldn't play, in words Siri can say.
enum PlaybackIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noServer
    case nothingToPlay
    case unreachable
    case otherServer

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noServer:      "Add your music server in earsonics first."
        case .nothingToPlay: "There’s nothing to play."
        case .unreachable:   "earsonics can’t reach your music server."
        case .otherServer:   "That’s on another server. Open earsonics to update the widget."
        }
    }
}

/// Starts the app's state (the active server, the saved queue) if Siri
/// launched the app in the background, and loads `songs`.
@MainActor
private enum IntentPlayback {
    static func prepare() throws {
        let appState = AppState.shared
        guard appState.serverStore.activeServer != nil else { throw PlaybackIntentError.noServer }
    }

    /// Makes sure there's a queue: if the app was only just started for
    /// this, the saved one is brought back (as the "On launch" setting
    /// says), or else the song the Now Playing widget showed is loaded.
    /// True if the queue had to be loaded.
    @discardableResult
    static func loadQueueIfNeeded() async throws -> Bool {
        try prepare()
        let player = AudioPlayerService.shared
        guard player.currentSong == nil else { return false }
        await player.restoreSavedQueue()
        if player.currentSong == nil, let shown = ShelfStorage.loadNowPlaying(),
           shown.serverID == AppState.shared.serverStore.activeServer?.id,
           let song = try? await SubsonicClient.shared.getSong(id: shown.songID), player.currentSong == nil {
            player.load(songs: [song], startIndex: 0, context: .mix)
        }
        guard player.currentSong != nil else { throw PlaybackIntentError.nothingToPlay }
        return true
    }

    static func play(_ songs: [Song], shuffle: Bool, context: PlayContext = .mix) throws {
        guard !songs.isEmpty else { throw PlaybackIntentError.nothingToPlay }
        AudioPlayerService.shared.load(songs: songs, startIndex: shuffle ? Int.random(in: songs.indices) : 0,
                                       shuffle: shuffle, context: context)
        PlaySource.shared.record(nil)
    }
}

// Declared with the widgets' intents (SharedShelf/ShelfIntents), which the
// Favourites widget uses too.
extension PlayFavouritesIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentPlayback.prepare()
        guard let songs = try? await SubsonicClient.shared.getStarred().songs else {
            throw PlaybackIntentError.unreachable
        }
        try IntentPlayback.play(songs, shuffle: true)
        return .result()
    }
}

// Declared with the widgets' intents (SharedShelf/ShelfIntents).
extension PlayAlbumIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentPlayback.prepare()
        // A widget from before a server switch: its albums are on another server.
        guard AppState.shared.serverStore.activeServer?.id.uuidString == serverID else {
            throw PlaybackIntentError.otherServer
        }
        guard let songs = try? await SubsonicClient.shared.getAlbum(id: albumID).songs else {
            throw PlaybackIntentError.unreachable
        }
        try IntentPlayback.play(songs, shuffle: false, context: .album(id: albumID))
        return .result()
    }
}

// The Now Playing widget's buttons and the Play/Pause control, declared
// with the other widget intents (SharedShelf/ShelfIntents).
extension TogglePlaybackIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        let player = AudioPlayerService.shared
        // Just loaded: play it (a restored queue may already be playing).
        if try await IntentPlayback.loadQueueIfNeeded() {
            player.play()
        } else {
            player.togglePlayPause()
        }
        return .result()
    }
}

extension SetPlayingIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        let player = AudioPlayerService.shared
        if value {
            try await IntentPlayback.loadQueueIfNeeded()
            player.play()
        } else {
            player.pause()
        }
        return .result()
    }
}

extension NextSongIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentPlayback.loadQueueIfNeeded()
        AudioPlayerService.shared.skipNext()
        return .result()
    }
}

extension PreviousSongIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentPlayback.loadQueueIfNeeded()
        AudioPlayerService.shared.skipPrevious()
        return .result()
    }
}

extension SetFavouriteSongIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentPlayback.prepare()
        guard AppState.shared.serverStore.activeServer?.id.uuidString == serverID else {
            throw PlaybackIntentError.otherServer
        }
        // "Toggle" from the other state lands on `favourite`.
        await LibraryStore.shared.toggleStar(.song, id: songID, isStarred: !favourite)
        return .result()
    }
}

struct ShuffleLibraryIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Shuffle My Music"
    static let description = IntentDescription("Plays a random mix from your whole library, and keeps it going.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentPlayback.prepare()
        guard let songs = try? await SubsonicClient.shared.getRandomSongs(size: 200) else {
            throw PlaybackIntentError.unreachable
        }
        try IntentPlayback.play(songs, shuffle: false)
        return .result()
    }
}

struct PlayDownloadsIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Downloads"
    static let description = IntentDescription("Shuffles the music downloaded to this device. Works without a connection.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentPlayback.prepare()
        guard let server = AppState.shared.serverStore.activeServer else { throw PlaybackIntentError.noServer }
        try IntentPlayback.play(DownloadStore.shared.downloadedSongs(serverID: server.id), shuffle: true)
        return .result()
    }
}

struct PlayPlaylistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Playlist"
    static let description = IntentDescription("Plays one of your playlists.")

    @Parameter(title: "Playlist")
    var playlist: PlaylistEntity

    @Parameter(title: "Shuffle", default: false)
    var shuffle: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$playlist)") { \.$shuffle }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentPlayback.prepare()
        guard let songs = try? await SubsonicClient.shared.getPlaylist(id: playlist.id).songs else {
            throw PlaybackIntentError.unreachable
        }
        try IntentPlayback.play(songs, shuffle: shuffle, context: .playlist(id: playlist.id))
        return .result()
    }
}

/// A playlist on the active server. Its id is the server's playlist id.
struct PlaylistEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static let defaultQuery = PlaylistQuery()

    let id: String
    let name: String
    let songCount: Int?

    var displayRepresentation: DisplayRepresentation {
        if let songCount {
            DisplayRepresentation(title: "\(name)", subtitle: "\(songCount) songs")
        } else {
            DisplayRepresentation(title: "\(name)")
        }
    }

    init(_ playlist: Playlist) {
        id = playlist.id
        name = playlist.name
        songCount = playlist.songCount
    }
}

struct PlaylistQuery: EntityStringQuery {
    @MainActor
    private func all() async throws -> [PlaylistEntity] {
        try IntentPlayback.prepare()
        return try await SubsonicClient.shared.getPlaylists().map(PlaylistEntity.init)
    }

    func entities(for identifiers: [PlaylistEntity.ID]) async throws -> [PlaylistEntity] {
        // One request for all of them.
        let wanted = Set(identifiers)
        return try await all().filter { wanted.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [PlaylistEntity] {
        try await all().filter { $0.name.localizedStandardContains(string) }
    }

    func suggestedEntities() async throws -> [PlaylistEntity] {
        try await all()
    }
}

struct EarsonicsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayFavouritesIntent(), phrases: [
            "Play my favourites in \(.applicationName)",
            "Play my favorites in \(.applicationName)",
            "Shuffle my favourites in \(.applicationName)",
        ], shortTitle: "Play Favourites", systemImageName: "heart.fill")
        AppShortcut(intent: ShuffleLibraryIntent(), phrases: [
            "Shuffle my music in \(.applicationName)",
            "Shuffle \(.applicationName)",
            "Play some music in \(.applicationName)",
        ], shortTitle: "Shuffle My Music", systemImageName: "shuffle")
        AppShortcut(intent: PlayPlaylistIntent(), phrases: [
            "Play \(\.$playlist) in \(.applicationName)",
            "Play my \(\.$playlist) playlist in \(.applicationName)",
            "Play a playlist in \(.applicationName)",
        ], shortTitle: "Play Playlist", systemImageName: "music.note.list")
        AppShortcut(intent: PlayDownloadsIntent(), phrases: [
            "Play my downloads in \(.applicationName)",
            "Play my offline music in \(.applicationName)",
        ], shortTitle: "Play Downloads", systemImageName: "arrow.down.circle.fill")
    }
}
