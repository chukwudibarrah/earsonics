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

    // MARK: Siri AI: a whole phrase

    @Test(arguments: [
        ("Blue Lines by Massive Attack", "Blue Lines", INMediaItemType.unknown, "Massive Attack"),
        ("Stand by Me by Ben E. King", "Stand by Me", .unknown, "Ben E. King"),
        ("the album Graduation by Kanye West in earsonics", "Graduation", .album, "Kanye West"),
        ("something by Masego", "", .unknown, "Masego"),
        ("some songs by J. Cole", "", .unknown, "J. Cole"),
        ("my road trip playlist", "road trip", .playlist, nil),
        ("the playlist called Road Trip", "Road Trip", .playlist, nil),
        ("some reggae", "reggae", .unknown, nil),
        ("some reggae music", "reggae", .unknown, nil),
        ("J. Cole songs", "J. Cole", .unknown, nil),
        ("J. Cole in earsonics Dev", "J. Cole", .unknown, nil),
        ("Intro", "Intro", .unknown, nil),
    ] as [(String, String, INMediaItemType, String?)])
    func phrases(_ phrase: String, _ name: String, _ type: INMediaItemType, _ artist: String?) {
        #expect(SiriMedia.parse(phrase).request == SiriMedia.Request(name: name, type: type, artist: artist))
    }

    @Test func favouritesAreAskedForNotJustMentioned() {
        let kinds: Set = ["favourites", "favorite", "liked", "starred"]
        for name in ["my favourites", "Favorite songs", "liked songs", "songs I've starred", "all my liked music"] {
            #expect(SiriMedia.asks(name, for: kinds), "\(name)")
        }
        for name in ["Favorite Crime", "My Favourite Things", "music", "my playlist", ""] {
            #expect(!SiriMedia.asks(name, for: kinds), "\(name)")
        }
    }

    @Test(arguments: [("my favourites", "favourites"), ("my favourite songs", "favourites"), ("some music", "library"),
                      ("my music", "library")])
    func phrasesForEverything(_ phrase: String, _ id: String) async {
        #expect(await SiriMedia.find(phrase: phrase, server: demo)?.id == id)
    }

    @Test func aPhraseFindsTheSongAlbumArtistAndGenre() async throws {
        let client = SubsonicClient.shared
        // A title with nothing in it that means something in a request.
        let song = try #require(try await client.getRandomSongs(size: 100, server: demo).first {
            ($0.artist ?? "").wholeMatch(of: /[A-Za-z ]{4,}/) != nil && $0.title.wholeMatch(of: /[A-Za-z]{4,}( [A-Za-z]{4,})*/) != nil
                && $0.title.lowercased().firstMatch(of: /\b(some|song|songs|music|track|album|artist|band|playlist|genre)\b/) == nil
        })
        let artist = try #require(song.artist)
        let found = try #require(await SiriMedia.find(phrase: "\(song.title) by \(artist)", server: demo))
        #expect(SiriMedia.letters(found.title) == SiriMedia.letters(song.title))
        #expect(found.artist?.localizedStandardContains(artist) == true)

        let known = try #require(try await client.search(query: artist, server: demo).artists.first)
        for phrase in ["something by \(known.name)", "\(known.name) songs"] {
            #expect(await SiriMedia.find(phrase: phrase, server: demo)?.id.hasPrefix("artist:") == true, "\(phrase)")
        }

        let genre = try #require(try await client.getGenres(server: demo).first { $0.value.wholeMatch(of: /[A-Za-z]{5,}/) != nil })
        #expect(await SiriMedia.find(phrase: "the genre \(genre.value)", server: demo)?.id.hasPrefix("genre:") == true)
        #expect(await SiriMedia.find(phrase: "zzqx no such record 9917", server: demo) == nil)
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
