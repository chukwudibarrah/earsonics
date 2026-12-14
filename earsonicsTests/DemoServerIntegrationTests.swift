import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

/// Requests against the test server (`TestServer`; no playback). Needs network.
@MainActor
@Suite("Demo server integration")
struct DemoServerIntegrationTests {
    let demo = Server(name: "Test server", url: TestServer.details.url,
                      username: TestServer.details.username, password: TestServer.details.password)

    @Test(arguments: [QueueContinuation.similarSongs, .sameArtist, .similarArtists, .sameGenre, .random])
    func everyAutoplayChoiceFindsSongs(_ choice: QueueContinuation) async throws {
        let seedSong = try #require(try await SubsonicClient.shared.getRandomSongs(size: 10, server: demo)
            .first { $0.genre?.isEmpty == false && $0.artistId != nil })
        let batch = await Autoplay(source: .server(demo))
            .nextBatch(for: choice, seed: Autoplay.Seed(seedSong), excluding: [seedSong.id])
        #expect(!batch.isEmpty, "no songs for \(choice) (with fallbacks)")
        #expect(batch.count <= Autoplay.batchSize)
        #expect(!batch.contains { $0.id == seedSong.id })
    }

    @Test func detectsTheDemosExtensions() async {
        let extensions = await SubsonicClient.shared.openSubsonicExtensions(server: demo)
        #expect(extensions.contains("formPost"))
        #expect(extensions.contains("indexBasedQueue"))
    }

    /// A transcode with `timeOffset` starts partway, so it's shorter: its
    /// estimated length is about the rest of the song's share of the whole.
    /// Only the headers are read.
    @Test func transcodeOffsetStartsTheStreamPartway() async throws {
        let extensions = await SubsonicClient.shared.openSubsonicExtensions(server: demo)
        // Only servers with the extension get offset streams; nothing to check otherwise.
        guard extensions.contains(StreamRestart.extensionName) else { return }
        let song = try #require(try await SubsonicClient.shared.getRandomSongs(size: 50, server: demo).first {
            ($0.duration ?? 0) >= 120
                && StreamRestart.serverConverts(suffix: $0.suffix, bitRate: $0.bitRate, quality: .mp3_192)
        })
        let duration = Double(try #require(song.duration))
        let offset = StreamRestart.offset(forPosition: duration / 2, duration: duration)

        let whole = try await streamHeaders(song, quality: .mp3_192, timeOffset: 0)
        let rest = try await streamHeaders(song, quality: .mp3_192, timeOffset: offset)
        for response in [whole, rest] {
            #expect(response.statusCode == 200)
            #expect(response.mimeType == "audio/mpeg")
            // What the loader takes as the server ignoring the offset.
            #expect(response.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased().contains("bytes") != true)
        }
        try #require(whole.expectedContentLength > 0 && rest.expectedContentLength > 0,
                     "the server didn't estimate the lengths")
        let expectedShare = (duration - Double(offset)) / duration
        #expect(abs(Double(rest.expectedContentLength) / Double(whole.expectedContentLength) - expectedShare) < 0.05)
    }

    /// An MP3 already at or below the quality's bit rate is sent as it is,
    /// from the top, whatever `timeOffset` says, so the player doesn't ask
    /// (`StreamRestart.serverConverts`). If it did, the reply shows it: byte
    /// ranges and the file's own size (see `CachingResourceLoaderDelegate`).
    @Test func anUnconvertedFileIgnoresTheOffset() async throws {
        // A library without such files (your own test server) has nothing to check.
        guard let song = try await SubsonicClient.shared.getRandomSongs(size: 200, server: demo).first(where: {
            ($0.duration ?? 0) >= 120 && $0.bitRate != nil
                && !StreamRestart.serverConverts(suffix: $0.suffix, bitRate: $0.bitRate, quality: .mp3_192)
        }), let size = song.size else { return }
        let response = try await streamHeaders(song, quality: .mp3_192, timeOffset: 60)
        #expect(response.statusCode == 200)
        #expect(response.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased().contains("bytes") == true
                || response.expectedContentLength == Int64(size))
    }

    /// Lyrics from the server decode into lines (they used to decode as none:
    /// the lines arrive under "line"). Uses a demo song with lyrics.
    @Test func structuredLyricsHaveLines() async throws {
        // A library without this song (your own test server) has nothing to check.
        guard let song = try await SubsonicClient.shared.search(query: "Demon Seed", server: demo).songs
            .first(where: { $0.title == "Demon Seed" }) else { return }
        let lyrics = try await SubsonicClient.shared.getLyricsBySongId(id: song.id, server: demo)
        let first = try #require(lyrics.first, "no lyrics for “Demon Seed”")
        #expect((first.lines?.count ?? 0) > 10)
        #expect(first.lines?.contains { $0.value == "Nine Inch Nails" } == true)
    }

    /// A song's radio from the server: the song, then others.
    @Test func aSongsRadioHasMoreThanTheSong() async throws {
        let song = try #require(try await SubsonicClient.shared.getRandomSongs(size: 5, server: demo).first)
        let radio = await Radio.songs(startingWith: song, server: demo)
        #expect(radio.first?.id == song.id)
        #expect(radio.count > 1, "nothing followed “\(song.title)”")
        #expect(Set(radio.map(\.id)).count == radio.count, "a song appears twice")
    }

    /// The reply to a stream request, without its body.
    private func streamHeaders(_ song: Song, quality: StreamQuality, timeOffset: Int) async throws -> HTTPURLResponse {
        let url = try #require(SubsonicClient.shared.streamURL(songId: song.id, quality: quality,
                                                               timeOffset: timeOffset, server: demo))
        let (bytes, response) = try await URLSession.shared.bytes(from: url)
        bytes.task.cancel()
        return try #require(response as? HTTPURLResponse)
    }
}
