import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

/// Editing Up Next (the songs after the current one) by Up Next's own
/// positions, as the iPhone queue screen does.
@MainActor
@Suite("Up Next editing")
struct UpNextEditingTests {
    /// a b [c] d e f, playing c.
    private func queue() -> PlayQueue {
        var q = PlayQueue()
        q.load(makeSongs("a", "b", "c", "d", "e", "f"), startIndex: 2)
        return q
    }

    private func ids(_ q: PlayQueue) -> [String] { q.songs.map(\.id) }

    @Test func upNextPositionsMapPastTheCurrentSong() {
        let q = queue()
        #expect(q.entryOffsets(fromUpNext: [0, 2]) == [3, 5])
        #expect(q.entryOffsets(fromUpNext: [9]) == [], "out of range positions are dropped")
        #expect(q.upNextOffsets == IndexSet(3..<6))
    }

    @Test func removingFromUpNextKeepsTheCurrentSong() {
        var q = queue()
        _ = q.remove(at: q.entryOffsets(fromUpNext: [1]))   // e
        #expect(ids(q) == ["a", "b", "c", "d", "f"])
        #expect(q.currentSong?.id == "c")
    }

    @Test func movingWithinUpNext() {
        var q = queue()
        q.moveUpNext(fromOffsets: [2], toOffset: 0)          // f to the front of Up Next
        #expect(ids(q) == ["a", "b", "c", "f", "d", "e"])
        #expect(q.currentSong?.id == "c")
        q.moveUpNext(fromOffsets: [0], toOffset: 3)          // f to the end
        #expect(ids(q) == ["a", "b", "c", "d", "e", "f"])
        #expect(q.currentSong?.id == "c")
    }

    @Test func playNextMovesASongUpBehindTheCurrentOne() {
        var q = queue()
        q.moveToPlayNext(entryAt: 5)                         // f
        #expect(ids(q) == ["a", "b", "c", "f", "d", "e"])
        #expect(q.next?.song.id == "f")
        // Already next, or not in Up Next: nothing changes.
        q.moveToPlayNext(entryAt: 3)
        q.moveToPlayNext(entryAt: 1)
        #expect(ids(q) == ["a", "b", "c", "f", "d", "e"])
    }

    @Test func clearingUpNextLeavesHistoryAndTheCurrentSong() {
        var q = queue()
        _ = q.remove(at: q.upNextOffsets)
        #expect(ids(q) == ["a", "b", "c"])
        #expect(q.currentSong?.id == "c")
        #expect(q.upNextOffsets.isEmpty)
    }

    /// Moving one song a step at a time, as Move does on Apple TV.
    @Test func steppingASongThroughUpNext() throws {
        var q = queue()
        let e = q.entries[4].id
        #expect(q.moveUpNext(entryID: e, by: -1) == -1)
        #expect(ids(q) == ["a", "b", "c", "e", "d", "f"])
        #expect(q.moveUpNext(entryID: e, by: -1) == 0, "it can't go above the song that's playing")
        #expect(q.moveUpNext(entryID: e, by: 9) == 2, "it stops at the end")
        #expect(ids(q) == ["a", "b", "c", "d", "f", "e"])
        #expect(q.moveUpNext(entryID: e, by: 1) == 0)
        #expect(q.moveUpNext(entryID: e, by: -1) == -1, "putting it back")
        #expect(ids(q) == ["a", "b", "c", "d", "e", "f"])
        #expect(q.currentSong?.id == "c")
    }

    @Test func onlyUpNextCanBeStepped() {
        var q = queue()
        #expect(q.moveUpNext(entryID: q.entries[0].id, by: 1) == 0, "already played")
        #expect(q.moveUpNext(entryID: q.entries[2].id, by: 1) == 0, "playing")
        #expect(q.moveUpNext(entryID: UUID(), by: 1) == 0, "gone from the queue")
        // The queue moved on while the song was being moved.
        let d = q.entries[3].id
        _ = q.moveToNext()
        #expect(q.moveUpNext(entryID: d, by: 1) == 0)
        #expect(ids(q) == ["a", "b", "c", "d", "e", "f"])
    }

    @Test func lastSongPlayingHasAnEmptyUpNext() {
        var q = PlayQueue()
        q.load(makeSongs("a", "b"), startIndex: 1)
        #expect(q.upNextOffsets.isEmpty)
        #expect(q.entryOffsets(fromUpNext: [0]).isEmpty)
    }
}
