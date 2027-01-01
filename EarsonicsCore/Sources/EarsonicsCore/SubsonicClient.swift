// EarsonicsCore/SubsonicClient.swift
import Foundation
import CryptoKit

// MARK: - Subsonic REST API Client
public final class SubsonicClient {
    public static let shared = SubsonicClient()

    private let apiVersion = "1.16.1"
    /// Sent as the `c` parameter; servers show it as the player name, and
    /// report it as `changedBy` on saved play queues. Different on each
    /// platform, so an app can tell another device's saved queue from its own
    /// (see `QueueRestore.shouldOffer`). Apple TV keeps the original name.
    #if os(tvOS)
    public nonisolated static let clientName = "earsonics"
    #elseif os(macOS)
    public nonisolated static let clientName = "earsonics-Mac"
    #else
    public nonisolated static let clientName = "earsonics-iOS"
    #endif

    /// What to call the app or device that saved a queue, for "Continue from…".
    public nonisolated static func deviceName(forClient name: String?) -> String {
        switch name {
        case "earsonics":     return "your Apple TV"
        case "earsonics-iOS": return "your iPhone or iPad"
        case "earsonics-Mac": return "your Mac"
        case let other?:      return other
        case nil:             return "another app"
        }
    }
    private let jsonFormat  = "json"

    // Current server (set by AppState)
    public var server: Server?

    /// Dedicated session for API calls. The timeout stays generous on purpose:
    /// a slow server (disk spinning up, remote link) can legitimately take a
    /// long time to answer, and aborting such a request only converts a slow
    /// success into a hard failure. Recovery from *dead* pooled connections is
    /// handled by the hedged duplicate request in `requestData`, not by this
    /// timeout. Responses carry a per-request auth salt so they're never
    /// cacheable.
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            // A date the parser can't read mustn't fail the whole response
            // (one odd "created" date would hide an entire album list), so it
            // becomes the earliest date instead.
            return SubsonicClient.parseTimestamp(text) ?? Date(timeIntervalSince1970: 0)
        }
        return d
    }()

    // MARK: - Auth params
    private func authParams(for srv: Server) -> [URLQueryItem] {
        let salt = randomSalt()
        let token = md5(srv.password + salt)
        return [
            URLQueryItem(name: "u", value: srv.username),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: apiVersion),
            URLQueryItem(name: "c", value: Self.clientName),
            URLQueryItem(name: "f", value: jsonFormat)
        ]
    }

    private func randomSalt(length: Int = 16) -> String {
        let chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        return String((0..<length).map { _ in chars.randomElement()! })
    }

    private func md5(_ str: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(str.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - URL builder
    public func url(endpoint: String, params: [URLQueryItem] = [], server srv: Server? = nil) -> URL? {
        guard let s = srv ?? server else { return nil }
        var comps = URLComponents(string: "\(s.baseURL)/rest/\(endpoint)")
        var items = authParams(for: s)
        items.append(contentsOf: params)
        comps?.queryItems = items
        return comps?.url
    }

    // MARK: - Stream URL
    /// Builds a stream URL for the given quality. `.original` requests the raw
    /// library file; the MP3 qualities ask the server to transcode.
    /// `timeOffset` (whole seconds) starts a transcode that far into the song;
    /// only servers with the `transcodeOffset` extension honour it, and only
    /// when transcoding (see `StreamRestart`).
    public func streamURL(songId: String, quality: StreamQuality = .original, timeOffset: Int = 0,
                          server srv: Server? = nil) -> URL? {
        var params = [URLQueryItem(name: "id", value: songId)]
        params.append(contentsOf: quality.streamParams)
        if timeOffset > 0 { params.append(URLQueryItem(name: "timeOffset", value: "\(timeOffset)")) }
        return url(endpoint: "stream.view", params: params, server: srv)
    }

    // MARK: - Cover Art URL
    public func coverArtURL(id: String, size: Int? = nil, server srv: Server? = nil) -> URL? {
        var params = [URLQueryItem(name: "id", value: id)]
        if let s = size { params.append(URLQueryItem(name: "size", value: "\(s)")) }
        return url(endpoint: "getCoverArt.view", params: params, server: srv)
    }

    // MARK: - Generic request
    /// `post: true` sends the parameters as a form body instead of in the URL
    /// (OpenSubsonic `formPost`), for requests too large for a URL — such as
    /// saving a long play queue. Only use it when the server supports it.
    private func fetch(endpoint: String, params: [URLQueryItem] = [], server srv: Server? = nil,
                       hedged: Bool = true, post: Bool = false) async throws -> SubsonicResponseBody {
        guard let request = makeRequest(endpoint: endpoint, params: params, server: srv, post: post) else {
            throw SubsonicError.invalidURL
        }
        let data: Data
        do {
            data = try await requestData(for: request, hedged: hedged)
        } catch let error as URLError where error.code == .appTransportSecurityRequiresSecureConnection {
            throw SubsonicError.insecureConnectionBlocked
        }
        return try decodeResponse(data)
    }

    /// Decodes a server reply, turning a "failed" status into an error.
    public func decodeResponse(_ data: Data) throws -> SubsonicResponseBody {
        let wrapper = try decoder.decode(SubsonicResponse<SubsonicResponseBody>.self, from: data)
        guard wrapper.subsonicResponse.status == "ok" else {
            let error = wrapper.subsonicResponse.error
            throw SubsonicError.serverError(code: error?.code, message: error?.message ?? "Unknown error")
        }
        return wrapper.subsonicResponse
    }

    /// How long the first attempt gets before a duplicate request is hedged on
    /// a fresh connection. A healthy server answers well within this; a dead
    /// pooled connection never will, so recovery arrives ~this fast.
    private static let hedgeDelayNanos: UInt64 = 3_000_000_000

    /// Fetches data with a *hedged* duplicate rather than a timeout-and-retry.
    ///
    /// After the app sits idle or is suspended, every keep-alive connection in
    /// the session's pool can be silently dead — and the Home screen opens
    /// several at once, so a single retry can land on a second dead socket and
    /// fail too. Aborting the first attempt is also wrong when the server is
    /// merely slow: that turns a late success into a hard failure.
    ///
    /// So instead: the first attempt is left running, and if it hasn't
    /// answered within `hedgeDelayNanos` a duplicate fires on a brand-new
    /// single-use session (a guaranteed-fresh connection — the same thing
    /// backing out and reopening a screen used to achieve by hand). Whichever
    /// attempt finishes first wins; the loser is cancelled, which also tears
    /// down its dead socket so the pool progressively heals.
    ///
    /// `hedged: false` performs one attempt with a single sequential retry on
    /// a fresh connection instead — for mutating endpoints, where two racing
    /// copies of the same call could double-apply.
    private func requestData(for request: URLRequest, hedged: Bool = true) async throws -> Data {
        guard hedged else {
            do {
                return try await Self.perform(request, on: session)
            } catch let error as URLError where error.code != .cancelled {
                return try await Self.performOnFreshConnection(request)
            }
        }

        return try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask { [session] in
                try await Self.perform(request, on: session)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: Self.hedgeDelayNanos)
                return try await Self.performOnFreshConnection(request)
            }
            defer { group.cancelAll() }

            var lastNetworkError: Error? = nil
            while let outcome = await group.nextResult() {
                switch outcome {
                case .success(let data):
                    return data
                case .failure(let error as URLError):
                    // A losing attempt is cancelled by the winner — ignore it.
                    // Other network errors: let the remaining attempt play out.
                    if error.code != .cancelled { lastNetworkError = error }
                case .failure(is CancellationError):
                    continue
                case .failure(let error):
                    // HTTP/server errors mean the connection works; a duplicate
                    // request would get the same answer, so fail fast.
                    throw error
                }
            }
            throw lastNetworkError ?? CancellationError()
        }
    }

    private static func perform(_ request: URLRequest, on session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw SubsonicError.httpError(http.statusCode)
        }
        return data
    }

    /// One request on a throwaway session: guarantees a fresh connection that
    /// no stale pooled socket can stall.
    private static func performOnFreshConnection(_ request: URLRequest) async throws -> Data {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.urlCache = nil
        let fresh = URLSession(configuration: cfg)
        defer { fresh.finishTasksAndInvalidate() }
        return try await perform(request, on: fresh)
    }

    /// A GET with the parameters in the URL, or a form POST with them in the
    /// body. Either way the auth parameters (and so the token) travel the same
    /// way as every other request.
    private func makeRequest(endpoint: String, params: [URLQueryItem], server srv: Server?, post: Bool) -> URLRequest? {
        guard post else { return url(endpoint: endpoint, params: params, server: srv).map { URLRequest(url: $0) } }
        guard let s = srv ?? server, let endpointURL = URL(string: "\(s.baseURL)/rest/\(endpoint)") else { return nil }
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formEncoded(authParams(for: s) + params).utf8)
        return request
    }

    /// `application/x-www-form-urlencoded` body. Stricter than URL query
    /// encoding: `+`, `&` and `=` inside values must be escaped too, or the
    /// server would read `+` as a space and split values at `&`/`=`.
    public nonisolated static func formEncoded(_ items: [URLQueryItem]) -> String {
        // ASCII unreserved characters only (`.alphanumerics` would let
        // non-ASCII letters through unescaped).
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return items.map { item in
            let name = item.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            let value = (item.value ?? "").addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            return "\(name)=\(value)"
        }.joined(separator: "&")
    }

    // MARK: - Ping
    public func ping(server srv: Server) async throws -> Bool {
        let r = try await fetch(endpoint: "ping.view", server: srv)
        // Only letters, digits and dots, in case a server puts more in it.
        serverSoftware[srv.id] = [r.type, r.serverVersion].compactMap { $0 }
            .map { String($0.prefix(30).filter { $0.isASCII && ($0.isLetter || $0.isNumber || ".- ".contains($0)) }) }
            .joined(separator: " ")
        return r.status == "ok"
    }

    /// The server software and its version, e.g. "navidrome 0.66.0", once it
    /// has answered. For `ProblemReport`; older servers don't say.
    func software(of server: Server) -> String? {
        serverSoftware[server.id].flatMap { $0.isEmpty ? nil : $0 }
    }
    private var serverSoftware: [UUID: String] = [:]

    // MARK: - Artists
    public func getArtists(server srv: Server? = nil) async throws -> [Artist] {
        let r = try await fetch(endpoint: "getArtists.view", server: srv)
        let indexes = r.artists?.index ?? []
        return indexes.flatMap { $0.artist ?? [] }
    }

    // MARK: - Artist detail
    public func getArtist(id: String, server srv: Server? = nil) async throws -> Artist {
        let r = try await fetch(endpoint: "getArtist.view",
                                params: [URLQueryItem(name: "id", value: id)], server: srv)
        guard let artist = r.artist else { throw SubsonicError.missingData }
        return artist.asArtist
    }

    // MARK: - Artist albums
    public func getArtistAlbums(artistId: String, server srv: Server? = nil) async throws -> [Album] {
        let r = try await fetch(endpoint: "getArtist.view",
                                params: [URLQueryItem(name: "id", value: artistId)], server: srv)
        return r.artist?.albumList ?? []
    }

    // MARK: - Album detail
    public func getAlbum(id: String, server srv: Server? = nil) async throws -> Album {
        let r = try await fetch(endpoint: "getAlbum.view",
                                params: [URLQueryItem(name: "id", value: id)], server: srv)
        guard let album = r.album else { throw SubsonicError.missingData }
        return album.asAlbum
    }

    // MARK: - Recent / Random Albums
    public func getAlbumList(type: String = "recent", size: Int = 50, offset: Int = 0, server srv: Server? = nil) async throws -> [Album] {
        let r = try await fetch(endpoint: "getAlbumList2.view",
                                params: [URLQueryItem(name: "type", value: type),
                                         URLQueryItem(name: "size", value: "\(size)"),
                                         URLQueryItem(name: "offset", value: "\(offset)")],
                                server: srv)
        return r.albumList2?.album ?? []
    }

    // MARK: - Song detail
    public func getSong(id: String, server srv: Server? = nil) async throws -> Song {
        let r = try await fetch(endpoint: "getSong.view",
                                params: [URLQueryItem(name: "id", value: id)], server: srv)
        guard let song = r.song else { throw SubsonicError.missingData }
        return song
    }

    // MARK: - Playlists
    public func getPlaylists(server srv: Server? = nil) async throws -> [Playlist] {
        let r = try await fetch(endpoint: "getPlaylists.view", server: srv)
        return r.playlists?.playlist ?? []
    }

    public func getPlaylist(id: String, server srv: Server? = nil) async throws -> Playlist {
        let r = try await fetch(endpoint: "getPlaylist.view",
                                params: [URLQueryItem(name: "id", value: id)], server: srv)
        guard let pl = r.playlist else { throw SubsonicError.missingData }
        return pl
    }

    public func createPlaylist(name: String, songIds: [String] = [], server srv: Server? = nil) async throws -> Playlist {
        var params = [URLQueryItem(name: "name", value: name)]
        params += songIds.map { URLQueryItem(name: "songId", value: $0) }
        let r = try await fetch(endpoint: "createPlaylist.view", params: params, server: srv, hedged: false)
        guard let pl = r.playlist else { throw SubsonicError.missingData }
        return pl
    }

    public func updatePlaylist(id: String, name: String? = nil, comment: String? = nil,
                        songIdsToAdd: [String] = [], indexesToRemove: [Int] = [],
                        server srv: Server? = nil) async throws {
        var params = [URLQueryItem(name: "playlistId", value: id)]
        if let n = name { params.append(URLQueryItem(name: "name", value: n)) }
        if let c = comment { params.append(URLQueryItem(name: "comment", value: c)) }
        params += songIdsToAdd.map { URLQueryItem(name: "songIdToAdd", value: $0) }
        params += indexesToRemove.map { URLQueryItem(name: "songIndexToRemove", value: "\($0)") }
        _ = try await fetch(endpoint: "updatePlaylist.view", params: params, server: srv, hedged: false)
    }

    public func deletePlaylist(id: String, server srv: Server? = nil) async throws {
        _ = try await fetch(endpoint: "deletePlaylist.view",
                            params: [URLQueryItem(name: "id", value: id)], server: srv, hedged: false)
    }

    // MARK: - Starred
    public func getStarred(server srv: Server? = nil) async throws -> (artists: [Artist], albums: [Album], songs: [Song]) {
        let r = try await fetch(endpoint: "getStarred2.view", server: srv)
        return (r.starred2?.artist ?? [], r.starred2?.album ?? [], r.starred2?.song ?? [])
    }

    public func star(songId: String? = nil, albumId: String? = nil, artistId: String? = nil, server srv: Server? = nil) async throws {
        var params: [URLQueryItem] = []
        if let id = songId   { params.append(URLQueryItem(name: "id", value: id)) }
        if let id = albumId  { params.append(URLQueryItem(name: "albumId", value: id)) }
        if let id = artistId { params.append(URLQueryItem(name: "artistId", value: id)) }
        _ = try await fetch(endpoint: "star.view", params: params, server: srv, hedged: false)
    }

    public func unstar(songId: String? = nil, albumId: String? = nil, artistId: String? = nil, server srv: Server? = nil) async throws {
        var params: [URLQueryItem] = []
        if let id = songId   { params.append(URLQueryItem(name: "id", value: id)) }
        if let id = albumId  { params.append(URLQueryItem(name: "albumId", value: id)) }
        if let id = artistId { params.append(URLQueryItem(name: "artistId", value: id)) }
        _ = try await fetch(endpoint: "unstar.view", params: params, server: srv, hedged: false)
    }

    // MARK: - Rating
    /// 1 to 5 stars; 0 takes the rating away.
    public func setRating(songId: String, rating: Int, server srv: Server? = nil) async throws {
        _ = try await fetch(endpoint: "setRating.view",
                            params: [URLQueryItem(name: "id", value: songId),
                                     URLQueryItem(name: "rating", value: "\(rating)")],
                            server: srv, hedged: false)
    }

    // MARK: - Scrobble
    /// `submission: false` reports "now playing"; `true` records a play.
    /// `time` is when the play started (the server records the play then).
    public func scrobble(id: String, submission: Bool = true, time: Date? = nil, server srv: Server? = nil) async throws {
        var params = [URLQueryItem(name: "id", value: id),
                      URLQueryItem(name: "submission", value: submission ? "true" : "false")]
        if let time {
            params.append(URLQueryItem(name: "time", value: String(Int64(time.timeIntervalSince1970 * 1000))))
        }
        _ = try await fetch(endpoint: "scrobble.view", params: params, server: srv, hedged: false)
    }

    // MARK: - OpenSubsonic extensions
    /// Extension names per server, once known. A server without OpenSubsonic
    /// answers with an error, which counts as "none"; a network failure isn't
    /// cached, so the next call asks again.
    private var extensionsByServer: [UUID: Set<String>] = [:]

    /// The extensions already fetched for a server, without asking it; nil
    /// until `openSubsonicExtensions` has had an answer.
    public func knownOpenSubsonicExtensions(server srv: Server) -> Set<String>? {
        extensionsByServer[srv.id]
    }

    public func openSubsonicExtensions(server srv: Server) async -> Set<String> {
        if let known = extensionsByServer[srv.id] { return known }
        do {
            let r = try await fetch(endpoint: "getOpenSubsonicExtensions.view", server: srv)
            let names = Set(r.openSubsonicExtensions?.map(\.name) ?? [])
            extensionsByServer[srv.id] = names
            return names
        } catch SubsonicError.serverError, SubsonicError.httpError {
            extensionsByServer[srv.id] = []
            return []
        } catch {
            return []
        }
    }

    // MARK: - Play queue
    /// A play queue saved on the server, by this or any other Subsonic app.
    public nonisolated struct RemotePlayQueue: Sendable {
        public let songs: [Song]
        public let currentIndex: Int
        /// Seconds into the current song.
        public let position: Double
        public let changed: Date?
        /// Client name of the app that saved it (its `c` parameter).
        public let changedBy: String?
        /// What that device was doing, if it runs earsonics.
        public var note: QueueSaveNote?
    }

    /// Without `formPost`, the queue travels in the URL, which proxies in front
    /// of a server commonly cap at around 8 KB; this many ids stays well under.
    public static let maxQueueIDsInURL = 200

    /// The server's saved queue, or nil if it has none. Uses the index-based
    /// endpoint when available: with duplicate songs, the id-based one can't
    /// say which copy is current.
    public func getPlayQueue(server srv: Server) async throws -> RemotePlayQueue? {
        let extensions = await openSubsonicExtensions(server: srv)
        let body: RemotePlayQueueBody?
        let byIndex = extensions.contains("indexBasedQueue")
        if byIndex {
            body = try await fetch(endpoint: "getPlayQueueByIndex.view", server: srv).playQueueByIndex
        } else {
            body = try await fetch(endpoint: "getPlayQueue.view", server: srv).playQueue
        }
        guard let body, let songs = body.entry, !songs.isEmpty else { return nil }
        let index = byIndex
            ? (body.currentIndex ?? 0)
            : (body.current.flatMap { current in songs.firstIndex { $0.id == current } } ?? 0)
        return RemotePlayQueue(
            songs: songs,
            currentIndex: min(max(index, 0), songs.count - 1),
            position: Double(body.position ?? 0) / 1000,
            changed: body.changed.flatMap(Self.parseTimestamp),
            changedBy: body.changedBy,
            note: QueueSaveNote(milliseconds: body.position ?? 0, savedBy: body.changedBy))
    }

    /// What the same account's other earsonics devices are playing, one entry
    /// per device and song. Nil if the server doesn't say: this device, which
    /// is playing, isn't on its list either.
    func otherPlayers(server srv: Server) async throws -> Set<OtherPlayer>? {
        let entries = try await fetch(endpoint: "getNowPlaying.view", server: srv, hedged: false).nowPlaying?.entry ?? []
        let mine = entries.filter { $0.username?.lowercased() == srv.username.lowercased() }
        guard mine.contains(where: { $0.playerName == Self.clientName }) else { return nil }
        return Set(mine.filter { $0.playerName != Self.clientName && QueueSaveNote.isOurs($0.playerName) }
            .map { OtherPlayer(client: $0.playerName ?? "", songID: $0.id) })
    }

    /// Saves the queue on the server. An empty list clears it.
    public func savePlayQueue(songIDs: [String], currentIndex: Int, position: Double, note: QueueSaveNote? = nil,
                              server srv: Server) async throws {
        let extensions = await openSubsonicExtensions(server: srv)
        let post = extensions.contains("formPost")
        let byIndex = extensions.contains("indexBasedQueue")

        var ids = songIDs
        var index = min(max(currentIndex, 0), max(ids.count - 1, 0))
        if !post, ids.count > Self.maxQueueIDsInURL {
            // Keep a window around the current song: a little history, then
            // what's coming up.
            let start = max(0, min(index - 20, ids.count - Self.maxQueueIDsInURL))
            ids = Array(ids[start..<(start + Self.maxQueueIDsInURL)])
            index -= start
        }

        var params = ids.map { URLQueryItem(name: "id", value: $0) }
        if !ids.isEmpty {
            params.append(byIndex ? URLQueryItem(name: "currentIndex", value: String(index))
                                  : URLQueryItem(name: "current", value: ids[index]))
            params.append(URLQueryItem(name: "position", value: String(QueueSaveNote.milliseconds(for: position, note: note))))
        }
        _ = try await fetch(endpoint: byIndex ? "savePlayQueueByIndex.view" : "savePlayQueue.view",
                            params: params, server: srv, hedged: false, post: post)
    }

    /// Parses a server timestamp — used for every date the server sends.
    /// Servers send anything from no fraction to nanoseconds (Navidrome:
    /// `2026-11-01T12:52:06.49936326Z`); the fraction is cut to milliseconds
    /// so parsing doesn't depend on how many digits the parser accepts.
    public nonisolated static func parseTimestamp(_ string: String) -> Date? {
        var text = string
        if let dot = text.firstIndex(of: "."),
           let zone = text[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            let digits = text[text.index(after: dot)..<zone]
            let millis = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
            text.replaceSubrange(text.index(after: dot)..<zone, with: millis)
        }
        if let date = try? isoWithFraction.parse(text) { return date }
        if let date = try? isoPlain.parse(text) { return date }
        // Rare older formats, such as an offset without a colon ("+0100").
        let legacy = DateFormatter()
        legacy.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSZ", "yyyy-MM-dd'T'HH:mm:ssZ"] {
            legacy.dateFormat = format
            if let date = legacy.date(from: text) { return date }
        }
        return nil
    }

    /// Created once and shared: format styles are thread-safe values, unlike
    /// the formatters this used to create for every date.
    nonisolated private static let isoWithFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    nonisolated private static let isoPlain = Date.ISO8601FormatStyle()

    // MARK: - Lyrics
    public func getLyrics(artist: String? = nil, title: String? = nil, server srv: Server? = nil) async throws -> Lyrics? {
        var params: [URLQueryItem] = []
        if let a = artist { params.append(URLQueryItem(name: "artist", value: a)) }
        if let t = title  { params.append(URLQueryItem(name: "title", value: t)) }
        let r = try await fetch(endpoint: "getLyrics.view", params: params, server: srv)
        return r.lyrics
    }

    public func getLyricsBySongId(id: String, server srv: Server? = nil) async throws -> [StructuredLyrics] {
        let r = try await fetch(endpoint: "getLyricsBySongId.view",
                                params: [URLQueryItem(name: "id", value: id)], server: srv)
        return r.lyricsList?.structuredLyrics ?? []
    }

    // MARK: - Search
    public func search(query: String, artistCount: Int = 10, albumCount: Int = 10, songCount: Int = 20,
                songOffset: Int = 0, server srv: Server? = nil) async throws -> SearchResult {
        let params: [URLQueryItem] = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "artistCount", value: "\(artistCount)"),
            URLQueryItem(name: "albumCount", value: "\(albumCount)"),
            URLQueryItem(name: "songCount", value: "\(songCount)"),
            URLQueryItem(name: "songOffset", value: "\(songOffset)")
        ]
        let r = try await fetch(endpoint: "search3.view", params: params, server: srv)
        return SearchResult(
            artists: r.searchResult3?.artist ?? [],
            albums:  r.searchResult3?.album ?? [],
            songs:   r.searchResult3?.song ?? []
        )
    }

    // MARK: - Library status
    /// The server's song count and whether a scan is running (e.g. for a
    /// library summary). Servers that don't report a count give nil.
    public func getScanStatus(server srv: Server? = nil) async throws -> ScanStatus {
        let r = try await fetch(endpoint: "getScanStatus.view", server: srv)
        guard let status = r.scanStatus else { throw SubsonicError.missingData }
        return status
    }

    // MARK: - Genres
    public func getGenres(server srv: Server? = nil) async throws -> [Genre] {
        let r = try await fetch(endpoint: "getGenres.view", server: srv)
        return r.genres?.genre ?? []
    }

    /// A genre's albums, alphabetically.
    public func getAlbumsByGenre(genre: String, size: Int = 100, offset: Int = 0,
                                 server srv: Server? = nil) async throws -> [Album] {
        let r = try await fetch(endpoint: "getAlbumList2.view",
                                params: [URLQueryItem(name: "type", value: "byGenre"),
                                         URLQueryItem(name: "genre", value: genre),
                                         URLQueryItem(name: "size", value: "\(size)"),
                                         URLQueryItem(name: "offset", value: "\(offset)")],
                                server: srv)
        return r.albumList2?.album ?? []
    }

    // MARK: - Songs by genre
    public func getSongsByGenre(genre: String, count: Int = 50, offset: Int = 0, server srv: Server? = nil) async throws -> [Song] {
        let r = try await fetch(endpoint: "getSongsByGenre.view",
                                params: [URLQueryItem(name: "genre", value: genre),
                                         URLQueryItem(name: "count", value: "\(count)"),
                                         URLQueryItem(name: "offset", value: "\(offset)")],
                                server: srv)
        return r.songsByGenre?.song ?? []
    }

    // MARK: - Random songs
    public func getRandomSongs(size: Int = 50, genre: String? = nil, server srv: Server? = nil) async throws -> [Song] {
        var params = [URLQueryItem(name: "size", value: "\(size)")]
        if let genre { params.append(URLQueryItem(name: "genre", value: genre)) }
        let r = try await fetch(endpoint: "getRandomSongs.view", params: params, server: srv)
        return r.randomSongs?.song ?? []
    }

    // MARK: - Similar / top songs
    /// Songs similar to a song (or an artist, given an artist id). Servers
    /// work this out from external metadata (e.g. Last.fm), so it can be empty.
    public func getSimilarSongs(id: String, count: Int = 50, server srv: Server? = nil) async throws -> [Song] {
        let r = try await fetch(endpoint: "getSimilarSongs2.view",
                                params: [URLQueryItem(name: "id", value: id),
                                         URLQueryItem(name: "count", value: "\(count)")], server: srv)
        return r.similarSongs2?.song ?? []
    }

    /// An artist's most popular songs, by artist name (the parameter every
    /// server supports). Often short or empty without external metadata.
    public func getTopSongs(artist: String, count: Int = 50, server srv: Server? = nil) async throws -> [Song] {
        let r = try await fetch(endpoint: "getTopSongs.view",
                                params: [URLQueryItem(name: "artist", value: artist),
                                         URLQueryItem(name: "count", value: "\(count)")], server: srv)
        return r.topSongs?.song ?? []
    }

    /// Artists the server considers similar (can be empty).
    public func getSimilarArtists(artistId: String, count: Int = 10, server srv: Server? = nil) async throws -> [Artist] {
        let r = try await fetch(endpoint: "getArtistInfo2.view",
                                params: [URLQueryItem(name: "id", value: artistId),
                                         URLQueryItem(name: "count", value: "\(count)")], server: srv)
        return r.artistInfo2?.similarArtist ?? []
    }
}

// MARK: - Errors
public enum SubsonicError: LocalizedError, Sendable {
    case invalidURL
    case httpError(Int)
    case serverError(code: Int?, message: String)
    case missingData
    case insecureConnectionBlocked

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid server URL"
        case .httpError(404):
            return "No Subsonic server was found at this address (HTTP 404). Check the URL, including any path such as /navidrome."
        case .httpError(let code): return "HTTP error \(code)"
        case .serverError(let code, let msg):
            return Self.description(forCode: code) ?? "Server error: \(msg)"
        case .missingData: return "Missing data in response"
        case .insecureConnectionBlocked:
            return "Apple TV blocked this unencrypted (http://) connection. Use https://, or the server’s local IP address."
        }
    }

    /// Plain-language messages for the Subsonic error codes a user can act on.
    /// Codes not listed fall back to the server's own message.
    private static func description(forCode code: Int?) -> String? {
        switch code {
        case 40: return "Wrong username or password."
        case 41: return "This server doesn’t support token sign-in for your account (common with LDAP accounts)."
        case 44: return "The server rejected the sign-in credentials."
        case 50: return "Your account isn’t allowed to do that on this server."
        case 20: return "The server needs a newer client than this version of earsonics."
        case 30: return "The server’s Subsonic API version is too old for earsonics."
        case 70: return "The item couldn’t be found on the server. It may have been removed."
        default: return nil
        }
    }
}

// MARK: - Response Wrappers
public nonisolated struct SubsonicResponse<T: Decodable>: Decodable {
    public let subsonicResponse: T

    // The actual JSON key is "subsonic-response" (hyphen), NOT underscore.
    // convertFromSnakeCase only handles underscores, so we need explicit CodingKeys.
    public nonisolated enum CodingKeys: String, CodingKey, Sendable {
        case subsonicResponse = "subsonic-response"
    }
}

public nonisolated struct SubsonicError_: Decodable, Sendable {
    public let code: Int?
    public let message: String?
}

// A catch-all response body covering all possible fields
public nonisolated struct SubsonicResponseBody: Decodable, Sendable {
    public let status: String
    public let version: String?
    /// OpenSubsonic: the server software and its version.
    public let type: String?
    public let serverVersion: String?
    public let error: SubsonicError_?

    // Browse
    public let artists: ArtistsWrapper?
    public let artist: ArtistDetail?
    public let album: AlbumDetail?
    public let song: Song?

    // Album lists
    public let albumList2: AlbumListWrapper?

    // Playlists
    public let playlists: PlaylistsWrapper?
    public let playlist: Playlist?

    // Starred
    public let starred2: Starred2?

    // Search
    public let searchResult3: SearchResult3?

    // Lyrics
    public let lyrics: Lyrics?
    public let lyricsList: LyricsListWrapper?

    // Genres
    public let genres: GenresWrapper?
    public let songsByGenre: SongsByGenreWrapper?
    public let randomSongs: RandomSongsWrapper?

    // Similar / top songs
    public let similarSongs2: SongListWrapper?
    public let topSongs: SongListWrapper?
    public let artistInfo2: ArtistInfoWrapper?

    // Library scan
    public let scanStatus: ScanStatus?

    // Play queue
    public let playQueue: RemotePlayQueueBody?
    public let playQueueByIndex: RemotePlayQueueBody?
    public let nowPlaying: NowPlayingBody?

    // OpenSubsonic
    public let openSubsonicExtensions: [OpenSubsonicExtension]?
}

/// `getPlayQueue` / `getPlayQueueByIndex`. `changed` stays a string: its
/// nanosecond precision is parsed by `SubsonicClient.parseTimestamp`.
public nonisolated struct RemotePlayQueueBody: Decodable, Sendable {
    public let current: String?
    public let currentIndex: Int?
    public let position: Int64?
    public let changed: String?
    public let changedBy: String?
    public let entry: [Song]?
}

/// `getNowPlaying`: what each of the server's players is playing.
public nonisolated struct NowPlayingBody: Decodable, Sendable {
    public let entry: [Entry]?
    public nonisolated struct Entry: Decodable, Sendable {
        public let id: String
        public let username: String?
        public let playerName: String?
    }
}

public nonisolated struct SongListWrapper: Decodable, Sendable {
    public let song: [Song]?
}

public nonisolated struct ArtistInfoWrapper: Decodable, Sendable {
    public let similarArtist: [Artist]?
}

public nonisolated struct OpenSubsonicExtension: Decodable, Sendable {
    public let name: String
    public let versions: [Int]?
}

// MARK: - Nested response types
public nonisolated struct ArtistsWrapper: Decodable, Sendable {
    public let index: [ArtistIndex]?
    public nonisolated struct ArtistIndex: Decodable, Sendable {
        public let name: String?
        public let artist: [Artist]?
    }
}

public nonisolated struct ArtistDetail: Decodable, Sendable {
    public let id: String
    public let name: String
    public let albumCount: Int?
    public let coverArt: String?
    public var starred: Date?
    public let album: [Album]?

    public var albumList: [Album] { album ?? [] }

    // Expose as Artist model
    public var asArtist: Artist {
        Artist(id: id, name: name, albumCount: albumCount, coverArt: coverArt, starred: starred)
    }
}

public nonisolated struct AlbumDetail: Decodable, Sendable {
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
    public let song: [Song]?

    public var asAlbum: Album {
        Album(id: id, name: name, artist: artist, artistId: artistId,
              coverArt: coverArt, songCount: songCount, duration: duration,
              year: year, genre: genre, starred: starred, songs: song)
    }
}

public nonisolated struct AlbumListWrapper: Decodable, Sendable {
    public let album: [Album]?
}

public nonisolated struct PlaylistsWrapper: Decodable, Sendable {
    public let playlist: [Playlist]?
}

public nonisolated struct Starred2: Decodable, Sendable {
    public let artist: [Artist]?
    public let album: [Album]?
    public let song: [Song]?
}

public nonisolated struct SearchResult3: Decodable, Sendable {
    public let artist: [Artist]?
    public let album: [Album]?
    public let song: [Song]?
}

public nonisolated struct LyricsListWrapper: Decodable, Sendable {
    public let structuredLyrics: [StructuredLyrics]?
}

public nonisolated struct ScanStatus: Decodable, Sendable {
    public let scanning: Bool
    /// Songs in the library.
    public let count: Int?
}

public nonisolated struct GenresWrapper: Decodable, Sendable {
    public let genre: [Genre]?
}

public nonisolated struct SongsByGenreWrapper: Decodable, Sendable {
    public let song: [Song]?
}

public nonisolated struct RandomSongsWrapper: Decodable, Sendable {
    public let song: [Song]?
}

// Extend Artist for nested Decodable inside ArtistDetail
nonisolated extension Artist {
    // Already Codable
}

// Album: add songs from AlbumDetail
nonisolated extension Album {
    public init(from detail: AlbumDetail) {
        self.init(id: detail.id, name: detail.name, artist: detail.artist,
                  artistId: detail.artistId, coverArt: detail.coverArt,
                  songCount: detail.songCount, duration: detail.duration,
                  year: detail.year, genre: detail.genre, starred: detail.starred,
                  songs: detail.song)
    }
}
