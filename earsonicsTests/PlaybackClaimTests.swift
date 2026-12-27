import Foundation
import Testing
@testable import EarsonicsCore

/// Carrying on from another device: where its song has got to, and that
/// device noticing (see `QueueSaveNote`).
@MainActor
@Suite("Taking over from another device")
struct PlaybackClaimTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Playing "s2" (200 seconds long), saved at 30.
    private func remote(_ note: QueueSaveNote?, by client: String = "earsonics-iOS",
                        position: Double = 30) -> SubsonicClient.RemotePlayQueue {
        .init(songs: ["s1", "s2", "s3"].map { makeSong($0, duration: 200) }, currentIndex: 1, position: position,
              changed: t0, changedBy: client, note: note)
    }

    @Test func theNoteSurvivesTheServer() {
        for note in [QueueSaveNote.playing, .claimed] {
            let saved = QueueSaveNote.milliseconds(for: 83.412, note: note)
            #expect(QueueSaveNote(milliseconds: saved, savedBy: "earsonics-Mac") == note)
            #expect(saved / 1000 == 83)
        }
    }

    @Test func aPausedPositionNeverReadsAsANote() {
        for milliseconds in 0..<2000 {
            let saved = QueueSaveNote.milliseconds(for: Double(milliseconds) / 1000, note: nil)
            #expect(QueueSaveNote(milliseconds: saved, savedBy: "earsonics") == nil)
        }
    }

    @Test func otherAppsPositionsArentNotes() {
        #expect(QueueSaveNote(milliseconds: 5777, savedBy: "Feishin") == nil)
        #expect(QueueSaveNote(milliseconds: 5777, savedBy: nil) == nil)
        #expect(QueueSaveNote(milliseconds: 5777, savedBy: "earsonics") == .playing)
    }

    @Test func aPlayingSongHasMovedOn() {
        #expect(remote(.playing).position(at: t0 + 40) == 70)
        #expect(remote(nil).position(at: t0 + 40) == 30)
        // A clock behind the server's doesn't go backwards.
        #expect(remote(.playing).position(at: t0 - 5) == 30)
        // It would have saved again by now, so it has stopped.
        #expect(remote(.playing).position(at: t0 + 600) == 30)
        // Not past the end.
        #expect(remote(.playing, position: 180).position(at: t0 + 60) == 195)
        #expect(remote(.playing, position: 198).position(at: t0 + 60) == 198)
    }

    @Test func theFirstDeviceStopsWhenAnotherClaimsItsQueue() {
        func stops(_ remote: SubsonicClient.RemotePlayQueue, song: String = "s2", since: Date) -> Bool {
            remote.takesOver(songID: song, playingSince: since, clientName: "earsonics-iOS")
        }
        #expect(stops(remote(.claimed, by: "earsonics-Mac"), since: t0 - 60))
        // Merely playing on another device.
        #expect(!stops(remote(.playing, by: "earsonics-Mac"), since: t0 - 60))
        // Its own claim, or one from before it was started again here.
        #expect(!stops(remote(.claimed), since: t0 - 60))
        #expect(!stops(remote(.claimed, by: "earsonics-Mac"), since: t0 + 5))
        // A claim on some other music.
        #expect(!stops(remote(.claimed, by: "earsonics-Mac"), song: "x", since: t0 - 60))
    }

    @Test func theQueueIsOnlyFetchedWhenAnotherDeviceStartsASong() {
        var watch = TakeoverWatch()
        func fetches(_ songs: String..., at seconds: Double) -> Bool {
            watch.shouldFetchQueue(others: Set(songs.map { OtherPlayer(client: "earsonics-Mac", songID: $0) }),
                                   songID: "mine", queueLength: 10, isCostly: false, now: t0 + seconds)
        }
        #expect(!fetches(at: 0))
        #expect(fetches("s2", at: 10))
        // Its queue may not have been saved yet: once more, then no longer.
        #expect(fetches("s2", at: 20))
        #expect(!fetches("s2", at: 30))
        #expect(fetches("s3", at: 40))
    }

    /// iPhone to Mac and back to the iPhone, all in one song: the iPhone was
    /// on the list with that song all along.
    @Test func aSongTakenBackIsNoticed() {
        var watch = TakeoverWatch()
        func fetches(at seconds: Double, length: Int = 10) -> Bool {
            watch.shouldFetchQueue(others: [OtherPlayer(client: "earsonics-iOS", songID: "mine")], songID: "mine",
                                   queueLength: length, isCostly: false, now: t0 + seconds)
        }
        #expect(fetches(at: 0))
        #expect(fetches(at: 30))
        #expect(fetches(at: 40))
        // A long queue isn't fetched every few seconds.
        #expect(!fetches(at: 50, length: 5000))
        #expect(fetches(at: 100, length: 5000))
    }

    @Test func aServerThatCantSayIsAskedOnceAMinute() {
        var watch = TakeoverWatch()
        func fetches(at seconds: Double, length: Int = 10, costly: Bool = false) -> Bool {
            watch.shouldFetchQueue(others: nil, songID: "mine", queueLength: length, isCostly: costly,
                                   now: t0 + seconds)
        }
        #expect(!fetches(at: 0, costly: true))
        #expect(!fetches(at: 0, length: 5000))
        #expect(fetches(at: 0))
        #expect(!fetches(at: 10))
        #expect(fetches(at: 60))
    }
}
