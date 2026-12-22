// earsonics-iOS/Intents/PlaybackIntents.swift
import AppIntents
import EarsonicsCore

// Siri and Shortcuts on iPhone and iPad: "Play my downloads in earsonics",
// the widgets' buttons and the phrases Siri knows (EarsonicsShortcuts). The
// intents both apps have (favourites, shuffle, a playlist) are in
// SharedApp/SiriPlayback.
// Audio playback intents, so Siri starts the music without opening the app
// (on the phone or in CarPlay). Pausing, skipping and resuming already work
// through the system's media controls.
//
// The intent type names and the playlist entity's id are what saved
// shortcuts store: don't rename them.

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
