// SharedShelf/ShelfIntents.swift
#if os(iOS)
import AppIntents

// The widgets' play buttons. Declared here, in both the iPhone app and the
// widget extension: a widget's button names its intent by type, and because
// these are audio playback intents the system performs them in the app,
// where the player is, starting it in the background if needed. Each target
// supplies `perform()` itself: the app plays (Intents/ShelfIntentPlayback),
// the extension's never runs (Widgets/IntentPerformers).
//
// The type names and parameter names are what saved shortcuts and placed
// widgets store: don't rename them.

/// Plays one album from the start.
struct PlayAlbumIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Album"
    static let description = IntentDescription("Plays an album from your music server.")
    /// Only from the widgets: on its own, an album id means nothing to a person.
    static let isDiscoverable = false

    @Parameter(title: "Album ID")
    var albumID: String

    /// The server the album is on, so a widget saved before a server switch
    /// doesn't play an unrelated album with the same id.
    @Parameter(title: "Server ID")
    var serverID: String

    init() {}

    init(albumID: String, serverID: UUID) {
        self.albumID = albumID
        self.serverID = serverID.uuidString
    }
}

/// Siri's "Play my favourites", and the Favourites widget's shuffle button.
struct PlayFavouritesIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Favourites"
    static let description = IntentDescription("Shuffles the songs you’ve starred.")
}
#endif
