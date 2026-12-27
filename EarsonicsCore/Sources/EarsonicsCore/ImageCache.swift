// EarsonicsCore/ImageCache.swift
import Foundation
import CryptoKit

/// Shared cover-art cache. Artwork is keyed by the Subsonic cover-art id and
/// requested size — deliberately NOT by URL, because `SubsonicClient` adds a
/// fresh random auth salt to every request, which would make each URL unique
/// and defeat any URL-based (`URLCache`) caching. Caching by id+size means a
/// cover is downloaded once and then served instantly from memory, and from
/// disk across launches.
///
/// An `actor` so decoding and disk I/O happen off the main thread, and so
/// concurrent requests for the same image are coalesced into one download.
public actor ImageCache {
    public static let shared = ImageCache()

    private let memory = NSCache<NSString, PlatformImage>()
    private let directory: URL
    private var inFlight: [String: Task<PlatformImage?, Never>] = [:]

    /// Dedicated session so artwork downloads don't share a connection pool with
    /// API requests (which would let a burst of covers stall library calls, and
    /// vice-versa). We do our own on-disk caching, so URLCache is disabled.
    /// The short timeout only detects dead pooled connections; the retry in
    /// `image(for:size:)` then runs on a fresh connection with the default
    /// (60s) timeout, so a slow server still gets to deliver.
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 15
        return URLSession(configuration: cfg)
    }()

    /// Cover downloads allowed in flight at once. Servers resize artwork on
    /// request, which is CPU-heavy: Home alone asks for ~60 covers, and
    /// letting them all run at once (over HTTP/2 a per-host connection limit
    /// doesn't throttle anything — every request shares one connection)
    /// starved the server. Measured against the Navidrome demo, 30
    /// concurrent covers made API calls take 6–11s instead of <1s — stalling
    /// "Keep spinning" and occasionally leaving Favourites stuck loading —
    /// and the covers themselves finished slower (32s vs 18s at 4 at a time).
    /// Queued requests also don't start their timeout until they run, so a
    /// backlog no longer turns into timeouts and retries.
    private static let maxConcurrentDownloads = 4
    private var activeDownloads = 0
    private var downloadWaiters: [CheckedContinuation<Void, Never>] = []

    /// Cap on the on-disk artwork cache. Trimmed (oldest-used first) once per
    /// launch; disk hits refresh a file's modification date so covers in
    /// regular use survive.
    private static let diskLimitBytes: Int64 = 500 * 1_048_576
    private var didTrimDisk = false

    public init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("CoverArt", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Returns the cover art for `id` at `size`, fetching it from `url` and
    /// caching it if necessary. Cover-art ids are only unique within one
    /// server, so the cache is scoped by `serverID`. The caller builds `url`
    /// (on the main actor, where the API client lives); it's only used on a
    /// cache miss. Returns `nil` if the download fails.
    public func image(for id: String, size: Int, serverID: UUID, url: URL) async -> PlatformImage? {
        let key = "\(serverID.uuidString)-\(id)-\(size)"

        if !didTrimDisk {
            didTrimDisk = true
            // Queued behind this request rather than run inline, so the first
            // cover of the session isn't held up by a directory scan.
            Task { self.trimDisk() }
        }

        // 1. Memory
        if let cached = memory.object(forKey: key as NSString) { return cached }

        // 2. Coalesce concurrent requests for the same key
        if let existing = inFlight[key] { return await existing.value }

        let task = Task<PlatformImage?, Never> { [directory] in
            // 3. Disk
            let fileURL = directory.appendingPathComponent(Self.filename(for: key))
            if let data = try? Data(contentsOf: fileURL), let image = PlatformImage(data: data) {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: fileURL.path)
                return image
            }
            // 4. Network, throttled
            return await self.fetchFromNetwork(url, storingAt: fileURL)
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil

        if let image { memory.setObject(image, forKey: key as NSString) }
        return image
    }

    /// Downloads one cover once a download slot is free (see
    /// `maxConcurrentDownloads`). A pooled connection can be silently dead
    /// after the app idles or is suspended, so a network failure gets one
    /// retry on a brand-new single-use session — a guaranteed-fresh
    /// connection, which is what "back out and reopen" achieved by hand. The
    /// retry keeps the default 60s timeout so artwork a slow server takes a
    /// while to produce arrives late rather than never.
    private func fetchFromNetwork(_ url: URL, storingAt fileURL: URL) async -> PlatformImage? {
        await acquireDownloadSlot()
        defer { releaseDownloadSlot() }
        do {
            return try await Self.download(url, with: session, storingAt: fileURL)
        } catch let error as URLError where error.code != .cancelled {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.urlCache = nil
            let fresh = URLSession(configuration: cfg)
            defer { fresh.finishTasksAndInvalidate() }
            return try? await Self.download(url, with: fresh, storingAt: fileURL)
        } catch {
            return nil
        }
    }

    /// Waits for a free download slot. Slots are handed to waiters in request
    /// order, so covers load roughly top-to-bottom as screens request them.
    private func acquireDownloadSlot() async {
        if activeDownloads < Self.maxConcurrentDownloads {
            activeDownloads += 1
            return
        }
        // The releasing download hands its slot straight to this waiter, so
        // `activeDownloads` stays unchanged.
        await withCheckedContinuation { downloadWaiters.append($0) }
    }

    private func releaseDownloadSlot() {
        if downloadWaiters.isEmpty {
            activeDownloads -= 1
        } else {
            downloadWaiters.removeFirst().resume()
        }
    }

    /// Total size of the on-disk artwork cache, in bytes.
    public func diskUsage() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    /// Empties both the in-memory and on-disk artwork caches.
    public func clear() {
        memory.removeAllObjects()
        if let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil) {
            files.forEach { try? FileManager.default.removeItem(at: $0) }
        }
    }

    /// Deletes the least recently used covers until the disk cache is under
    /// `diskLimitBytes`.
    private func trimDisk() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys) else { return }
        var files = urls.map { url -> (url: URL, size: Int64, modified: Date) in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return (url, Int64(values?.fileSize ?? 0), values?.contentModificationDate ?? .distantPast)
        }
        var total = files.reduce(0) { $0 + $1.size }
        guard total > Self.diskLimitBytes else { return }
        files.sort { $0.modified < $1.modified }
        for file in files where total > Self.diskLimitBytes {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    /// Downloads and decodes one cover, persisting it to disk on success.
    /// Throws only for network-level failures (the caller's cue to retry on a
    /// fresh connection); an HTTP error or undecodable body returns nil.
    private static func download(_ url: URL, with session: URLSession, storingAt fileURL: URL) async throws -> PlatformImage? {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { return nil }
        guard let image = PlatformImage(data: data) else { return nil }
        try? data.write(to: fileURL, options: .atomic)
        return image
    }

    /// Stable, filesystem-safe filename derived from the cache key.
    private static func filename(for key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
