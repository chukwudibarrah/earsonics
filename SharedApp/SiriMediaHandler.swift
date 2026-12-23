// SharedApp/SiriMediaHandler.swift
import Intents
import UIKit
import EarsonicsCore

/// Hands Siri's music requests to the app ("Play my favourites in
/// earsonics", "Play Blue Lines by Massive Attack in earsonics"). "Play … in
/// <app>" is Siri's media wording, so these arrive as INPlayMediaIntent
/// rather than as the app's own shortcuts. On Apple TV they're the only way
/// in: App Shortcuts (an app's own phrases) aren't supported there.
final class SiriAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INPlayMediaIntent ? SiriMediaHandler() : nil
    }
}

/// Finds what was asked for on the active server, then plays it in the app
/// (which Siri starts in the background if needed).
nonisolated final class SiriMediaHandler: NSObject, INPlayMediaIntentHandling, @unchecked Sendable {
    func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        let search = intent.mediaSearch
        let match = await SiriMedia.find(name: search?.mediaName, type: search?.mediaType ?? .unknown,
                                         artist: search?.artistName, genres: search?.genreNames ?? [],
                                         reference: search?.reference ?? .unknown,
                                         // No search at all is "Play earsonics".
                                         resume: search == nil || intent.resumePlayback == true,
                                         shuffled: intent.playShuffled ?? false)
        #if DEBUG
        await SiriRequestLog.add("asked: \(intent)\nsearch: \(search.map { "\($0)" } ?? "none")\nfound: \(match.map { "\($0.id) \($0.title)" } ?? "nothing")")
        #endif
        guard let match else {
            return [INPlayMediaMediaItemResolutionResult(mediaItemResolutionResult: .unsupported())]
        }
        let item = INMediaItem(identifier: match.id, title: match.title, type: match.type, artwork: nil,
                               artist: match.artist)
        return INPlayMediaMediaItemResolutionResult.successes(with: [item])
    }

    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        guard let item = intent.mediaItems?.first, let identifier = item.identifier else {
            return INPlayMediaIntentResponse(code: .failure, userActivity: nil)
        }
        let played = await SiriMedia.play(identifier, shuffle: intent.playShuffled ?? false)
        #if DEBUG
        await SiriRequestLog.add("played \(identifier): \(played)")
        #endif
        return INPlayMediaIntentResponse(code: played ? .success : .failure, userActivity: nil)
    }
}

/// The search and playback behind Siri requests. Identifiers say what to
/// play: "favourites", "downloads", "library", "resume", or "album:<id>",
/// "artist:<id>", "playlist:<id>", "song:<id>", "genre:<name>".
@MainActor
enum SiriMedia {
    /// What a search found (made into an INMediaItem off the main actor).
    nonisolated struct Match: Sendable {
        let id: String
        let title: String
        let type: INMediaItemType
        let artist: String?
    }

    /// Finds what a whole phrase asks for: Siri AI sends "Blue Lines by
    /// Massive Attack" or "my road trip playlist" as it was said.
    ///
    /// Words like "by" and "album" can be part of a name too ("Stand by Me",
    /// "Song 2"), so something with exactly the phrase as its name wins.
    static func find(phrase: String, server: Server? = nil) async -> Match? {
        let (whole, request) = parse(phrase)
        async let asSaid = find(name: whole, type: .unknown, artist: nil, genres: [], reference: .unknown, server: server)
        guard request.name != whole || request.artist != nil else { return await asSaid }
        async let asAsked = find(name: request.name, type: request.type, artist: request.artist, genres: [],
                                 reference: .unknown, server: server)
        let named = await asSaid
        if let named, !named.id.contains(":") || letters(named.title) == letters(whole) { return named }
        return await asAsked ?? named
    }

    /// What a phrase names, with the words around it taken off.
    nonisolated struct Request: Equatable {
        var name: String
        var type = INMediaItemType.unknown
        var artist: String?
    }

    /// The phrase without the app's name, and what it asks for.
    nonisolated static func parse(_ phrase: String) -> (whole: String, request: Request) {
        let whole = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacing(/(?i)\s+(?:in|on|from|with|using)\s+earsonics(?:\s+dev)?$/, with: "")
        var request = Request(name: whole)
        // The last "by": "Stand by Me by Ben E. King".
        if let match = whole.wholeMatch(of: /(?i)(.+)\s+by\s+(.+)/) {
            request.name = String(match.1)
            request.artist = String(match.2)
            if request.name.wholeMatch(of: /(?i)(?:some |any )?(?:music|songs?|tracks?|albums?|something|anything)/) != nil {
                request.name = ""   // anything by them
                return (whole, request)
            }
        }
        func type(_ word: Substring) -> INMediaItemType {
            switch word.lowercased() {
            case "album": .album
            case "song", "track": .song
            case "artist", "band": .artist
            case "playlist": .playlist
            default: .genre
            }
        }
        if let match = request.name.wholeMatch(of: /(?i)(?:the |my )?(album|song|track|artist|band|playlist|genre)\s+(?:called |named )?(.+)/) {
            request.type = type(match.1)
            request.name = String(match.2)
        } else if let match = request.name.wholeMatch(of: /(?i)(?:the |my )?(.+?)\s+(album|song|track|playlist|genre)/) {
            request.type = type(match.2)
            request.name = String(match.1)
        } else if let match = request.name.wholeMatch(of: /(?i)some\s+(.+?)(?:\s+(?:music|songs))?/) {
            request.name = String(match.1)   // "some reggae"
        } else if let match = request.name.wholeMatch(of: /(?i)(.+?)\s+(?:music|songs)/) {
            request.name = String(match.1)   // "reggae music", "J. Cole songs"
        }
        return (whole, request)
    }

    /// Whether a request is only for one of `kinds` ("my liked songs"), not
    /// for something with such a word in its name ("Favorite Crime").
    nonisolated static func asks(_ name: String, for kinds: Set<String>) -> Bool {
        let around: Set<String> = ["my", "the", "all", "some", "song", "songs", "music", "track", "tracks", "playlist",
                                   "i", "ve", "have"]
        let telling = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { !around.contains($0) }
        return !telling.isEmpty && telling.allSatisfy(kinds.contains)
    }

    static func find(name rawName: String?, type: INMediaItemType, artist: String?, genres: [String],
                     reference: INMediaReference, resume: Bool = false, shuffled: Bool = false,
                     server: Server? = nil) async -> Match? {
        let appState = AppState.shared   // starts the app's state if Siri launched it
        guard let server = server ?? appState.serverStore.activeServer else { return nil }
        let client = SubsonicClient.shared
        var name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var type = type
        if name.isEmpty, genres.isEmpty, let artist, !artist.isEmpty {
            // "Play something by Masego": only the artist is named.
            name = artist
            type = .artist
        }
        let lowered = name.lowercased()

        // "Play earsonics", "resume earsonics".
        if name.isEmpty, genres.isEmpty {
            #if os(tvOS)
            // Siri on Apple TV leaves out the word in "Play my favourites":
            // the request arrives with an empty search. So does "Play music"
            // (Apple says that has the type music; on tvOS 27.4 beta it
            // doesn't), so the two can't be told apart, and both play these.
            if type == .unknown, reference == .unknown, !resume, !shuffled,
               let starred = try? await client.getStarred(server: server).songs, !starred.isEmpty {
                return item("favourites", "Favourites", .playlist)
            }
            // Carries on with the queue, the saved one included (see `play`).
            return item("resume", "earsonics", .music)
            #else
            if reference == .currentlyPlaying || AudioPlayerService.shared.currentSong != nil {
                return item("resume", "earsonics", .music)
            }
            return item("library", "Your music", .music)
            #endif
        }
        if asks(name, for: ["favourite", "favourites", "favorite", "favorites", "liked", "starred", "loved"]) {
            return item("favourites", "Favourites", .playlist)
        }
        #if os(iOS)
        if asks(name, for: ["download", "downloads", "downloaded", "offline"]) {
            return item("downloads", "Downloads", .playlist)
        }
        #endif
        if ["my music", "my library", "some music", "music", "anything", "something"].contains(lowered) {
            return item("library", "Your music", .music)
        }
        if name.isEmpty, let genre = genres.first {
            return await genreItem(genre, server: server)
        }

        let wantedName = name
        func playlist() async -> Match? {
            let playlists = (try? await client.getPlaylists(server: server)) ?? []
            let found = playlists.first { $0.name.compare(wantedName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                ?? playlists.first { $0.name.localizedStandardContains(wantedName) }
            return found.map { item("playlist:\($0.id)", $0.name, .playlist) }
        }
        /// For when nothing has the name Siri heard.
        func soundalikePlaylist() async -> Match? {
            let playlists = (try? await client.getPlaylists(server: server)) ?? []
            return closest(to: wantedName, in: playlists.map(\.name))
                .map { item("playlist:\(playlists[$0].id)", playlists[$0].name, .playlist) }
        }
        func search() async -> SearchResult? {
            // Many share a title ("Intro"): look further when the artist decides.
            let more = !(artist ?? "").isEmpty
            return try? await client.search(query: wantedName, artistCount: 5, albumCount: more ? 20 : 5,
                                            songCount: more ? 50 : 10, server: server)
        }
        /// The result with just that name, or else (unless `exactly`) the
        /// server's first.
        func found(_ wanted: INMediaItemType, in results: SearchResult?, exactly: Bool = false) -> Match? {
            guard let results else { return nil }
            let heard = letters(wantedName)
            func byArtist(_ value: String?) -> Bool {
                guard let artist, !artist.isEmpty else { return true }
                return value?.localizedStandardContains(artist) ?? false
            }
            func pick<T>(_ items: [T], _ name: (T) -> String) -> T? {
                items.first { letters(name($0)) == heard } ?? (exactly ? nil : items.first)
            }
            switch wanted {
            case .album:
                return pick(results.albums.filter { byArtist($0.artist) }, \.name)
                    .map { item("album:\($0.id)", $0.name, .album, artist: $0.artist) }
            case .artist:
                return pick(results.artists, \.name).map { item("artist:\($0.id)", $0.name, .artist) }
            case .song:
                return pick(results.songs.filter { byArtist($0.artist) }, \.title)
                    .map { item("song:\($0.id)", $0.title, .song, artist: $0.artist) }
            default:
                return nil
            }
        }

        switch type {
        case .playlist:
            if let match = await playlist() { return match }
            return await soundalikePlaylist()
        case .album:    return found(.album, in: await search())
        case .artist:   return found(.artist, in: await search())
        case .song:     return found(.song, in: await search())
        case .genre:    return await genreItem(name, server: server)
        default:
            // Unspecified (on Apple TV, always but for playlists and genres).
            // The server is asked for everything at once, as Siri doesn't
            // wait long.
            async let search = search()
            async let genre = genreItem(wantedName, server: server)
            let playlist = await playlist()
            let results = await search
            // Something with just that name comes first: a server also finds an
            // artist's albums by the artist's name, so "J. Cole" would play
            // one of them.
            if let playlist, letters(playlist.title) == letters(name) { return playlist }
            let hasArtist = !(artist ?? "").isEmpty
            for kind in hasArtist ? [INMediaItemType.album] : [.artist, .album] {
                if let match = found(kind, in: results, exactly: true) { return match }
            }
            // "Soul" is more likely the genre than a song called that.
            if !hasArtist, let match = await genre, letters(match.title) == letters(name) { return match }
            if let match = found(.song, in: results, exactly: true) { return match }
            // Then the closest kind, most specific first.
            if let playlist { return playlist }
            for kind in [INMediaItemType.album, .artist, .song] {
                if let match = found(kind, in: results) { return match }
            }
            if let match = await genre { return match }
            return await soundalikePlaylist()
        }
    }

    /// A name as it sounds, for comparing: "J. Cole" is "J Cole", and
    /// "Afro-Beat" is "Afrobeat".
    nonisolated static func letters(_ text: String) -> [Character] {
        let words = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber }
        let telling = words.filter { !["my", "the", "playlist"].contains($0) }
        return Array((telling.isEmpty ? words : telling).joined())
    }

    /// The one of `names` that's nearly what Siri heard ("newest" for "New
    /// test playlist"): a letter or so different, ignoring spaces and words
    /// like "playlist". Nil if none is close, or two are equally close.
    nonisolated static func closest(to heard: String, in names: [String]) -> Int? {
        func distance(_ a: [Character], _ b: [Character]) -> Int {
            var row = Array(0...b.count)
            for (i, x) in a.enumerated() {
                var diagonal = row[0]
                row[0] = i + 1
                for (j, y) in b.enumerated() {
                    let next = min(row[j] + 1, row[j + 1] + 1, diagonal + (x == y ? 0 : 1))
                    diagonal = row[j + 1]
                    row[j + 1] = next
                }
            }
            return row[b.count]
        }
        let wanted = letters(heard)
        guard wanted.count >= 4 else { return nil }
        let close = names.enumerated().compactMap { index, name -> (index: Int, distance: Int)? in
            let candidate = letters(name)
            let distance = distance(wanted, candidate)
            return distance <= max(1, max(wanted.count, candidate.count) / 5) ? (index, distance) : nil
        }
        guard let best = close.map(\.distance).min() else { return nil }
        let nearest = close.filter { $0.distance == best }
        return nearest.count == 1 ? nearest[0].index : nil
    }

    private static func genreItem(_ name: String, server: Server) async -> Match? {
        let genres = ((try? await SubsonicClient.shared.getGenres(server: server)) ?? []).map(\.value)
        return genre(heard: name, in: genres).map { item("genre:\(genres[$0])", genres[$0], .genre) }
    }

    /// Siri has its own spellings of genres ("Afro-Beat"); the server's come
    /// from the files' tags ("Afrobeats").
    nonisolated static func genre(heard: String, in names: [String]) -> Int? {
        let wanted = letters(heard)
        guard !wanted.isEmpty else { return nil }
        return names.firstIndex { $0.compare(heard, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            ?? names.firstIndex { letters($0) == wanted }
            ?? names.firstIndex { letters($0) == wanted + ["s"] || letters($0) + ["s"] == wanted }
            ?? closest(to: heard, in: names)
    }

    private static func item(_ id: String, _ title: String, _ type: INMediaItemType, artist: String? = nil) -> Match {
        Match(id: id, title: title, type: type, artist: artist)
    }

    /// What `identifier` names, looked up again (Siri keeps only the
    /// identifier). Nil if the active server doesn't have it.
    static func item(for identifier: String) async -> Match? {
        guard let server = AppState.shared.serverStore.activeServer else { return nil }
        let client = SubsonicClient.shared
        let (kind, id) = split(identifier)
        switch kind {
        case "resume":     return item(identifier, "earsonics", .music)
        case "favourites": return item(identifier, "Favourites", .playlist)
        case "downloads":  return item(identifier, "Downloads", .playlist)
        case "library":    return item(identifier, "Your music", .music)
        case "genre":      return item(identifier, id, .genre)
        case "album":
            return (try? await client.getAlbum(id: id, server: server)).map { item(identifier, $0.name, .album, artist: $0.artist) }
        case "artist":
            return (try? await client.getArtist(id: id, server: server)).map { item(identifier, $0.name, .artist) }
        case "song":
            return (try? await client.getSong(id: id, server: server)).map { item(identifier, $0.title, .song, artist: $0.artist) }
        case "playlist":
            return (try? await client.getPlaylists(server: server))?.first { $0.id == id }.map { item(identifier, $0.name, .playlist) }
        default:
            return nil
        }
    }

    private static func split(_ identifier: String) -> (kind: String, id: String) {
        let parts = identifier.split(separator: ":", maxSplits: 1).map(String.init)
        return (parts.first ?? "", parts.count > 1 ? parts[1] : "")
    }

    /// The songs `identifier` names, and how they're played.
    private static func songs(for identifier: String) async -> (songs: [Song], context: PlayContext, shuffled: Bool) {
        guard let server = AppState.shared.serverStore.activeServer else { return ([], .mix, false) }
        let client = SubsonicClient.shared
        let (kind, id) = split(identifier)
        switch kind {
        case "favourites":
            return ((try? await client.getStarred().songs) ?? [], .mix, true)
        case "downloads":
            return (DownloadStore.shared.downloadedSongs(serverID: server.id), .mix, true)
        case "library", "resume":
            return ((try? await client.getRandomSongs(size: 200)) ?? [], .mix, false)
        case "album":
            return ((try? await client.getAlbum(id: id).songs) ?? [], .album(id: id), false)
        case "playlist":
            return ((try? await client.getPlaylist(id: id).songs) ?? [], .playlist(id: id), false)
        case "song":
            // The song, then similar music (a mix carries on).
            return ((try? await client.getSong(id: id)).map { [$0] } ?? [], .mix, false)
        case "genre":
            return ((try? await client.getRandomSongs(size: 200, genre: id)) ?? [], .genre(name: id), false)
        case "artist":
            let albums = ((try? await client.getArtistAlbums(artistId: id)) ?? []).sorted { ($0.year ?? 0) < ($1.year ?? 0) }
            var songs: [Song] = []
            for album in albums.prefix(10) {
                songs += (try? await client.getAlbum(id: album.id).songs) ?? []
            }
            return (songs, .artist(id: id), false)
        default:
            return ([], .mix, false)
        }
    }

    /// Plays what `identifier` names. False if there was nothing to play.
    static func play(_ identifier: String, shuffle: Bool) async -> Bool {
        let player = AudioPlayerService.shared
        guard AppState.shared.serverStore.activeServer != nil else { return false }
        if identifier == "resume" {
            #if os(tvOS)
            // With no queue to carry on with, or asked to shuffle: the library.
            if !shuffle, (try? await IntentPlayback.loadQueueIfNeeded()) != nil {
                player.play()
                return true
            }
            #else
            guard player.currentSong != nil else { return false }
            player.play()
            return true
            #endif
        }
        let (songs, context, alwaysShuffled) = await songs(for: identifier)
        guard !songs.isEmpty else { return false }
        let shuffled = shuffle || alwaysShuffled
        player.load(songs: songs, startIndex: shuffled ? Int.random(in: songs.indices) : 0, shuffle: shuffled,
                    context: context)
        PlaySource.shared.record(nil)
        return true
    }

    /// Adds what `identifier` names to the queue: after the current song, or
    /// at the end. Plays it if there's no queue. False if there was nothing.
    static func queue(_ identifier: String, next: Bool, shuffle: Bool) async -> Bool {
        let player = AudioPlayerService.shared
        guard player.currentSong != nil else { return await play(identifier, shuffle: shuffle) }
        let found = await songs(for: identifier)
        guard !found.songs.isEmpty else { return false }
        let songs = shuffle || found.shuffled ? found.songs.shuffled() : found.songs
        if next { player.addToQueueNext(songs) } else { player.addToQueue(songs) }
        return true
    }
}

#if DEBUG
/// What Siri asked for and what was found, in Caches/siri-requests.log. Siri
/// can only be tried on a real device, and an Apple TV's own log is hard to
/// get at; this file can be copied off with `devicectl device copy from`.
@MainActor
enum SiriRequestLog {
    /// Doesn't hold Siri up: the playlists' names are loaded afterwards.
    static func add(_ entry: String) {
        let time = Date.now.formatted(.iso8601)
        Task {
            await LibraryStore.shared.loadPlaylists()
            let playlists = LibraryStore.shared.playlists.map(\.name).joined(separator: " | ")
            let file = URL.cachesDirectory.appending(path: "siri-requests.log")
            var log = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            log += "\(time) \(entry)\nplaylists: \(playlists)\n\n"
            try? String(log.suffix(50_000)).write(to: file, atomically: true, encoding: .utf8)
        }
    }
}
#endif
