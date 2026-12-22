// SharedShelf/ShelfStorage.swift
import Foundation

// What the apps show outside themselves: the Top Shelf on Apple TV, and the
// Home Screen widgets on iPhone and iPad. The app writes a snapshot of a few
// albums (and their covers) into the shared App Group container; the
// extensions only read it, so they never talk to the server or see its
// password. Compiled into both apps and both extensions.

/// An album as the Top Shelf and the widgets show it.
nonisolated struct ShelfAlbum: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let artist: String?
    /// The cover's file name in `ShelfStorage.coversDirectory`, if it was saved.
    let coverFile: String?
}

/// The albums of one server, at one moment.
nonisolated struct ShelfSnapshot: Codable, Equatable, Sendable {
    /// The server the albums are on. An album id only means something there.
    let serverID: UUID
    let updated: Date
    let recent: [ShelfAlbum]
    let newest: [ShelfAlbum]
    let favourites: [ShelfAlbum]
}

nonisolated enum ShelfStorage {
    static let appGroup = "group.com.wonderworks.earsonics"

    /// Albums kept per list: the most a large widget or a Top Shelf row shows.
    static let albumsPerList = 10

    /// The shared container's folder for the snapshot and covers; nil if the
    /// App Group isn't available (a build without the entitlement).
    ///
    /// On Apple TV it's in the container's Library/Caches: a real one refuses
    /// writes anywhere else in there (the simulator doesn't). The system may
    /// empty it when space runs low; the app fills it again when next used.
    static var directory: URL? {
        let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        #if os(tvOS)
        return container?.appendingPathComponent("Library/Caches/Shelf", isDirectory: true)
        #else
        return container?.appendingPathComponent("Shelf", isDirectory: true)
        #endif
    }

    static var coversDirectory: URL? { directory?.appendingPathComponent("Covers", isDirectory: true) }

    private static var snapshotURL: URL? { directory?.appendingPathComponent("snapshot.json") }

    /// The latest snapshot, or nil before the app has saved one (or after
    /// the last server was removed).
    static func load() -> ShelfSnapshot? {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ShelfSnapshot.self, from: data)
    }

    /// Saves `snapshot`, replacing the previous one in one step, so an
    /// extension reading at the same moment sees one or the other, whole.
    static func save(_ snapshot: ShelfSnapshot) throws {
        guard let url = snapshotURL else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }

    /// Removes the snapshot and every cover.
    static func clear() {
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    /// The file URL of an album's saved cover.
    static func coverURL(for album: ShelfAlbum) -> URL? {
        guard let file = album.coverFile, let url = coversDirectory?.appendingPathComponent(file),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
}

// MARK: - Links into the app

/// The URLs the Top Shelf and the widgets open the app with:
/// `earsonics://album?id=<id>&server=<uuid>` shows the album,
/// `earsonics://play?album=<id>&server=<uuid>` plays it,
/// `earsonics://nowplaying` opens Now Playing, and
/// `earsonics://addtoplaylist?song=<id>&server=<uuid>` opens Now Playing to
/// add that song to a playlist. Ids go in the query (a server's ids are its
/// own strings, slashes and all), and the server is named so a link for
/// another server (saved before a server switch) isn't taken as one here.
nonisolated enum ShelfLink: Equatable, Sendable {
    case showAlbum(id: String, serverID: UUID)
    case playAlbum(id: String, serverID: UUID)
    case nowPlaying
    case addToPlaylist(songID: String, serverID: UUID)

    static let scheme = "earsonics"

    var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case let .showAlbum(id, server):
            components.host = "album"
            components.queryItems = [URLQueryItem(name: "id", value: id),
                                     URLQueryItem(name: "server", value: server.uuidString)]
        case let .playAlbum(id, server):
            components.host = "play"
            components.queryItems = [URLQueryItem(name: "album", value: id),
                                     URLQueryItem(name: "server", value: server.uuidString)]
        case .nowPlaying:
            components.host = "nowplaying"
        case let .addToPlaylist(id, server):
            components.host = "addtoplaylist"
            components.queryItems = [URLQueryItem(name: "song", value: id),
                                     URLQueryItem(name: "server", value: server.uuidString)]
        }
        // Always succeeds: a scheme, a host and query items.
        return components.url!
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        if components.host == "nowplaying" {
            self = .nowPlaying
            return
        }
        guard let serverValue = value("server"), let server = UUID(uuidString: serverValue) else { return nil }
        switch components.host {
        case "album":
            guard let id = value("id") else { return nil }
            self = .showAlbum(id: id, serverID: server)
        case "play":
            guard let id = value("album") else { return nil }
            self = .playAlbum(id: id, serverID: server)
        case "addtoplaylist":
            guard let id = value("song") else { return nil }
            self = .addToPlaylist(songID: id, serverID: server)
        default:
            return nil
        }
    }
}
