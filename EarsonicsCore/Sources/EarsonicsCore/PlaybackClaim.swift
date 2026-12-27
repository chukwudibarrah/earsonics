// EarsonicsCore/PlaybackClaim.swift
import Foundation

/// What a device was doing when it saved its queue on the server, so another
/// can work out where the song has got to, and tell when it has been taken
/// over. Subsonic has no field for this, so it travels in the saved
/// position's milliseconds, which nobody can hear. Every server keeps them,
/// and to any other app it's just a position.
public nonisolated enum QueueSaveNote: Int64, Sendable {
    /// The song was playing.
    case playing = 777
    /// Playing, and just carried on from another device, which should stop.
    case claimed = 555

    /// The position to save, in milliseconds, carrying the note.
    static func milliseconds(for position: Double, note: QueueSaveNote?) -> Int64 {
        let exact = Int64(max(position, 0) * 1000)
        if let note { return exact / 1000 * 1000 + note.rawValue }
        // Paused: not a note by accident.
        return QueueSaveNote(rawValue: exact % 1000) == nil ? exact : exact + 1
    }

    /// The note in a saved position, if one of our apps saved it.
    init?(milliseconds: Int64, savedBy client: String?) {
        guard Self.isOurs(client) else { return nil }
        self.init(rawValue: milliseconds % 1000)
    }

    /// Whether a client name is earsonics, on any device.
    static func isOurs(_ client: String?) -> Bool {
        client == "earsonics" || client?.hasPrefix("earsonics-") == true
    }
}

extension SubsonicClient.RemotePlayQueue {
    /// How long a "playing" save can be believed: a playing device saves
    /// again every minute, so after that it has stopped or lost its network.
    nonisolated static let playingSaveLifetime: TimeInterval = 75

    /// Where the song has got to by `date`: on from the saved position, if
    /// the device that saved it was playing. Never so near the end that
    /// there'd be nothing left to hear.
    public nonisolated func position(at date: Date) -> Double {
        guard note != nil, let changed, songs.indices.contains(currentIndex) else { return position }
        let elapsed = date.timeIntervalSince(changed)
        guard elapsed > 0, elapsed <= Self.playingSaveLifetime else { return position }
        let length = songs[currentIndex].duration.map(Double.init) ?? .infinity
        return max(position, min(position + elapsed, length - 5))
    }

    /// Whether another device has carried on with what this one is playing
    /// (since `playingSince`, when it last started), so this one should stop.
    nonisolated func takesOver(songID: String, playingSince: Date,
                               clientName: String = SubsonicClient.clientName) -> Bool {
        guard note == .claimed, changedBy != clientName, let changed, changed > playingSince else { return false }
        return songs.contains { $0.id == songID }
    }
}

/// Another earsonics device on the account, and what it's playing.
nonisolated struct OtherPlayer: Hashable, Sendable {
    let client: String
    let songID: String
}

/// Decides when a playing device should look at the saved queue to see
/// whether it has been taken over. The queue can be long, so it's only
/// fetched when the short "now playing" list shows another earsonics that
/// has just started a song or is on this device's own, or once a minute if
/// the server can't say.
nonisolated struct TakeoverWatch {
    /// How long after another device starts a song to keep looking: its
    /// queue is saved a moment later.
    static let lookFor: TimeInterval = 15
    private static let slowInterval: TimeInterval = 55
    /// Queues longer than this are fetched less often.
    private static let longQueue = 300

    private var firstSeen: [OtherPlayer: Date] = [:]
    private var lastFetch = Date.distantPast

    /// `others`: what the account's other earsonics devices are playing, or
    /// nil if the server doesn't say.
    mutating func shouldFetchQueue(others: Set<OtherPlayer>?, songID: String, queueLength: Int, isCostly: Bool,
                                   now: Date) -> Bool {
        let fetches = decide(others: others, songID: songID, isLong: queueLength > Self.longQueue,
                             isCostly: isCostly, now: now)
        if fetches { lastFetch = now }
        return fetches
    }

    private mutating func decide(others: Set<OtherPlayer>?, songID: String, isLong: Bool, isCostly: Bool,
                                 now: Date) -> Bool {
        let isDue = now.timeIntervalSince(lastFetch) > Self.slowInterval
        guard let others else { return !isCostly && !isLong && isDue }
        firstSeen = firstSeen.filter { others.contains($0.key) }
        for other in others where firstSeen[other] == nil { firstSeen[other] = now }
        if firstSeen.values.contains(where: { now.timeIntervalSince($0) <= Self.lookFor }) { return true }
        // On the same song, but not newly: it may be from before this device
        // took over, or the other has just taken it back. The list can't
        // tell those apart; the queue can.
        return others.contains { $0.songID == songID } && (!isLong || isDue)
    }
}
