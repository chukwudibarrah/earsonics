import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

@MainActor
@Suite("Handoff")
struct HandoffTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(playing: Bool = true, url: String = "https://music.example.com",
                       user: String = "me") -> HandoffState {
        HandoffState(serverURL: url, username: user, songID: "s2", position: 30, isPlaying: playing, savedAt: t0)
    }

    private func remote(_ ids: [String], current: Int) -> SubsonicClient.RemotePlayQueue {
        .init(songs: ids.map { makeSong($0) }, currentIndex: current, position: 5, changed: t0, changedBy: "x")
    }

    @Test func survivesTheActivitysUserInfo() {
        let original = state()
        #expect(HandoffState(userInfo: original.userInfo) == original)
        #expect(HandoffState(userInfo: ["server": "https://music.example.com"]) == nil)
        #expect(HandoffState(userInfo: nil) == nil)
    }

    @Test func aPlayingSongCarriesOnAPausedOneDoesnt() {
        #expect(state(playing: true).position(at: t0.addingTimeInterval(4)) == 34)
        #expect(state(playing: false).position(at: t0.addingTimeInterval(4)) == 30)
        // A clock a little behind doesn't go backwards.
        #expect(state(playing: true).position(at: t0.addingTimeInterval(-2)) == 30)
    }

    @Test func findsTheSameServerByAddressAndUser() {
        let mine = Server(name: "Home", url: "https://Music.Example.com/", username: "me", password: "p")
        let theirs = Server(name: "Home", url: "https://music.example.com", username: "someone", password: "p")
        let other = Server(name: "Other", url: "https://other.example.com", username: "me", password: "p")
        #expect(state().server(in: [other, theirs, mine])?.id == mine.id)
        #expect(state().server(in: [other, theirs]) == nil)
    }

    @Test func usesTheServersQueueAtTheSong() throws {
        // Saved while playing it.
        let atIt = try #require(HandoffPlayback.queue(from: remote(["s1", "s2", "s3"], current: 1), songID: "s2",
                                                      repeatMode: .off))
        #expect(atIt.songs.map(\.id) == ["s1", "s2", "s3"])
        #expect(atIt.currentIndex == 1)
        // Saved before it moved on to the song.
        let earlier = try #require(HandoffPlayback.queue(from: remote(["s1", "s2", "s3"], current: 0), songID: "s2",
                                                         repeatMode: .off))
        #expect(earlier.currentIndex == 1)
    }

    @Test func anotherQueueIsntUsed() {
        #expect(HandoffPlayback.queue(from: remote(["a", "b"], current: 0), songID: "s2", repeatMode: .off) == nil)
        #expect(HandoffPlayback.queue(from: remote([], current: 0), songID: "s2", repeatMode: .off) == nil)
        #expect(HandoffPlayback.queue(from: nil, songID: "s2", repeatMode: .off) == nil)
    }
}
