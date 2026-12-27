// earsonics-iOS/NowPlaying/Handoff.swift
import Foundation
import EarsonicsCore

/// Offers what's playing to the user's other devices (Handoff): the song
/// shows in their app switcher or Dock, and opening it there carries on
/// from the same point (see `HandoffReceiver`). Apple TV doesn't take part
/// in Handoff.
@MainActor
final class HandoffPublisher: NSObject, NSUserActivityDelegate {
    static let shared = HandoffPublisher()

    private struct Playing: Equatable {
        var songID: String?
        var isPlaying: Bool
        var serverID: UUID?
        /// Whole seconds: enough to notice a seek.
        var second: Int
    }

    private var started = false
    private var activity: NSUserActivity?
    private var offered: HandoffState?
    private var pending: Task<Void, Never>?

    func start() {
        guard !started else { return }
        started = true
        let player = AudioPlayerService.shared
        Task { [weak self] in
            for await _ in Observations({
                Playing(songID: player.currentSong?.id, isPlaying: player.isPlaying || player.intendsToPlay,
                        serverID: player.server?.id, second: Int(player.currentTime))
            }) {
                self?.scheduleUpdate()
            }
        }
    }

    /// Updates once a burst of changes (a new song: its id, then its time,
    /// then playing) has settled.
    private func scheduleUpdate() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            update()
        }
    }

    private func update() {
        let player = AudioPlayerService.shared
        guard let song = player.currentSong, let server = player.server else {
            activity?.invalidate()
            activity = nil
            offered = nil
            return
        }
        let state = HandoffState(serverURL: server.url, username: server.username, songID: song.id,
                                 position: player.currentPosition,
                                 isPlaying: player.isPlaying || player.intendsToPlay, savedAt: .now)
        // Unchanged but for the time going by: the other device works that out.
        if let offered, offered.songID == state.songID, offered.isPlaying == state.isPlaying,
           offered.serverURL == state.serverURL, abs(offered.position(at: .now) - state.position) < 3 { return }
        // A new song: the other device finds it in the queue saved on the server.
        if offered?.songID != state.songID { player.scheduleQueueSave(after: .zero) }

        let activity = activity ?? NSUserActivity(activityType: HandoffState.activityType)
        activity.delegate = self
        activity.title = [song.title, song.artist].compactMap(\.self).joined(separator: " – ")
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        #if os(iOS)
        activity.isEligibleForPrediction = false
        #endif
        activity.userInfo = state.userInfo
        activity.needsSave = true
        activity.becomeCurrent()
        self.activity = activity
        offered = state
    }

    /// Another device carried on with the song, so it stops here. (Called on
    /// a background thread.)
    nonisolated func userActivityWasContinued(_ userActivity: NSUserActivity) {
        Task { @MainActor in AudioPlayerService.shared.stopForOtherDevice(named: "your other device") }
    }
}

/// Carries on with what another device handed off.
@MainActor
enum HandoffReceiver {
    static func `continue`(_ activity: NSUserActivity) {
        guard let state = HandoffState(userInfo: activity.userInfo) else { return }
        let store = AppState.shared.serverStore
        guard let server = state.server(in: store.servers) else {
            ProblemLog.shared.note("Handoff: the server isn't added here")
            let host = URL(string: state.serverURL)?.host() ?? state.serverURL
            return Messages.shared.show("Add \(host) in Settings › Servers to carry on here.")
        }
        Task {
            let player = AudioPlayerService.shared
            if store.activeServer?.id != server.id {
                store.activeServerID = server.id
                // The player follows the active server (AppState); wait for it.
                for _ in 0..<30 where player.server?.id != server.id {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                guard player.server?.id == server.id else { return }
            }
            // On a slow server nothing would seem to be happening.
            let notice = Task {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { Messages.shared.show("Carrying on from your other device…") }
            }
            defer { notice.cancel() }
            if !(await player.continueHandoff(state)) {
                ProblemLog.shared.note("Handoff: the song wasn't found on the server")
                Messages.shared.show("Couldn’t find that song on your server.")
            }
        }
    }
}
