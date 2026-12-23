// SharedApp/SiriAI.swift
#if os(iOS)
import AppIntents
import EarsonicsCore
import Intents
import MediaIntents

// Siri AI's way in (iOS 27): Apple's audio schemas. Siri sends what was said
// to `SiriAudioQuery`, which finds it on the server, then has `PlayAudioIntent`
// play it. Both only wrap `SiriMedia`, which SiriKit's requests use too (see
// `SiriMediaHandler`): that stays for devices without Siri AI. The schemas
// don't exist on Apple TV.
//
// Every entity's id is a `SiriMedia` identifier ("album:<id>", "favourites"),
// and saved shortcuts can store it: don't change what one means.

/// Something Siri can play.
@available(iOS 27.0, *)
@UnionValue
enum SiriAudioItem {
    case song(SiriSong)
    case album(SiriAlbum)
    case artist(SiriArtist)
    case playlist(SiriPlaylist)
    /// Favourites, downloads, a genre, the whole library.
    case songCollection(SiriSongCollection)

    init(_ match: SiriMedia.Match) {
        self = switch match.id.prefix(while: { $0 != ":" }) {
        case "song":     .song(SiriSong(match))
        case "album":    .album(SiriAlbum(match))
        case "artist":   .artist(SiriArtist(match))
        case "playlist": .playlist(SiriPlaylist(match))
        default:         .songCollection(SiriSongCollection(match))
        }
    }

    /// The `SiriMedia` identifier.
    var identifier: String {
        switch self {
        case .song(let item): item.id
        case .album(let item): item.id
        case .artist(let item): item.id
        case .playlist(let item): item.id
        case .songCollection(let item): item.id
        }
    }
}

/// Finds what someone asked Siri AI for.
@available(iOS 27.0, *)
struct SiriAudioQuery: IntentValueQuery {
    @MainActor
    func values(for input: AudioSearch) async throws -> [SiriAudioItem] {
        try IntentPlayback.prepare()
        let match: SiriMedia.Match?
        switch input.criteria {
        case .searchQuery(let phrase):
            match = await SiriMedia.find(phrase: phrase)
        case .unspecified:
            // "Play earsonics", "play some music".
            match = await SiriMedia.find(name: nil, type: .unknown, artist: nil, genres: [], reference: .unknown)
        case .url:
            match = nil   // earsonics gives the system no links to its music.
        @unknown default:
            match = nil
        }
        #if DEBUG
        SiriRequestLog.add("Siri AI asked: \(input.criteria)\nfound: \(match.map { "\($0.id) \($0.title)" } ?? "nothing")")
        #endif
        return match.map { [SiriAudioItem($0)] } ?? []
    }
}

@available(iOS 27.0, *)
@AppIntent(schema: .audio.playAudio)
struct PlayAudioIntent: AudioPlaybackIntent {
    var audioEntity: SiriAudioItem
    var playbackAttributes: Set<SiriPlaybackAttribute>
    var warmupAudioQueueResult: SiriWarmupResult?
    var queueLocation: SiriQueueLocation?

    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentPlayback.prepare()
        let identifier = audioEntity.identifier
        let shuffle = playbackAttributes.contains(.shuffle)
        let played = if let queueLocation {
            await SiriMedia.queue(identifier, next: queueLocation == .next, shuffle: shuffle)
        } else {
            await SiriMedia.play(identifier, shuffle: shuffle)
        }
        #if DEBUG
        SiriRequestLog.add("Siri AI played \(identifier): \(played)")
        #endif
        guard played else { throw PlaybackIntentError.nothingToPlay }
        if queueLocation == nil, playbackAttributes.contains(.repeat) {
            let player = AudioPlayerService.shared
            let wanted: RepeatMode = if case .song = audioEntity { .one } else { .all }
            for _ in RepeatMode.allCases where player.repeatMode != wanted { player.cycleRepeat() }
        }
        return .result()
    }
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.playbackAttributes)
enum SiriPlaybackAttribute: String {
    case shuffle
    case `repeat`

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .shuffle: "Shuffle",
        .repeat: "Repeat",
    ]
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.queueInsertionLocation)
enum SiriQueueLocation: String {
    case next
    case tail

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .next: "Play Next",
        .tail: "Play Last",
    ]
}

// MARK: - What Siri can play

@available(iOS 27.0, *)
@AppEntity(schema: .audio.song)
struct SiriSong {
    static let defaultQuery = SiriSongQuery()
    let id: String
    var title: String
    var artistName: String
    var composerName: String?
    var albumTitle: String?
    var artists: [SiriArtist]
    var album: SiriAlbum?
    var composers: [SiriArtist]
    var internationalStandardRecordingCode: String?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(artistName)") }

    init(_ match: SiriMedia.Match) {
        id = match.id
        title = match.title
        artistName = match.artist ?? ""
        artists = []
        composers = []
    }
}

@available(iOS 27.0, *)
struct SiriSongQuery: EntityStringQuery {
    func entities(for identifiers: [SiriSong.ID]) async throws -> [SiriSong] {
        await SiriMedia.items(for: identifiers).map(SiriSong.init)
    }

    func entities(matching string: String) async throws -> [SiriSong] {
        await SiriMedia.items(named: string, type: .song).map(SiriSong.init)
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.album)
struct SiriAlbum {
    static let defaultQuery = SiriAlbumQuery()
    let id: String
    var title: String
    var artistName: String
    var artists: [SiriArtist]
    var universalProductCode: String?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(artistName)") }

    init(_ match: SiriMedia.Match) {
        id = match.id
        title = match.title
        artistName = match.artist ?? ""
        artists = []
    }
}

@available(iOS 27.0, *)
struct SiriAlbumQuery: EntityStringQuery {
    func entities(for identifiers: [SiriAlbum.ID]) async throws -> [SiriAlbum] {
        await SiriMedia.items(for: identifiers).map(SiriAlbum.init)
    }

    func entities(matching string: String) async throws -> [SiriAlbum] {
        await SiriMedia.items(named: string, type: .album).map(SiriAlbum.init)
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.artist)
struct SiriArtist {
    static let defaultQuery = SiriArtistQuery()
    let id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ match: SiriMedia.Match) {
        id = match.id
        name = match.title
    }
}

@available(iOS 27.0, *)
struct SiriArtistQuery: EntityStringQuery {
    func entities(for identifiers: [SiriArtist.ID]) async throws -> [SiriArtist] {
        await SiriMedia.items(for: identifiers).map(SiriArtist.init)
    }

    func entities(matching string: String) async throws -> [SiriArtist] {
        await SiriMedia.items(named: string, type: .artist).map(SiriArtist.init)
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.playlist)
struct SiriPlaylist {
    static let defaultQuery = SiriPlaylistQuery()
    let id: String
    var title: String
    var owner: SiriPlaylistOwner?
    var createdByMe: Bool?
    var curatedForMe: Bool?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    init(_ match: SiriMedia.Match) {
        id = match.id
        title = match.title
    }
}

@available(iOS 27.0, *)
struct SiriPlaylistQuery: EntityStringQuery {
    func entities(for identifiers: [SiriPlaylist.ID]) async throws -> [SiriPlaylist] {
        await SiriMedia.items(for: identifiers).map(SiriPlaylist.init)
    }

    func entities(matching string: String) async throws -> [SiriPlaylist] {
        await SiriMedia.items(named: string, type: .playlist).map(SiriPlaylist.init)
    }
}

/// Asked for by the playlist schema; earsonics doesn't fill it in.
@available(iOS 27.0, *)
@UnionValue
enum SiriPlaylistOwner {
    case person(IntentPerson)
    case name(String)
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.songCollection)
struct SiriSongCollection {
    static let defaultQuery = SiriSongCollectionQuery()
    let id: String
    var title: String?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title ?? "earsonics")") }

    init(_ match: SiriMedia.Match) {
        id = match.id
        title = match.title
    }
}

@available(iOS 27.0, *)
struct SiriSongCollectionQuery: EntityStringQuery {
    func entities(for identifiers: [SiriSongCollection.ID]) async throws -> [SiriSongCollection] {
        await SiriMedia.items(for: identifiers).map(SiriSongCollection.init)
    }

    func entities(matching string: String) async throws -> [SiriSongCollection] {
        await SiriMedia.collections(named: string).map(SiriSongCollection.init)
    }
}

/// Asked for by the play schema, for apps that prepare a queue in advance.
/// earsonics doesn't, so there never is one.
@available(iOS 27.0, *)
@AppEntity(schema: .audio.warmupAudioQueueResult)
struct SiriWarmupResult {
    static let defaultQuery = SiriWarmupResultQuery()
    let id: String

    var displayRepresentation: DisplayRepresentation { "Queue" }
}

@available(iOS 27.0, *)
struct SiriWarmupResultQuery: EntityStringQuery {
    func entities(for identifiers: [SiriWarmupResult.ID]) async throws -> [SiriWarmupResult] { [] }
    func entities(matching string: String) async throws -> [SiriWarmupResult] { [] }
}

extension SiriMedia {
    static func items(for identifiers: [String]) async -> [Match] {
        var items: [Match] = []
        for identifier in identifiers {
            if let item = await item(for: identifier) { items.append(item) }
        }
        return items
    }

    /// The best match of one kind, as a list (what an entity's query returns).
    static func items(named name: String, type: INMediaItemType) async -> [Match] {
        let match = await find(name: name, type: type, artist: nil, genres: [], reference: .unknown)
        // "Favourites" is found whatever kind was asked for, but isn't one.
        return [match].compactMap(\.self).filter { $0.id.contains(":") }
    }

    /// Favourites, downloads, the library, or a genre.
    static func collections(named name: String) async -> [Match] {
        [await find(name: name, type: .genre, artist: nil, genres: [], reference: .unknown)].compactMap(\.self)
    }
}
#endif
