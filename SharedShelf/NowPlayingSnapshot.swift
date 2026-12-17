// SharedShelf/NowPlayingSnapshot.swift
import Foundation

// What the Now Playing widget and the Play/Pause control show: the song the
// app is on, whether it's playing, and where it was at a moment, so the
// widget's progress bar can move by itself. The iPhone app saves it when
// any of that changes (see the app's `NowPlayingPublisher`).

nonisolated struct NowPlayingSnapshot: Codable, Equatable, Sendable {
    let serverID: UUID
    let songID: String
    let title: String
    let artist: String?
    let album: String?
    /// The cover's file name in `ShelfStorage.coversDirectory`, if saved.
    let coverFile: String?
    /// Playing, or about to (a song still loading counts: Play was pressed).
    let isPlaying: Bool
    let isStarred: Bool
    /// Seconds into the song at `savedAt`.
    let position: Double
    /// The song's length in seconds (0 if unknown).
    let duration: Double
    let savedAt: Date

    /// When the song started, as if it had played without a break up to
    /// `savedAt`: a progress bar from here to `endDate` moves in step.
    var startDate: Date { savedAt.addingTimeInterval(-position) }
    var endDate: Date { startDate.addingTimeInterval(duration) }

    /// Whether it says the same as `other`, apart from the time it was saved
    /// and where the song had got to (as long as that's where `other`
    /// expects it to be, give or take a couple of seconds).
    func matches(_ other: NowPlayingSnapshot) -> Bool {
        guard serverID == other.serverID, songID == other.songID, title == other.title,
              artist == other.artist, album == other.album, coverFile == other.coverFile,
              isPlaying == other.isPlaying, isStarred == other.isStarred,
              abs(duration - other.duration) < 1 else { return false }
        let expected = isPlaying ? position + other.savedAt.timeIntervalSince(savedAt) : position
        return abs(expected - other.position) < 2
    }
}

/// The widgets' and the control's kinds: what the app names to have them redrawn.
nonisolated enum WidgetKinds {
    static let recentlyPlayed = "RecentlyPlayed"
    static let favourites = "Favourites"
    static let nowPlaying = "NowPlaying"
    static let playPauseControl = "com.wonderworks.earsonics.PlayPause"
}

extension ShelfStorage {
    private static var nowPlayingURL: URL? { directory?.appendingPathComponent("nowPlaying.json") }

    static func loadNowPlaying() -> NowPlayingSnapshot? {
        guard let url = nowPlayingURL, let data = try? Data(contentsOf: url) else { return nil }
        // Dates as plain numbers (the default), fractions of a second and
        // all: the progress bar is placed from `savedAt`.
        return try? JSONDecoder().decode(NowPlayingSnapshot.self, from: data)
    }

    /// Saves what's playing, or (with nil) that nothing is.
    static func saveNowPlaying(_ snapshot: NowPlayingSnapshot?) throws {
        guard let url = nowPlayingURL else { return }
        guard let snapshot else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
}
