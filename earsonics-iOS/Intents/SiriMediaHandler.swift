// earsonics-iOS/Intents/SiriMediaHandler.swift
import Intents
import UIKit
import EarsonicsCore

/// Hands Siri's music requests to the app ("Play my favourites in
/// earsonics", "Play Blue Lines by Massive Attack in earsonics"). "Play … in
/// <app>" is Siri's media wording, so these arrive as INPlayMediaIntent
/// rather than as the app's own shortcuts.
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
                                         reference: search?.reference ?? .unknown)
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

    static func find(name rawName: String?, type: INMediaItemType, artist: String?, genres: [String],
                     reference: INMediaReference) async -> Match? {
        let appState = AppState.shared   // starts the app's state if Siri launched it
        guard appState.serverStore.activeServer != nil else { return nil }
        let client = SubsonicClient.shared
        let name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lowered = name.lowercased()

        // "Play earsonics", "resume earsonics".
        if name.isEmpty, genres.isEmpty {
            if reference == .currentlyPlaying || AudioPlayerService.shared.currentSong != nil {
                return item("resume", "earsonics", .music)
            }
            return item("library", "Your music", .music)
        }
        if ["favourite", "favorite", "liked", "starred", "loved"].contains(where: lowered.contains) {
            return item("favourites", "Favourites", .playlist)
        }
        if ["download", "offline"].contains(where: lowered.contains) {
            return item("downloads", "Downloads", .playlist)
        }
        if ["my music", "my library", "some music", "music", "anything", "something"].contains(lowered) {
            return item("library", "Your music", .music)
        }
        if name.isEmpty, let genre = genres.first {
            return await genreItem(genre)
        }

        func playlist() async -> Match? {
            let playlists = (try? await client.getPlaylists()) ?? []
            let found = playlists.first { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
                ?? playlists.first { $0.name.localizedStandardContains(name) }
            return found.map { item("playlist:\($0.id)", $0.name, .playlist) }
        }
        func found(_ wanted: INMediaItemType) async -> Match? {
            guard let results = try? await client.search(query: name, artistCount: 5, albumCount: 5, songCount: 10) else { return nil }
            func byArtist(_ value: String?) -> Bool {
                guard let artist, !artist.isEmpty else { return true }
                return value?.localizedStandardContains(artist) ?? false
            }
            switch wanted {
            case .album:
                return results.albums.first { byArtist($0.artist) }.map { item("album:\($0.id)", $0.name, .album, artist: $0.artist) }
            case .artist:
                return results.artists.first.map { item("artist:\($0.id)", $0.name, .artist) }
            case .song:
                return results.songs.first { byArtist($0.artist) }.map { item("song:\($0.id)", $0.title, .song, artist: $0.artist) }
            default:
                return nil
            }
        }

        switch type {
        case .playlist: return await playlist()
        case .album:    return await found(.album)
        case .artist:   return await found(.artist)
        case .song:     return await found(.song)
        case .genre:    return await genreItem(name)
        default:
            // Unspecified: the closest kind, most specific first.
            if let match = await playlist() { return match }
            for kind in [INMediaItemType.album, .artist, .song] {
                if let match = await found(kind) { return match }
            }
            return await genreItem(name)
        }
    }

    private static func genreItem(_ name: String) async -> Match? {
        let genres = (try? await SubsonicClient.shared.getGenres()) ?? []
        return genres.first { $0.value.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            .map { item("genre:\($0.value)", $0.value, .genre) }
    }

    private static func item(_ id: String, _ title: String, _ type: INMediaItemType, artist: String? = nil) -> Match {
        Match(id: id, title: title, type: type, artist: artist)
    }

    /// Plays what `identifier` names. False if there was nothing to play.
    static func play(_ identifier: String, shuffle: Bool) async -> Bool {
        let appState = AppState.shared
        guard let server = appState.serverStore.activeServer else { return false }
        let client = SubsonicClient.shared
        let player = AudioPlayerService.shared
        let parts = identifier.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts[0], id = parts.count > 1 ? parts[1] : ""

        var songs: [Song] = []
        var context = PlayContext.mix
        var shuffled = shuffle
        switch kind {
        case "resume":
            guard player.currentSong != nil else { return false }
            player.play()
            return true
        case "favourites":
            songs = (try? await client.getStarred().songs) ?? []
            shuffled = true
        case "downloads":
            songs = DownloadStore.shared.downloadedSongs(serverID: server.id)
            shuffled = true
        case "library":
            songs = (try? await client.getRandomSongs(size: 200)) ?? []
        case "album":
            songs = (try? await client.getAlbum(id: id).songs) ?? []
            context = .album(id: id)
        case "playlist":
            songs = (try? await client.getPlaylist(id: id).songs) ?? []
            context = .playlist(id: id)
        case "song":
            // The song, then similar music (a mix carries on).
            songs = (try? await client.getSong(id: id)).map { [$0] } ?? []
        case "genre":
            songs = (try? await client.getRandomSongs(size: 200, genre: id)) ?? []
            context = .genre(name: id)
        case "artist":
            let albums = ((try? await client.getArtistAlbums(artistId: id)) ?? []).sorted { ($0.year ?? 0) < ($1.year ?? 0) }
            for album in albums.prefix(10) {
                songs += (try? await client.getAlbum(id: album.id).songs) ?? []
            }
            context = .artist(id: id)
        default:
            return false
        }
        guard !songs.isEmpty else { return false }
        player.load(songs: songs, startIndex: shuffled ? Int.random(in: songs.indices) : 0, shuffle: shuffled,
                    context: context)
        PlaySource.shared.record(nil)
        return true
    }
}
