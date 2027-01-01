import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

/// Offline checks of star ratings and of saving a long queue (no server is
/// active in unit tests; see `TestIsolationTests`).
@MainActor
@Suite("Ratings and saving the queue", .serialized)
struct RatingAndSaveQueueTests {
    private func song(_ json: String) throws -> Song {
        try JSONDecoder().decode(Song.self, from: Data(json.utf8))
    }

    @Test func aRatingComesFromTheServer() throws {
        let store = LibraryStore.shared
        store.reset()
        #expect(store.rating(of: try song(#"{"id":"a","title":"A","userRating":4}"#)) == 4)
        #expect(store.rating(of: try song(#"{"id":"b","title":"B"}"#)) == 0)
        #expect(store.rating(of: try song(#"{"id":"c","title":"C","userRating":0}"#)) == 0)
        // Nothing a server sends can draw a sixth star.
        #expect(store.rating(of: try song(#"{"id":"d","title":"D","userRating":9}"#)) == 5)
    }

    @Test func aRefusedRatingGoesBackToWhatItWas() async throws {
        let store = LibraryStore.shared
        store.reset()
        let rated = try song(#"{"id":"a","title":"A","userRating":2}"#)
        await store.setRating(5, for: rated)   // no server to accept it
        #expect(store.rating(of: rated) == 2)
        #expect(Messages.shared.banner?.hasPrefix("Couldn’t rate “A”.") == true)
    }

    @Test func ratingsAreWritten() {
        #expect((0...5).map(Rating.title) == ["No Rating", "1 Star", "2 Stars", "3 Stars", "4 Stars", "5 Stars"])
        #expect(Rating.stars(3) == "★★★☆☆")
    }

    @Test func aLongQueueIsSentInPartsInOrder() {
        let ids = (0..<370).map { "song-\($0)" }
        let batches = PlaylistAdder.batches(ids)
        #expect(batches.map(\.count) == [150, 150, 70])
        #expect(batches.flatMap { $0 } == ids)
        #expect(PlaylistAdder.batches([]).isEmpty)
        #expect(PlaylistAdder.batches(["one"]) == [["one"]])
    }
}
