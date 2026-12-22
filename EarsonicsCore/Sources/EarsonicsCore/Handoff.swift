// EarsonicsCore/Handoff.swift
import Foundation

/// What one device hands off to another (iPhone, iPad): the server, the song
/// and where it had got to. The queue itself travels through the server's
/// saved play queue, as for "continue from another device".
public nonisolated struct HandoffState: Equatable, Sendable {
    /// The activity type, also listed under NSUserActivityTypes in Info.plist.
    public static let activityType = "com.wonderworks.earsonics.listening"

    public let serverURL: String
    public let username: String
    public let songID: String
    /// Seconds into the song when saved.
    public let position: Double
    public let isPlaying: Bool
    public let savedAt: Date

    public init(serverURL: String, username: String, songID: String, position: Double, isPlaying: Bool,
                savedAt: Date) {
        self.serverURL = serverURL
        self.username = username
        self.songID = songID
        self.position = position
        self.isPlaying = isPlaying
        self.savedAt = savedAt
    }

    /// Where the song has got to by `date`: on, if it was playing.
    public func position(at date: Date) -> Double {
        isPlaying ? position + max(date.timeIntervalSince(savedAt), 0) : position
    }

    /// The same server and account on this device, if it has them (devices
    /// don't share server ids, so it goes by address and user name).
    public func server(in servers: [Server]) -> Server? {
        servers.first { Self.normalised($0.url) == Self.normalised(serverURL) && $0.username == username }
    }

    private static func normalised(_ url: String) -> String {
        var url = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while url.hasSuffix("/") { url.removeLast() }
        return url
    }

    // MARK: Activity user info

    public var userInfo: [String: Any] {
        ["server": serverURL, "user": username, "song": songID, "position": position, "playing": isPlaying,
         "saved": savedAt.timeIntervalSince1970]
    }

    public init?(userInfo: [AnyHashable: Any]?) {
        guard let info = userInfo, let server = info["server"] as? String, let user = info["user"] as? String,
              let song = info["song"] as? String, let position = info["position"] as? Double,
              let playing = info["playing"] as? Bool, let saved = info["saved"] as? Double else { return nil }
        self.init(serverURL: server, username: user, songID: song, position: position, isPlaying: playing,
                  savedAt: Date(timeIntervalSince1970: saved))
    }
}

public nonisolated enum HandoffPlayback {
    /// The server's saved queue, at the handed-off song: the queue saved as
    /// the other device played it, if the song is in it (the queue may have
    /// been saved before it moved on to the song). Nil if it isn't.
    public static func queue(from remote: SubsonicClient.RemotePlayQueue?, songID: String,
                             repeatMode: RepeatMode) -> PlayQueue? {
        guard let remote, !remote.songs.isEmpty else { return nil }
        let index: Int
        if remote.songs.indices.contains(remote.currentIndex), remote.songs[remote.currentIndex].id == songID {
            index = remote.currentIndex
        } else if let found = remote.songs.firstIndex(where: { $0.id == songID }) {
            index = found
        } else {
            return nil
        }
        return PlayQueue(entries: remote.songs.map { QueueEntry(song: $0) }, currentIndex: index,
                         repeatMode: repeatMode, context: .mix)
    }
}
