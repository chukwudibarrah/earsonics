// SharedApp/ShelfPublisher.swift
import UIKit
import CryptoKit
import os
import EarsonicsCore
#if os(tvOS)
import TVServices
#else
import WidgetKit
#endif

/// Keeps the Top Shelf (Apple TV) and the Home Screen widgets (iPhone, iPad)
/// up to date: saves the active server's recently played, newly added and
/// favourite albums, with their covers, where those extensions read them
/// (see `ShelfStorage`), then tells the system to show the new ones.
///
/// Updated when a server becomes active and when the app goes to the
/// background: that's when the Home Screen is about to show, and what the
/// app played since the last update is now "recently played".
@MainActor
final class ShelfPublisher {
    static let shared = ShelfPublisher()

    /// The cover's size in pixels: a Top Shelf item is shown large on a TV;
    /// a widget's covers are small.
    #if os(tvOS)
    private static let coverPixels = 600
    #else
    private static let coverPixels = 300
    #endif

    private var task: Task<Void, Never>?

    /// Saves the active server's albums, replacing any update in progress
    /// (it was for an older moment, or another server).
    func refresh() {
        task?.cancel()
        task = Task { await publish() }
    }

    /// Clears what the extensions show (the last server was removed).
    func clear() {
        task?.cancel()
        task = nil
        ShelfStorage.clear()
        notifySystem()
    }

    private func publish() async {
        guard let server = AppState.shared.serverStore.activeServer else { return clear() }
        // Keep running for a moment in the background, where this usually starts.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Update Top Shelf and widgets")
        defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }

        let client = SubsonicClient.shared
        let count = ShelfStorage.albumsPerList
        async let recent = client.getAlbumList(type: "recent", size: count, server: server)
        async let newest = client.getAlbumList(type: "newest", size: count, server: server)
        async let starred = client.getStarred(server: server)
        // A list that fails keeps what was saved for it before, if that was
        // this server's; so does the whole snapshot if all three fail
        // (offline: what was there stays).
        let previous = ShelfStorage.load().flatMap { $0.serverID == server.id ? $0 : nil }
        let recentAlbums = try? await recent
        let newestAlbums = try? await newest
        let starredAlbums = (try? await starred)?.albums
        guard !Task.isCancelled else { return }
        if recentAlbums == nil, newestAlbums == nil, starredAlbums == nil, previous != nil { return }

        var covers: [String: String] = [:] // cover art id → file name
        let snapshot = ShelfSnapshot(
            serverID: server.id, updated: .now,
            recent: await shelfAlbums(recentAlbums, else: previous?.recent, server: server, covers: &covers),
            newest: await shelfAlbums(newestAlbums, else: previous?.newest, server: server, covers: &covers),
            favourites: await shelfAlbums(starredAlbums.map { Array($0.prefix(count)) }, else: previous?.favourites,
                                          server: server, covers: &covers))
        guard !Task.isCancelled else { return }
        if snapshot.recent == previous?.recent, snapshot.newest == previous?.newest,
           snapshot.favourites == previous?.favourites {
            return // Nothing new to show.
        }
        do {
            try ShelfStorage.save(snapshot)
        } catch {
            Logger(subsystem: "com.wonderworks.earsonics", category: "Shelf")
                .error("Couldn't save the Top Shelf and widget albums: \(error)")
            return
        }
        // Keeping the Now Playing widget's too.
        removeUnusedCovers(keeping: Set(covers.values)
            .union([snapshot.recent, snapshot.newest, snapshot.favourites].joined().compactMap(\.coverFile))
            .union([ShelfStorage.loadNowPlaying()?.coverFile].compactMap(\.self)))
        notifySystem()
    }

    /// The albums as the extensions show them, with their covers saved; or
    /// `previous` if the list couldn't be loaded.
    private func shelfAlbums(_ albums: [Album]?, else previous: [ShelfAlbum]?, server: Server,
                             covers: inout [String: String]) async -> [ShelfAlbum] {
        guard let albums else { return previous ?? [] }
        var result: [ShelfAlbum] = []
        for album in albums {
            var file: String?
            if let coverArt = album.coverArt {
                if let saved = covers[coverArt] {
                    file = saved
                } else if let saved = await saveCover(coverArt, server: server) {
                    covers[coverArt] = saved
                    file = saved
                }
            }
            result.append(ShelfAlbum(id: album.id, name: album.name, artist: album.artist, coverFile: file))
        }
        return result
    }

    /// Saves a cover into the shared container (from the app's own cache
    /// when it's there), returning its file name. Also used for the Now
    /// Playing widget's cover.
    func saveCover(_ coverArt: String, server: Server) async -> String? {
        guard let directory = ShelfStorage.coversDirectory else { return nil }
        let name = Self.fileName(server: server.id, coverArt: coverArt, pixels: Self.coverPixels)
        let url = directory.appendingPathComponent(name)
        // Already saved: a cover doesn't change under the same id.
        if FileManager.default.fileExists(atPath: url.path) { return name }
        guard let source = SubsonicClient.shared.coverArtURL(id: coverArt, size: Self.coverPixels, server: server),
              let image = await ImageCache.shared.image(for: coverArt, size: Self.coverPixels,
                                                        serverID: server.id, url: source),
              let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    /// A file name for any cover art id (they're the server's own strings).
    private static func fileName(server: UUID, coverArt: String, pixels: Int) -> String {
        let digest = SHA256.hash(data: Data("\(server.uuidString)-\(coverArt)-\(pixels)".utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    private func removeUnusedCovers(keeping used: Set<String>) {
        guard let directory = ShelfStorage.coversDirectory,
              let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for file in files where !used.contains(file) {
            let url = directory.appendingPathComponent(file)
            // Just written: the Now Playing widget's cover may not be in its
            // snapshot yet.
            if let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               Date.now.timeIntervalSince(modified) < 120 { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func notifySystem() {
        #if os(tvOS)
        TVTopShelfContentProvider.topShelfContentDidChange()
        #else
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
