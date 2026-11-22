// EarsonicsCore/LookAhead.swift
import Foundation

/// Fetches the next song into the audio cache while the current one plays,
/// and measures it, so volume normalisation has its level before it starts.
/// Without this, a song was measured only after it had fully downloaded
/// while playing, usually too late to correct it, so first plays all used
/// the same guessed level. The player then plays the cached copy, so the
/// song isn't downloaded twice.
@MainActor
final class LookAhead {
    static let shared = LookAhead()

    /// Seconds into a song before the next one is fetched, so quickly
    /// skipping through songs doesn't fetch each one.
    static let delay: Double = 10

    private var task: Task<Void, Never>?
    private var fetching: String?

    /// Whether `song` needs fetching to be measured: not when its level is
    /// already known (tags for the current mode, or measured), or when a copy
    /// is already on the device (that copy gets measured instead).
    nonisolated static func needsFetch(_ song: Song, mode: VolumeNormalisation.Mode,
                                       isMeasured: Bool, hasLocalCopy: Bool) -> Bool {
        if hasLocalCopy || isMeasured { return false }
        if song.replayGain?.trackGain != nil { return false }
        if mode == .album, song.replayGain?.albumGain != nil { return false }
        return true
    }

    /// Prepares `song` to play next. A different song replaces any fetch
    /// already running.
    func prepare(_ song: Song, server: Server) {
        let key = "\(server.id.uuidString)/\(song.id)"
        guard fetching != key else { return }

        let quality = StreamQuality.forStreaming
        let ext = AudioCache.fileExtension(quality: quality, songSuffix: song.suffix, contentType: song.contentType)
        // Already on the device: just make sure it's measured.
        if let local = DownloadStore.shared.localFile(songId: song.id, serverID: server.id)
            ?? AudioCache.cachedFileURL(for: song.id, serverID: server.id, quality: quality, fileExtension: ext) {
            LoudnessStore.shared.measureIfNeeded(fileURL: local, songId: song.id, serverID: server.id)
            return
        }
        let isMeasured = LoudnessStore.shared.measurement(songId: song.id, serverID: server.id) != nil
        guard Self.needsFetch(song, mode: .current, isMeasured: isMeasured, hasLocalCopy: false),
              let url = SubsonicClient.shared.streamURL(songId: song.id, quality: quality, server: server) else { return }

        task?.cancel()
        fetching = key
        let cachingEnabled = UserDefaults.standard.object(forKey: "audioCacheEnabled") as? Bool ?? true
        task = Task { [weak self] in
            defer { if self?.fetching == key { self?.fetching = nil } }
            guard let temp = await Self.download(url, fileExtension: ext) else { return }
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: temp)
                return
            }
            if cachingEnabled {
                await AudioCache.shared.store(tempFile: temp, songId: song.id, serverID: server.id,
                                              quality: quality, fileExtension: ext)
                if let cached = AudioCache.cachedFileURL(for: song.id, serverID: server.id, quality: quality,
                                                         fileExtension: ext) {
                    LoudnessStore.shared.measureIfNeeded(fileURL: cached, songId: song.id, serverID: server.id)
                }
            } else {
                // Caching is off: measure, then let the file go.
                LoudnessStore.shared.measureIfNeeded(fileURL: temp, songId: song.id, serverID: server.id,
                                                     deleteAfterwards: true)
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        fetching = nil
    }

    /// Downloads to a temporary file. Nil for a failure, an error status or a
    /// Subsonic error document (which arrives as XML or JSON, not audio).
    private nonisolated static func download(_ url: URL, fileExtension ext: String?) async -> URL? {
        guard let (file, response) = try? await URLSession.shared.download(from: url) else { return nil }
        let http = response as? HTTPURLResponse
        let type = http?.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        guard http?.statusCode == 200, !type.contains("xml"), !type.contains("json") else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        // The system deletes `file` once this returns: keep our own copy.
        // With the right extension, so it can be decoded for measuring.
        let kept = FileManager.default.temporaryDirectory
            .appendingPathComponent("lookahead-\(UUID().uuidString)")
            .appendingPathExtension(ext ?? "audio")
        do {
            try FileManager.default.moveItem(at: file, to: kept)
            return kept
        } catch {
            return nil
        }
    }
}
