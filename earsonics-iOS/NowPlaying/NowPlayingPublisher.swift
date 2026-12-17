// earsonics-iOS/NowPlaying/NowPlayingPublisher.swift
import WidgetKit
import EarsonicsCore

/// Keeps the Now Playing widget and the Play/Pause control up to date: saves
/// what's playing (see `NowPlayingSnapshot`) whenever the song, playing or
/// paused, its favourite or its place changes, then has them redrawn.
///
/// iOS rations how often an app in the background may redraw its widgets,
/// so this saves only real changes: the widget's progress bar moves by
/// itself, and a new place is saved only after a seek.
@MainActor
final class NowPlayingPublisher {
    static let shared = NowPlayingPublisher()

    /// What the widget shows, as the player has it.
    private struct State: Equatable {
        var songID: String?
        var isPlaying: Bool
        var isStarred: Bool
        /// Whole seconds: enough to notice a seek.
        var second: Int
        var serverID: UUID?
    }

    private var started = false
    private var pending: Task<Void, Never>?
    /// The cover being saved (or saved) for the current song.
    private var coverTask: (key: String, task: Task<String?, Never>)?
    /// The last snapshot saved.
    private var saved = ShelfStorage.loadNowPlaying()

    func start() {
        guard !started else { return }
        started = true
        let player = AudioPlayerService.shared
        Task { [weak self] in
            for await _ in Observations({
                State(songID: player.currentSong?.id,
                      isPlaying: player.isPlaying || player.intendsToPlay,
                      isStarred: player.currentSong.map {
                          LibraryStore.shared.isStarred(.song, id: $0.id, fetched: $0.starred)
                      } ?? false,
                      second: Int(player.currentTime),
                      serverID: AppState.shared.serverStore.activeServer?.id)
            }) {
                self?.scheduleUpdate()
            }
        }
    }

    /// Updates shortly, once a burst of changes (a new song: its id, then
    /// its time, then playing) has settled.
    private func scheduleUpdate() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await update()
        }
    }

    private func update() async {
        let player = AudioPlayerService.shared
        guard let server = AppState.shared.serverStore.activeServer else { return save(nil) }
        guard let song = player.currentSong else {
            // Nothing loaded (just started, or the queue was cleared): keep
            // showing the last song, paused, so Play there carries on with it.
            guard let saved, saved.serverID == server.id else { return save(nil) }
            return save(snapshot(of: saved, isPlaying: false))
        }

        // A cover doesn't change under the same song.
        var coverFile = saved?.songID == song.id && saved?.serverID == server.id ? saved?.coverFile : nil
        if coverFile == nil, let coverArt = song.coverArt ?? song.albumId {
            coverFile = await cover(coverArt, albumID: song.albumId, server: server).value
            // The song may have changed while the cover was fetched.
            guard player.currentSong?.id == song.id, !Task.isCancelled else { return }
        }
        let duration = player.duration > 0 ? player.duration : Double(song.duration ?? 0)
        save(NowPlayingSnapshot(
            serverID: server.id, songID: song.id, title: song.title, artist: song.artist, album: song.album,
            coverFile: coverFile, isPlaying: player.isPlaying || player.intendsToPlay,
            isStarred: LibraryStore.shared.isStarred(.song, id: song.id, fetched: song.starred),
            position: min(max(player.currentTime, 0), duration > 0 ? duration : .infinity),
            duration: duration, savedAt: .now))
    }

    /// Saves a cover for the widget, once: in a task of its own, because
    /// updates are cancelled by the next change (every second while a song
    /// plays), which would otherwise cancel a download that takes longer.
    private func cover(_ coverArt: String, albumID: String?, server: Server) -> Task<String?, Never> {
        let key = "\(server.id)-\(coverArt)"
        if let coverTask, coverTask.key == key { return coverTask.task }
        let task = Task { () -> String? in
            if let file = await ShelfPublisher.shared.saveCover(coverArt, server: server) { return file }
            // Some songs' own art won't decode (a broken tag in the file):
            // their album's, then.
            guard let albumID, albumID != coverArt else { return nil }
            return await ShelfPublisher.shared.saveCover(albumID, server: server)
        }
        coverTask = (key, task)
        return task
    }

    /// `snapshot`, paused where it had got to by now.
    private func snapshot(of snapshot: NowPlayingSnapshot, isPlaying: Bool) -> NowPlayingSnapshot {
        guard snapshot.isPlaying != isPlaying else { return snapshot }
        var position = snapshot.position
        if snapshot.isPlaying { position += Date.now.timeIntervalSince(snapshot.savedAt) }
        if snapshot.duration > 0 { position = min(position, snapshot.duration) }
        return NowPlayingSnapshot(
            serverID: snapshot.serverID, songID: snapshot.songID, title: snapshot.title,
            artist: snapshot.artist, album: snapshot.album, coverFile: snapshot.coverFile,
            isPlaying: isPlaying, isStarred: snapshot.isStarred, position: position,
            duration: snapshot.duration, savedAt: .now)
    }

    private func save(_ snapshot: NowPlayingSnapshot?) {
        switch (saved, snapshot) {
        case (nil, nil):
            return
        case let (old?, new?) where old.matches(new):
            return // The widget already shows this.
        default:
            break
        }
        do {
            try ShelfStorage.saveNowPlaying(snapshot)
        } catch {
            return
        }
        saved = snapshot
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.nowPlaying)
        ControlCenter.shared.reloadControls(ofKind: WidgetKinds.playPauseControl)
    }
}


