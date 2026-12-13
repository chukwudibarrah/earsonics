import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

@MainActor
@Suite("The library's songs (Songs and Tracks)")
struct LibrarySongsTests {
    private func song(_ id: String, _ title: String, artist: String? = nil, album: String? = nil) throws -> Song {
        var fields: [String: Any] = ["id": id, "title": title, "isDir": false]
        if let artist { fields["artist"] = artist }
        if let album { fields["album"] = album }
        return try JSONDecoder().decode(Song.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    // MARK: - Order

    @Test func sortsByTitleNotArtist() throws {
        let songs = [try song("1", "Zebra", artist: "Abba"), try song("2", "Apple", artist: "Zappa"),
                     try song("3", "Mango", artist: "Muse")]
        #expect(LibrarySongs.sortedByTitle(songs).map(\.title) == ["Apple", "Mango", "Zebra"])
    }

    @Test func numbersInTitlesSortAsPeopleReadThem() throws {
        let songs = [try song("1", "Track 10"), try song("2", "Track 2"), try song("3", "Track 1")]
        #expect(LibrarySongs.sortedByTitle(songs).map(\.title) == ["Track 1", "Track 2", "Track 10"])
    }

    @Test func caseDoesNotMatter() throws {
        let songs = [try song("1", "banana"), try song("2", "Apple"), try song("3", "cherry")]
        #expect(LibrarySongs.sortedByTitle(songs).map(\.title) == ["Apple", "banana", "cherry"])
    }

    @Test func sameTitlesGoByArtistThenAlbum() throws {
        let songs = [try song("1", "Intro", artist: "Moby", album: "B"), try song("2", "Intro", artist: "Air"),
                     try song("3", "Intro", artist: "Moby", album: "A")]
        #expect(LibrarySongs.sortedByTitle(songs).map(\.id) == ["2", "3", "1"])
    }

    // MARK: - Queue

    @Test func theQueueStartsAtTheTappedSong() throws {
        let songs = try (0..<10).map { try song("\($0)", "Song \($0)") }
        #expect(LibrarySongs.queue(songs, from: 3, limit: 4).map(\.id) == ["3", "4", "5", "6"])
    }

    @Test func theQueueStopsAtTheEndOfTheList() throws {
        let songs = try (0..<10).map { try song("\($0)", "Song \($0)") }
        #expect(LibrarySongs.queue(songs, from: 8, limit: 4).map(\.id) == ["8", "9"])
    }

    @Test func aQueueFromNowhereIsEmpty() throws {
        let songs = try (0..<3).map { try song("\($0)", "Song \($0)") }
        #expect(LibrarySongs.queue(songs, from: 3).isEmpty)
        #expect(LibrarySongs.queue(songs, from: -1).isEmpty)
        #expect(LibrarySongs.queue([], from: 0).isEmpty)
    }

    @Test func theDefaultQueueHoldsAtMostTheLimit() throws {
        let songs = try (0..<(LibrarySongs.queueLimit + 50)).map { try song("\($0)", "Song \($0)") }
        #expect(LibrarySongs.queue(songs, from: 0).count == LibrarySongs.queueLimit)
    }

    // MARK: - Against the test server

    private let demo = Server(name: "Test server", url: TestServer.details.url,
                              username: TestServer.details.username, password: TestServer.details.password)

    /// Every song, each once, by title: across pages, not just the first.
    @Test func loadsTheWholeLibraryByTitle() async throws {
        var reported: [Int] = []
        let songs = try await LibrarySongs.loadAll(server: demo) { reported.append($0) }
        #expect(!songs.isEmpty)
        #expect(Set(songs.map(\.id)).count == songs.count, "a song appears twice")
        #expect(songs == LibrarySongs.sortedByTitle(songs), "not in title order")
        #expect(reported.last == songs.count)
        if songs.count > LibrarySongs.pageSize {
            #expect(reported.count > 1, "only one page was loaded")
        }
    }

    /// The shuffle picks from the whole library, not one corner of it.
    @Test func shufflingDrawsFromManyArtists() async throws {
        let picks = try await LibrarySongs.shuffled(server: demo)
        #expect(!picks.isEmpty)
        let artists = Set(picks.compactMap(\.artist))
        #expect(artists.count >= min(20, picks.count / 10), "only \(artists.count) artists in \(picks.count) songs")
    }
}
