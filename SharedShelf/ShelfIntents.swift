// SharedShelf/ShelfIntents.swift
#if os(iOS)
import AppIntents

// The widgets' and the control's buttons. Declared here, in both the iPhone app and the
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

// MARK: - Now Playing widget and Play/Pause control

/// Plays or pauses (the Now Playing widget's button).
struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let isDiscoverable = false
}

/// Plays or pauses, saying which (the Control Center control: a toggle
/// sets a value).
struct SetPlayingIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause earsonics"
    static let isDiscoverable = false

    @Parameter(title: "Playing")
    var value: Bool
}

struct NextSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Song"
    static let isDiscoverable = false
}

struct PreviousSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous Song"
    static let isDiscoverable = false
}

/// Stars or unstars a song (the Now Playing widget's heart). Says which,
/// from what the widget showed: the app may not know the song's state if
/// it has moved on to another.
struct SetFavouriteSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Favourite Song"
    static let isDiscoverable = false

    @Parameter(title: "Song ID")
    var songID: String

    /// The server the song is on (see `PlayAlbumIntent.serverID`).
    @Parameter(title: "Server ID")
    var serverID: String

    @Parameter(title: "Favourite")
    var favourite: Bool

    init() {}

    init(songID: String, serverID: UUID, favourite: Bool) {
        self.songID = songID
        self.serverID = serverID.uuidString
        self.favourite = favourite
    }
}
#endif
