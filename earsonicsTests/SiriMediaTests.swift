import Foundation
import Intents
import Testing
import UIKit
@testable import earsonics
@testable import EarsonicsCore

/// What Siri's music requests find on the test server, given the fields of
/// the search Siri sends. (Speaking to Siri needs a real device.)
@MainActor
@Suite("Siri media requests")
struct SiriMediaTests {
    let demo = Server(name: "Test server", url: TestServer.details.url,
                      username: TestServer.details.username, password: TestServer.details.password)

    private func find(_ name: String?, _ type: INMediaItemType = .unknown, artist: String? = nil,
                      genres: [String] = []) async -> SiriMedia.Match? {
        await SiriMedia.find(name: name, type: type, artist: artist, genres: genres, reference: .unknown, server: demo)
    }

    @Test(arguments: ["my favourites", "Favorites", "liked songs"])
    func favourites(_ name: String) async {
        #expect(await find(name)?.id == "favourites")
        #expect(await find(name, .playlist)?.id == "favourites")
    }

    @Test func playMusicCarriesOnWithTheQueue() async {
        #expect(await find("  ", .music)?.id == "resume")
        for (resume, shuffled) in [(true, false), (false, true)] {
            let match = await SiriMedia.find(name: nil, type: .unknown, artist: nil, genres: [], reference: .unknown,
                                             resume: resume, shuffled: shuffled, server: demo)
            #expect(match?.id == "resume")
        }
    }

    /// "Play my favourites" on Apple TV: Siri sends nothing at all.
    @Test func anEmptyRequestIsFavouritesIfThereAreAny() async throws {
        let starred = try await SubsonicClient.shared.getStarred(server: demo).songs
        #expect(await find(nil)?.id == (starred.isEmpty ? "resume" : "favourites"))
    }

    /// "Play music in earsonics", as Apple describes it: only the type is set.
    @Test func onlyTheMusicTypeCarriesOnWithTheQueue() async {
        #expect(await find(nil, .music)?.id == "resume")
    }

    @Test func misheardPlaylistNames() {
        let names = ["Another one", "New test playlist"]
        #expect(SiriMedia.closest(to: "newest", in: names) == 1)   // heard on a real Apple TV
        #expect(SiriMedia.closest(to: "an other one", in: names) == 0)
        #expect(SiriMedia.closest(to: "graduation", in: names) == nil)
        #expect(SiriMedia.closest(to: "one", in: names) == nil)
        #expect(SiriMedia.closest(to: "road trap", in: ["Road Trip", "Road Tram"]) == nil)   // either could be meant
        #expect(SiriMedia.closest(to: "newest", in: []) == nil)
    }

    @Test func myMusicIsTheLibrary() async {
        #expect(await find("my music")?.id == "library")
    }

    @Test func albumAndArtistByName() async throws {
        let song = try #require(try await SubsonicClient.shared.getRandomSongs(size: 50, server: demo)
            .first { $0.album?.isEmpty == false && $0.artist?.isEmpty == false && $0.albumId != nil })
        let found = try #require(try await SubsonicClient.shared.search(query: song.album ?? "", server: demo).albums.first)
        let album = await find(found.name, .album, artist: found.artist)
        #expect(album?.id.hasPrefix("album:") == true)

        let artist = try #require(try await SubsonicClient.shared.search(query: song.artist ?? "", server: demo).artists.first)
        #expect(await find(artist.name, .artist)?.id.hasPrefix("artist:") == true)
        // "Play something by …": no name, only an artist.
        #expect(await find(nil, .music, artist: artist.name)?.id.hasPrefix("artist:") == true)
    }

    /// Siri on Apple TV doesn't say "J. Cole" is an artist, and the server
    /// finds an artist's albums by the artist's name too.
    @Test func anArtistsNameAloneIsTheArtist() async throws {
        let album = try #require(try await SubsonicClient.shared.getRandomSongs(size: 50, server: demo)
            .first { $0.artist?.isEmpty == false })
        let results = try await SubsonicClient.shared.search(query: album.artist ?? "", server: demo)
        let artist = try #require(results.artists.first)
        #expect(await find(artist.name)?.id.hasPrefix("artist:") == true)
    }

    @Test func genresSpeltAnotherWay() {
        #expect(SiriMedia.genre(heard: "Afro-Beat", in: ["Folk", "Afrobeat"]) == 1)
        #expect(SiriMedia.genre(heard: "Afro-Beat", in: ["Folk", "Afrobeats"]) == 1)
        #expect(SiriMedia.genre(heard: "Hip-Hop", in: ["Trip Hop", "hip hop"]) == 1)
        #expect(SiriMedia.genre(heard: "Folk", in: ["Indie Folk", "Folk"]) == 1)
        #expect(SiriMedia.genre(heard: "Reggae", in: ["Rock", "Soul"]) == nil)
    }

    @Test func playlistByName() async throws {
        // A server without playlists has nothing to check.
        guard let playlist = try await SubsonicClient.shared.getPlaylists(server: demo)
            .first(where: { $0.name.count > 3 && !$0.name.lowercased().contains("favo") }) else { return }
        #expect(await find(playlist.name.uppercased(), .playlist)?.id.hasPrefix("playlist:") == true)
    }

    @Test func unknownNameFindsNothing() async {
        #expect(await find("zzqx no such record 9917") == nil)
    }

    @Test func theAppHandlesPlayMediaRequests() {
        let handler = SiriAppDelegate().application(.shared, handlerFor: INPlayMediaIntent())
        #expect(handler is SiriMediaHandler)
    }
}
