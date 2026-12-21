// earsonics/Intents/TVSiri.swift
import AppIntents
import Intents
import UIKit
import EarsonicsCore

// Siri on Apple TV. Unlike on iPhone, Siri doesn't pass a third-party app
// what was asked for by name ("Blue Lines by Massive Attack"), so it can't
// search the server. It can run the app's phrases below (shared with the
// iPhone app, in SharedApp/SiriPlayback), and asks the app to play music
// ("Play music in earsonics"), which carries on with the queue or shuffles.

/// The phrases Siri knows on Apple TV. ("Play my downloads" is iPhone and
/// iPad only.)
struct TVShortcuts: AppShortcutsProvider {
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
    }
}

/// Hands Siri's music requests to `TVSiriMediaHandler`.
final class TVSiriAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INPlayMediaIntent ? TVSiriMediaHandler() : nil
    }
}

/// "Play music in earsonics": carries on with the queue (the saved one, if
/// Siri has just started the app), or shuffles the library if there's none.
nonisolated final class TVSiriMediaHandler: NSObject, INPlayMediaIntentHandling, @unchecked Sendable {
    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let played = await Self.play(shuffle: intent.playShuffled ?? false)
        return INPlayMediaIntentResponse(code: played ? .success : .failure, userActivity: nil)
    }

    @MainActor
    private static func play(shuffle: Bool) async -> Bool {
        do {
            if !shuffle, (try? await IntentPlayback.loadQueueIfNeeded()) != nil {
                AudioPlayerService.shared.play()
                return true
            }
            try IntentPlayback.prepare()
            let songs = try await SubsonicClient.shared.getRandomSongs(size: 200)
            try IntentPlayback.play(songs, shuffle: false)
            return true
        } catch {
            return false
        }
    }
}
