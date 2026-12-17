// Widgets/IntentPerformers.swift
import AppIntents

// The widgets' play buttons are audio playback intents, which the system
// performs in the app (earsonics-iOS/Intents/PlaybackIntents), where the
// player is. The extension needs the types to name them in its buttons, and
// a `perform()` to compile; these never run.

extension PlayAlbumIntent {
    func perform() async throws -> some IntentResult { .result() }
}

extension PlayFavouritesIntent {
    func perform() async throws -> some IntentResult { .result() }
}
