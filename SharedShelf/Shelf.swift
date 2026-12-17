// SharedShelf/Shelf.swift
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
    /// The cover's file name in `Shelf.coversDirectory`, if it was saved.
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

nonisolated enum Shelf {
    static let appGroup = "group.com.wonderworks.earsonics"

    /// Albums kept per list: the most a large widget or a Top Shelf row shows.
    static let albumsPerList = 10

    /// The shared container's folder for the snapshot and covers; nil if the
    /// App Group isn't available (a build without the entitlement).
    static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("Shelf", isDirectory: true)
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

/// The URLs the Top Shelf opens the app with: `earsonics://album/<id>` shows
/// the album, `earsonics://play/album/<id>` plays it. Both carry the server,
/// so a link made for another server (the snapshot is older than a server
/// switch) isn't taken as an album here.
nonisolated enum ShelfLink: Equatable, Sendable {
    case showAlbum(id: String, serverID: UUID)
    case playAlbum(id: String, serverID: UUID)

    static let scheme = "earsonics"

    var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case let .showAlbum(id, server):
            components.host = "album"
            components.path = "/" + id
            components.queryItems = [URLQueryItem(name: "server", value: server.uuidString)]
        case let .playAlbum(id, server):
            components.host = "play"
            components.path = "/album/" + id
            components.queryItems = [URLQueryItem(name: "server", value: server.uuidString)]
        }
        // An id is the server's own string; percent-encode anything a path can't hold.
        return components.url ?? URL(string: "\(Self.scheme)://")!
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let serverValue = components.queryItems?.first(where: { $0.name == "server" })?.value,
              let server = UUID(uuidString: serverValue) else { return nil }
        let parts = components.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        switch (components.host, parts.count) {
        case ("album", 1):
            self = .showAlbum(id: parts[0], serverID: server)
        case ("play", 2) where parts[0] == "album":
            self = .playAlbum(id: parts[1], serverID: server)
        default:
            return nil
        }
    }
}
