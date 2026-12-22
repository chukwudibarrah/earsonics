import Foundation
import Testing
@testable import earsonics

/// The Top Shelf's and widgets' links and snapshot (see `ShelfStorage`).
@Suite("Top Shelf and widgets")
struct ShelfTests {
    private let server = UUID()

    @Test(arguments: ["al-123", "a/b c?d&e=f#g", "ünïcødé"])
    func linksSurviveTheTrip(_ id: String) throws {
        for link in [ShelfLink.showAlbum(id: id, serverID: server), .playAlbum(id: id, serverID: server),
                     .addToPlaylist(songID: id, serverID: server), .nowPlaying] {
            #expect(link.url.scheme == "earsonics")
            #expect(ShelfLink(url: link.url) == link)
        }
    }

    @Test func ignoresOtherURLs() throws {
        let urls = [
            "earsonics://album?server=\(server.uuidString)",            // no id
            "earsonics://album?id=1",                                   // no server
            "earsonics://album?id=1&server=nonsense",
            "earsonics://artist?id=1&server=\(server.uuidString)",
            "https://album?id=1&server=\(server.uuidString)",
        ]
        for url in urls {
            #expect(ShelfLink(url: try #require(URL(string: url))) == nil, "\(url)")
        }
    }

    @Test func savesAndLoadsTheSnapshot() throws {
        // The test host has the App Group; without it there's nothing to save to.
        guard let directory = ShelfStorage.directory else { return }
        // The only part of the container a real Apple TV lets apps write to.
        #expect(directory.path.hasSuffix("/Library/Caches/Shelf"))
        let previous = ShelfStorage.load()
        defer { if let previous { try? ShelfStorage.save(previous) } else { ShelfStorage.clear() } }

        let album = ShelfAlbum(id: "1", name: "Fairytale", artist: "Natasha Beller", coverFile: nil)
        let snapshot = ShelfSnapshot(serverID: server, updated: Date(timeIntervalSince1970: 1_800_000_000),
                                     recent: [album], newest: [], favourites: [album])
        try ShelfStorage.save(snapshot)
        #expect(ShelfStorage.load() == snapshot)
        ShelfStorage.clear()
        #expect(ShelfStorage.load() == nil)
    }
}
