import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

@Suite("Restarting a stream at a new position")
struct StreamRestartTests {
    // MARK: - Where a new stream starts

    @Test(arguments: [0, 5, StreamRestart.margin, 10.5])
    func nearTheStartStreamsTheWholeSong(_ position: Double) {
        #expect(StreamRestart.offset(forPosition: position, duration: 240) == 0)
    }

    @Test func startsOnTheWholeSecondBefore() {
        #expect(StreamRestart.offset(forPosition: 120, duration: 240) == 120)
        #expect(StreamRestart.offset(forPosition: 120.9, duration: 240) == 120)
    }

    @Test func staysClearOfTheEnd() {
        // Past the end a server sends no audio at all.
        #expect(StreamRestart.offset(forPosition: 239.5, duration: 240) == 238)
        #expect(StreamRestart.offset(forPosition: 400, duration: 226.36) == 224)
    }

    @Test func aShortSongStreamsWhole() {
        // Clear of the end leaves too little to be worth a stream of its own.
        #expect(StreamRestart.offset(forPosition: 11, duration: 12) == 0)
    }

    @Test func unknownLengthIsNotClamped() {
        #expect(StreamRestart.offset(forPosition: 300, duration: 0) == 300)
        #expect(StreamRestart.offset(forPosition: 300, duration: .nan) == 300)
    }

    @Test func nonsensePositionsStreamTheWholeSong() {
        #expect(StreamRestart.offset(forPosition: .nan, duration: 240) == 0)
        #expect(StreamRestart.offset(forPosition: .infinity, duration: 240) == 0)
        #expect(StreamRestart.offset(forPosition: -30, duration: 240) == 0)
    }

    // MARK: - Whether the server converts the song

    @Test func originalsAreNeverConverted() {
        #expect(!StreamRestart.serverConverts(suffix: "flac", bitRate: 900, quality: .original))
    }

    @Test func otherFormatsAreConverted() {
        #expect(StreamRestart.serverConverts(suffix: "flac", bitRate: 900, quality: .mp3_320))
        #expect(StreamRestart.serverConverts(suffix: "m4a", bitRate: 128, quality: .mp3_192))
        #expect(StreamRestart.serverConverts(suffix: nil, bitRate: 128, quality: .mp3_192))
    }

    @Test func anMP3AboveTheBitRateIsConverted() {
        #expect(StreamRestart.serverConverts(suffix: "mp3", bitRate: 320, quality: .mp3_192))
        #expect(StreamRestart.serverConverts(suffix: "MP3", bitRate: 193, quality: .mp3_192))
    }

    @Test func anMP3AtOrBelowTheBitRateIsSentAsItIs() {
        #expect(!StreamRestart.serverConverts(suffix: "mp3", bitRate: 192, quality: .mp3_192))
        #expect(!StreamRestart.serverConverts(suffix: "mp3", bitRate: 128, quality: .mp3_192))
        #expect(!StreamRestart.serverConverts(suffix: "mp3", bitRate: 320, quality: .mp3_320))
    }

    @Test func anMP3OfUnknownBitRateCountsAsConverted() {
        // The loader catches it if the server sends it as it is.
        #expect(StreamRestart.serverConverts(suffix: "mp3", bitRate: nil, quality: .mp3_192))
        #expect(StreamRestart.serverConverts(suffix: "mp3", bitRate: 0, quality: .mp3_192))
    }

    @Test func streamParamsUseTheQualitysBitRate() {
        let params = StreamQuality.mp3_192.streamParams
        #expect(params.contains(URLQueryItem(name: "format", value: "mp3")))
        #expect(params.contains(URLQueryItem(name: "maxBitRate", value: "192")))
        #expect(params.contains(URLQueryItem(name: "estimateContentLength", value: "true")))
        #expect(StreamQuality.mp3_320.streamParams.contains(URLQueryItem(name: "maxBitRate", value: "320")))
        #expect(StreamQuality.original.streamParams == [URLQueryItem(name: "format", value: "raw")])
    }

    // MARK: - When to restart

    @Test func seekWithinWhatsFetchedDoesNotRestart() {
        #expect(!StreamRestart.shouldRestart(seekingTo: 60, streamStart: 0, playable: [0...0, 0...90]))
    }

    @Test func seekJustPastWhatsFetchedDoesNotRestart() {
        #expect(!StreamRestart.shouldRestart(seekingTo: 90 + StreamRestart.margin, streamStart: 0,
                                             playable: [0...0, 0...90]))
    }

    @Test func seekFarPastWhatsFetchedRestarts() {
        #expect(StreamRestart.shouldRestart(seekingTo: 180, streamStart: 0, playable: [0...0, 0...90]))
    }

    @Test func seekBeforeTheStreamsStartRestarts() {
        // Even into audio the stream had fetched: it has nothing before its start.
        #expect(StreamRestart.shouldRestart(seekingTo: 119, streamStart: 120, playable: [120...120, 120...200]))
        #expect(StreamRestart.shouldRestart(seekingTo: 0, streamStart: 120, playable: [120...120]))
    }

    @Test func seekJustAfterANewStreamsStartDoesNotRestart() {
        // Nothing has arrived yet, but the start arrives first.
        #expect(!StreamRestart.shouldRestart(seekingTo: 125, streamStart: 120, playable: [120...120]))
    }

    @Test func seekIntoAnEarlierBufferedRangeDoesNotRestart() {
        #expect(!StreamRestart.shouldRestart(seekingTo: 150, streamStart: 0,
                                             playable: [0...0, 0...40, 140...170]))
    }

    @Test func seekInAGapBetweenBufferedRangesRestarts() {
        #expect(StreamRestart.shouldRestart(seekingTo: 100, streamStart: 0,
                                            playable: [0...0, 0...40, 140...170]))
    }

    // MARK: - Stream URLs

    private let server = Server(name: "Test", url: "https://music.example.com", username: "u", password: "p")

    private func timeOffset(in url: URL?) -> String? {
        url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
            .queryItems?.first { $0.name == "timeOffset" }?.value
    }

    @MainActor @Test func streamURLCarriesTheOffset() {
        let url = SubsonicClient.shared.streamURL(songId: "1", quality: .mp3_320, timeOffset: 120, server: server)
        #expect(timeOffset(in: url) == "120")
    }

    @MainActor @Test func streamURLWithoutAnOffsetHasNone() {
        #expect(timeOffset(in: SubsonicClient.shared.streamURL(songId: "1", quality: .mp3_320, server: server)) == nil)
        #expect(timeOffset(in: SubsonicClient.shared.streamURL(songId: "1", quality: .mp3_320, timeOffset: 0,
                                                              server: server)) == nil)
    }
}
