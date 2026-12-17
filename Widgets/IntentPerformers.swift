// Widgets/IntentPerformers.swift
import AppIntents

// The widgets' and the control's buttons are audio playback intents, which
// the system performs in the app (earsonics-iOS/Intents/PlaybackIntents),
// where the player is. The extension needs the types to name them in its
// buttons, and a `perform()` to compile; these never run.

extension PlayAlbumIntent {
    func perform() async throws -> some IntentResult { .result() }
}

extension PlayFavouritesIntent {
    func perform() async throws -> some IntentResult { .result() }
}

extension TogglePlaybackIntent {
    func perform() async throws -> some IntentResult { .result() }
}

extension SetPlayingIntent {
    func perform() async throws -> some IntentResult { .result() }
}

extension NextSongIntent {
    func perform() async throws -> some IntentResult { .result() }
}

extension PreviousSongIntent {
    func perform() async throws -> some IntentResult { .result() }
}

extension SetFavouriteSongIntent {
    func perform() async throws -> some IntentResult { .result() }
}
