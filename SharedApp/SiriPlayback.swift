// SharedApp/SiriPlayback.swift
import AppIntents
import EarsonicsCore

// Siri and Shortcuts on every device: "Play my favourites in earsonics",
// "Shuffle my music in earsonics" and a playlist by name. Audio playback
// intents, so Siri starts the music without opening the app. Each app lists
// its phrases itself (EarsonicsShortcuts on iPhone and iPad, TVShortcuts on
// Apple TV).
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
enum IntentPlayback {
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

#if os(tvOS)
/// Siri's "Play my favourites". (On iPhone and iPad it's declared with the
/// widgets' intents, in SharedShelf/ShelfIntents, as the Favourites widget
/// uses it too; that file isn't in the Apple TV app.)
struct PlayFavouritesIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Favourites"
    static let description = IntentDescription("Shuffles the songs you’ve starred.")
}
#endif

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
