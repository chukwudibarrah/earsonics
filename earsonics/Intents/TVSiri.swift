// earsonics/Intents/TVSiri.swift
import AppIntents

// Siri on Apple TV runs the app's phrases below (their intents are shared
// with the iPhone app, in SharedApp/SiriPlayback).
//
// The Apple TV app deliberately doesn't handle Siri's own music requests
// (INPlayMediaIntent): on Apple TV those don't say what was asked for (no
// mediaSearch), and while the app accepts them, Siri sends every "Play … in
// earsonics" there, these phrases included, so a playlist or favourites
// request could only carry on with the queue.

/// The phrases Siri knows on Apple TV. ("Play my downloads" is iPhone and
/// iPad only.) People say "on earsonics" as often as "in earsonics".
struct TVShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayFavouritesIntent(), phrases: [
            "Play my favourites in \(.applicationName)",
            "Play my favourites on \(.applicationName)",
            "Play my favorites in \(.applicationName)",
            "Play my favorites on \(.applicationName)",
            "Shuffle my favourites in \(.applicationName)",
            "Shuffle my favourites on \(.applicationName)",
        ], shortTitle: "Play Favourites", systemImageName: "heart.fill")
        AppShortcut(intent: ShuffleLibraryIntent(), phrases: [
            "Shuffle my music in \(.applicationName)",
            "Shuffle my music on \(.applicationName)",
            "Shuffle \(.applicationName)",
            "Play some music in \(.applicationName)",
            "Play some music on \(.applicationName)",
            "Play \(.applicationName)",
        ], shortTitle: "Shuffle My Music", systemImageName: "shuffle")
        AppShortcut(intent: PlayPlaylistIntent(), phrases: [
            "Play \(\.$playlist) in \(.applicationName)",
            "Play \(\.$playlist) on \(.applicationName)",
            "Play my \(\.$playlist) playlist in \(.applicationName)",
            "Play my \(\.$playlist) playlist on \(.applicationName)",
            "Play the \(\.$playlist) playlist on \(.applicationName)",
            "Play a playlist in \(.applicationName)",
        ], shortTitle: "Play Playlist", systemImageName: "music.note.list")
    }
}
