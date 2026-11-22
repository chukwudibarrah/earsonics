// SharedApp/PlaySource.swift
import Foundation
import EarsonicsCore

/// Which mix page started the current queue. Albums, artists, playlists and
/// genres are known from the queue's context; a mix (Songs, Favourites,
/// Downloads) isn't, so the page that played it is noted here. The note is
/// tied to the queue's first entry, so it lapses as soon as anything else
/// replaces the queue.
@MainActor @Observable
final class PlaySource {
    static let shared = PlaySource()
    private var key: String?
    private var entryID: UUID?

    func record(_ key: String?) {
        self.key = key
        entryID = key == nil ? nil : AudioPlayerService.shared.playQueue.entries.first?.id
    }

    func isPlaying(_ key: String) -> Bool {
        guard key == self.key, let entryID else { return false }
        return AudioPlayerService.shared.playQueue.entries.contains { $0.id == entryID }
    }
}

extension PlaySource {
    /// Whether a page's own list is what's playing: by its queue context
    /// (an album, artist, playlist or genre), or for a mix page (Tracks,
    /// Favourites…) by the page's name.
    func isPlaying(context: PlayContext?, source: String? = nil) -> Bool {
        let player = AudioPlayerService.shared
        guard player.currentSong != nil else { return false }
        if let source { return isPlaying(source) }
        guard let context, context != .mix else { return false }
        return player.playQueue.context == context
    }
}
