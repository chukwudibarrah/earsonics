// EarsonicsCore/LibrarySongs.swift
import Foundation

/// The whole library's songs, for the Songs (iPhone, iPad) and Tracks
/// (Apple TV) lists. An empty search lists every song, but only in pages and
/// in the server's order (Navidrome's is by artist), and nothing in the
/// Subsonic API sorts it otherwise. So the list loads every page and sorts
/// by title itself. It used to show the pages as they came, by artist, and
/// its Shuffle mixed only the songs loaded so far: the first page, the
/// artists from A to about B.
public enum LibrarySongs {
    /// Songs per request.
    public static let pageSize = 500
    /// The most songs a queue started from the list holds: the whole library
    /// would make the queue (saved on the device and the server) huge.
    public static let queueLimit = 500

    /// Every song, sorted by title. `progress` is told how many have arrived.
    public static func loadAll(server: Server? = nil,
                               progress: (Int) -> Void = { _ in }) async throws -> [Song] {
        var songs: [Song] = []
        var seen: Set<String> = []
        while true {
            try Task.checkCancellation()
            let page = try await SubsonicClient.shared.search(query: "", artistCount: 0, albumCount: 0,
                                                              songCount: pageSize, songOffset: songs.count,
                                                              server: server).songs
            // Defensive: a server could repeat a song across pages.
            songs += page.filter { seen.insert($0.id).inserted }
            progress(songs.count)
            if page.count < pageSize { break }
        }
        return sortedByTitle(songs)
    }

    /// By title as people read it ("Track 2" before "Track 10", case
    /// ignored), then by artist and album for songs with the same title.
    public static func sortedByTitle(_ songs: [Song]) -> [Song] {
        songs.sorted { a, b in
            for (x, y) in [(a.title, b.title), (a.artist ?? "", b.artist ?? ""), (a.album ?? "", b.album ?? "")] {
                let order = x.localizedStandardCompare(y)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return a.id < b.id
        }
    }

    /// The queue for playing `songs` from `index`: that song and the ones
    /// after it, at most `limit`, so the tapped song is first.
    public static func queue(_ songs: [Song], from index: Int, limit: Int = queueLimit) -> [Song] {
        guard songs.indices.contains(index) else { return [] }
        return Array(songs[index..<min(songs.count, index + limit)])
    }

    /// A shuffle of the whole library: random songs from every artist and
    /// album, picked by the server. Autoplay carries on when they run out.
    public static func shuffled(server: Server? = nil) async throws -> [Song] {
        try await SubsonicClient.shared.getRandomSongs(size: queueLimit, server: server)
    }
}
