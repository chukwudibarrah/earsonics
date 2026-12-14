import CryptoKit
import Foundation

/// Direct calls to the test server (see `TestServer`) from the test runner, to check what the
/// app reported (now playing, scrobbles, saved queue) from the server's side.
enum DemoServerAPI {
    private static var base: String { TestServer.details.url + "/rest/" }

    static func call(_ endpoint: String, _ params: [(String, String)] = []) async throws -> [String: Any] {
        let salt = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        let token = Insecure.MD5.hash(data: Data((TestServer.details.password + salt).utf8)).map { String(format: "%02x", $0) }.joined()
        var comps = URLComponents(string: base + endpoint)!
        comps.queryItems = [("u", TestServer.details.username), ("t", token), ("s", String(salt)), ("v", "1.16.1"),
                            ("c", "earsonicsUITests"), ("f", "json")].map(URLQueryItem.init)
            + params.map(URLQueryItem.init)
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["subsonic-response"] as? [String: Any] ?? [:]
    }

    /// An artist's top songs on the server (as the artist page asks for them).
    static func topSongTitles(artist: String) async throws -> [String] {
        let response = try await call("getTopSongs.view", [("artist", artist), ("count", "5")])
        let songs = (response["topSongs"] as? [String: Any])?["song"] as? [[String: Any]] ?? []
        return songs.compactMap { $0["title"] as? String }
    }

    /// The library's first songs by title, worked out from every page of an
    /// empty search, sorted the way the Songs and Tracks lists sort them.
    static func firstSongTitles(_ count: Int) async throws -> [String] {
        var songs: [(title: String, artist: String, album: String)] = []
        for offset in stride(from: 0, to: 100_000, by: 500) {
            let response = try await call("search3.view", [("query", ""), ("songCount", "500"), ("songOffset", "\(offset)"),
                                                           ("albumCount", "0"), ("artistCount", "0")])
            let page = (response["searchResult3"] as? [String: Any])?["song"] as? [[String: Any]] ?? []
            songs += page.map { ($0["title"] as? String ?? "", $0["artist"] as? String ?? "", $0["album"] as? String ?? "") }
            if page.count < 500 { break }
        }
        return songs.sorted { a, b in
            for (x, y) in [(a.title, b.title), (a.artist, b.artist), (a.album, b.album)] {
                let order = x.localizedStandardCompare(y)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return false
        }.prefix(count).map(\.title)
    }

    /// Entries in the server's "now playing" list reported by earsonics.
    static func earsonicsNowPlaying() async throws -> [[String: Any]] {
        let response = try await call("getNowPlaying.view")
        let entries = (response["nowPlaying"] as? [String: Any])?["entry"] as? [[String: Any]] ?? []
        return entries.filter { ($0["playerName"] as? String) == "earsonics" }
    }

    static func song(id: String) async throws -> [String: Any] {
        try await call("getSong.view", [("id", id)])["song"] as? [String: Any] ?? [:]
    }

    static func playQueue() async throws -> [String: Any]? {
        try await call("getPlayQueueByIndex.view")["playQueueByIndex"] as? [String: Any]
    }

    /// Saves a queue as this test runner (client "earsonicsUITests") — i.e.
    /// as "another app" from earsonics' point of view.
    static func savePlayQueue(ids: [String], currentIndex: Int, positionMs: Int) async throws {
        var params = ids.map { ("id", $0) }
        if !ids.isEmpty {
            params += [("currentIndex", String(currentIndex)), ("position", String(positionMs))]
        }
        _ = try await call("savePlayQueueByIndex.view", params)
    }

    static func randomSongs(_ count: Int) async throws -> [[String: Any]] {
        let response = try await call("getRandomSongs.view", [("size", String(count))])
        return (response["randomSongs"] as? [String: Any])?["song"] as? [[String: Any]] ?? []
    }

    /// The demo account's queue is shared by everyone trying clients against
    /// it; tests that change it put it back afterwards.
    struct SavedQueue {
        let ids: [String]
        let currentIndex: Int
        let positionMs: Int
    }

    static func snapshotQueue() async throws -> SavedQueue {
        let queue = try await playQueue() ?? [:]
        let ids = (queue["entry"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        return SavedQueue(ids: ids, currentIndex: queue["currentIndex"] as? Int ?? 0,
                          positionMs: queue["position"] as? Int ?? 0)
    }

    static func restoreQueue(_ saved: SavedQueue) async throws {
        try await savePlayQueue(ids: saved.ids, currentIndex: saved.currentIndex, positionMs: saved.positionMs)
    }
}

extension URLQueryItem {
    init(_ pair: (String, String)) { self.init(name: pair.0, value: pair.1) }
}
