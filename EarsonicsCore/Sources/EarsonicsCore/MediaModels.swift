// EarsonicsCore/MediaModels.swift
import Foundation

// MARK: - Artist
public nonisolated struct Artist: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let albumCount: Int?
    public let coverArt: String?
    public var starred: Date?
}

// MARK: - Album
public nonisolated struct Album: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let artist: String?
    public let artistId: String?
    public let coverArt: String?
    public let songCount: Int?
    public let duration: Int?
    public let year: Int?
    public let genre: String?
    public var starred: Date?
    public var songs: [Song]?
}

// MARK: - Song
public nonisolated struct Song: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let album: String?
    public let albumId: String?
    public let artist: String?
    public let artistId: String?
    public let track: Int?
    public let discNumber: Int?
    public let year: Int?
    public let genre: String?
    public let coverArt: String?
    public let size: Int?
    public let contentType: String?
    public let suffix: String?
    public let duration: Int?
    public let bitRate: Int?
    public let path: String?
    public let replayGain: ReplayGainData?
    public var starred: Date?
    /// The user's stars, 1 to 5. Missing (or 0) when they haven't rated it.
    public var userRating: Int?

    public var durationFormatted: String {
        guard let d = duration else { return "--:--" }
        let m = d / 60; let s = d % 60
        return String(format: "%d:%02d", m, s)
    }

    public var isLossless: Bool {
        guard let s = suffix?.lowercased() else { return false }
        return ["flac", "alac", "wav", "aiff", "aif", "ape", "dsf", "dff"].contains(s)
    }
}

// MARK: - ReplayGain
public nonisolated struct ReplayGainData: Codable, Hashable, Sendable {
    public let trackGain: Double?
    public let trackPeak: Double?
    public let albumGain: Double?
    public let albumPeak: Double?
}

// MARK: - Playlist
public nonisolated struct Playlist: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var comment: String?
    public let owner: String?
    public let songCount: Int?
    public let duration: Int?
    public let coverArt: String?
    public var songs: [Song]?
    public let created: Date?
    public let changed: Date?

    public nonisolated enum CodingKeys: String, CodingKey, Sendable {
        case id, name, comment, owner, songCount, duration, coverArt, songs = "entry", created, changed
    }
}

// MARK: - Lyrics
public nonisolated struct Lyrics: Codable, Sendable {
    public let artist: String?
    public let title: String?
    public let value: String?
}

// MARK: - Structured Lyrics (LRC / word-by-word)
/// OpenSubsonic `structuredLyrics`. The lines arrive under the key `line`
/// (the spec and Navidrome); this used to read `lines`, which no server
/// sends, so synced lyrics were never shown. Both are accepted.
public nonisolated struct StructuredLyrics: Codable, Sendable {
    public nonisolated struct Line: Codable, Identifiable, Sendable {
        public var id: Int { start ?? 0 }
        public let start: Int?  // milliseconds
        public let value: String
    }
    public let displayArtist: String?
    public let displayTitle: String?
    public let lang: String?
    /// As sent. For timing against the song, use `timedLines`.
    public let lines: [Line]?
    public let synced: Bool?
    /// Milliseconds applied to every line's timing: positive means the
    /// lyrics appear sooner, negative later. Absent means 0.
    public let offset: Double?

    /// The lines timed against the song: each `start` with `offset` applied
    /// (a line starting at 10 000 ms with an offset of +100 shows at 9 900).
    public var timedLines: [Line] {
        let shift = Int((offset ?? 0).rounded())
        return (lines ?? []).map { Line(start: $0.start.map { $0 - shift }, value: $0.value) }
    }

    private enum CodingKeys: String, CodingKey {
        case displayArtist, displayTitle, lang, synced, offset
        case line, lines
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displayArtist = try container.decodeIfPresent(String.self, forKey: .displayArtist)
        displayTitle = try container.decodeIfPresent(String.self, forKey: .displayTitle)
        lang = try container.decodeIfPresent(String.self, forKey: .lang)
        synced = try container.decodeIfPresent(Bool.self, forKey: .synced)
        offset = try container.decodeIfPresent(Double.self, forKey: .offset)
        lines = try container.decodeIfPresent([Line].self, forKey: .line)
            ?? container.decodeIfPresent([Line].self, forKey: .lines)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(displayArtist, forKey: .displayArtist)
        try container.encodeIfPresent(displayTitle, forKey: .displayTitle)
        try container.encodeIfPresent(lang, forKey: .lang)
        try container.encodeIfPresent(synced, forKey: .synced)
        try container.encodeIfPresent(offset, forKey: .offset)
        try container.encodeIfPresent(lines, forKey: .line)
    }
}

// MARK: - Genre
public nonisolated struct Genre: Identifiable, Codable, Hashable, Sendable {
    public var id: String { value }
    public let value: String
    public let songCount: Int?
    public let albumCount: Int?

    public nonisolated enum CodingKeys: String, CodingKey, Sendable {
        case value, songCount, albumCount
    }
}

// MARK: - MusicIndex (browse by tag)
public nonisolated struct IndexEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let artist: [Artist]?
}

// MARK: - Search Results
public nonisolated struct SearchResult: Sendable {
    public var artists: [Artist]
    public var albums: [Album]
    public var songs: [Song]

    public init(artists: [Artist], albums: [Album], songs: [Song]) {
        self.artists = artists
        self.albums = albums
        self.songs = songs
    }
}

// MARK: - Bookmark
public nonisolated struct Bookmark: Codable, Sendable {
    public let position: Int   // ms
    public let username: String?
    public let comment: String?
    public let created: Date?
    public let changed: Date?
    public let entry: Song?
}
