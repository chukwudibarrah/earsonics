import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

@MainActor
@Suite("Song radio", .serialized)
struct RadioTests {
    private let seed = makeSong("seed", artistId: "ar1", genre: "Jazz")
    private func songs(_ prefix: String, _ n: Int) -> [Song] { (0..<n).map { makeSong("\(prefix)\($0)") } }

    @Test func startsWithTheSongThenSimilarOnes() async {
        let server = AutoplayTests.FakeServer()
        server.similar = songs("similar", 5)
        let radio = await Radio.songs(startingWith: seed, using: Autoplay(source: server.source))
        #expect(radio.first?.id == "seed")
        // In any order: autoplay mixes the songs it picks.
        #expect(Set(radio.dropFirst().map(\.id)) == Set(server.similar.map(\.id)))
        #expect(server.calls.first == "similar:seed")
    }

    @Test func fallsBackWhenTheServerHasNoSimilarSongs() async {
        let server = AutoplayTests.FakeServer()
        server.artistSongs["ar1"] = songs("artist", 3)
        let radio = await Radio.songs(startingWith: seed, using: Autoplay(source: server.source))
        #expect(radio.first?.id == "seed")
        #expect(Set(radio.dropFirst().map(\.id)) == Set(["artist0", "artist1", "artist2"]))
    }

    @Test func neverRepeatsTheSong() async {
        let server = AutoplayTests.FakeServer()
        server.similar = [seed] + songs("similar", 2)
        let radio = await Radio.songs(startingWith: seed, using: Autoplay(source: server.source))
        #expect(radio.filter { $0.id == "seed" }.count == 1)
    }

    @Test func withNothingLikeItItIsJustTheSong() async {
        let radio = await Radio.songs(startingWith: seed, using: Autoplay(source: AutoplayTests.FakeServer().source))
        #expect(radio.map(\.id) == ["seed"])
    }

    /// A radio carries on even when playlists and mixes are set to stop.
    @Test func carriesOnWhateverThePlaylistSettingSays() {
        let key = PlaybackPreferences.afterPlaylistKey
        let previous = UserDefaults.standard.string(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.set(QueueContinuation.stop.rawValue, forKey: key)
        #expect(PlaybackPreferences.continuation(for: .mix) == .stop)
        #expect(PlaybackPreferences.continuation(for: .radio(songID: "seed")) == .similarSongs)
    }

    /// Saved with the queue, and back as a radio.
    @Test func survivesSavingTheQueue() throws {
        let context = PlayContext.radio(songID: "seed")
        let decoded = try JSONDecoder().decode(PlayContext.self, from: JSONEncoder().encode(context))
        #expect(decoded == context)
        #expect(decoded.group == .playlistsAndMixes)
    }
}
