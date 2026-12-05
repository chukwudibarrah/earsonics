import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

@MainActor
@Suite("Structured lyrics")
struct LyricsTests {
    private func lyrics(_ json: String) throws -> [StructuredLyrics] {
        let reply = """
        {"subsonic-response":{"status":"ok","version":"1.16.1","lyricsList":{"structuredLyrics":[\(json)]}}}
        """
        return try SubsonicClient.shared.decodeResponse(Data(reply.utf8)).lyricsList?.structuredLyrics ?? []
    }

    /// The shape Navidrome sends (lines under "line"). They used to decode
    /// as nothing, so lyrics fell back to plain text and synced ones never showed.
    @Test func navidromesLinesDecode() throws {
        let decoded = try #require(try lyrics("""
        {"displayArtist":"Nine Inch Nails","displayTitle":"Demon Seed","lang":"xxx","synced":false,
         "line":[{"value":"Demon Seed"},{"value":"Nine Inch Nails"}]}
        """).first)
        #expect(decoded.lines?.map(\.value) == ["Demon Seed", "Nine Inch Nails"])
        #expect(decoded.synced == false)
        #expect(decoded.offset == nil)
    }

    @Test func syncedLinesKeepTheirTimesWithoutAnOffset() throws {
        let decoded = try #require(try lyrics("""
        {"lang":"eng","synced":true,"line":[{"start":1000,"value":"one"},{"start":5000,"value":"two"}]}
        """).first)
        #expect(decoded.timedLines.map(\.start) == [1000, 5000])
    }

    /// "Positive means lyrics appear sooner, negative means later."
    @Test func aPositiveOffsetShowsLinesSooner() throws {
        let decoded = try #require(try lyrics("""
        {"synced":true,"offset":250,"line":[{"start":1000,"value":"one"},{"start":5000,"value":"two"}]}
        """).first)
        #expect(decoded.timedLines.map(\.start) == [750, 4750])
        #expect(decoded.lines?.map(\.start) == [1000, 5000], "the lines as sent are unchanged")
    }

    @Test func aNegativeOffsetShowsLinesLater() throws {
        let decoded = try #require(try lyrics("""
        {"synced":true,"offset":-100,"line":[{"start":1000,"value":"one"}]}
        """).first)
        #expect(decoded.timedLines.map(\.start) == [1100])
    }

    @Test func aFractionalOffsetRoundsToTheMillisecond() throws {
        let decoded = try #require(try lyrics("""
        {"synced":true,"offset":99.6,"line":[{"start":1000,"value":"one"}]}
        """).first)
        #expect(decoded.timedLines.map(\.start) == [900])
    }

    @Test func unsyncedLinesHaveNoTimes() throws {
        let decoded = try #require(try lyrics("""
        {"synced":false,"offset":500,"line":[{"value":"one"}]}
        """).first)
        #expect(decoded.timedLines.map(\.start) == [nil])
    }

    /// Not in the spec, but accepted in case a server sends it.
    @Test func linesUnderLinesAlsoDecode() throws {
        let decoded = try #require(try lyrics("""
        {"synced":true,"lines":[{"start":1000,"value":"one"}]}
        """).first)
        #expect(decoded.lines?.count == 1)
    }

    @Test func encodingAndDecodingKeepsEverything() throws {
        let decoded = try #require(try lyrics("""
        {"displayArtist":"A","displayTitle":"T","lang":"eng","synced":true,"offset":-100,
         "line":[{"start":1000,"value":"one"}]}
        """).first)
        let again = try JSONDecoder().decode(StructuredLyrics.self, from: JSONEncoder().encode(decoded))
        #expect(again.displayArtist == "A")
        #expect(again.displayTitle == "T")
        #expect(again.lang == "eng")
        #expect(again.synced == true)
        #expect(again.offset == -100)
        #expect(again.lines?.map(\.value) == ["one"])
        #expect(again.timedLines.map(\.start) == [1100])
    }
}
