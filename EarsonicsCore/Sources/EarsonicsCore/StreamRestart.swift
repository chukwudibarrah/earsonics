// EarsonicsCore/StreamRestart.swift
import Foundation

/// When a seek restarts a transcoded stream at the new position (Subsonic
/// `timeOffset`) instead of seeking within it.
///
/// A transcoded stream (the MP3 qualities) is converted on the fly and can
/// only be read from the start, so a seek lands only on audio that has
/// already arrived: seeking far ahead in a song that wasn't cached waited
/// for the download to get there (about 15 seconds on a home network).
/// Servers with the OpenSubsonic `transcodeOffset` extension (Navidrome)
/// can start the conversion at any point instead, so playback carries on
/// about as quickly as a new song starts. Originals support byte ranges and
/// never need this.
public nonisolated enum StreamRestart {
    /// The OpenSubsonic extension for `timeOffset` on transcoded audio.
    public static let extensionName = "transcodeOffset"

    /// Seconds of audio a seek may land past what's already playable and
    /// still be left to the player: waiting for that little is about as
    /// quick as starting the conversion again, and keeps the download that
    /// caches the song. Also the shortest offset worth a stream of its own.
    public static let margin: Double = 10

    /// How close to the end a stream may start. A server sends a stream
    /// that starts at or past the end with no audio at all.
    public static let endGuard: Double = 2

    /// Whether the server converts a song in this format (`suffix`, at
    /// `bitRate` kbps) for `quality`, rather than sending the file as it is.
    /// An MP3 already at or below the quality's bit rate is sent unchanged
    /// (Navidrome does), and an unchanged file always starts from the top,
    /// whatever `timeOffset` says. An unknown bit rate counts as converted;
    /// if the server sends the file anyway, the reply shows it (see
    /// `CachingResourceLoaderDelegate.ignoredTimeOffset`).
    public static func serverConverts(suffix: String?, bitRate: Int?, quality: StreamQuality) -> Bool {
        guard let target = quality.maxBitRate else { return false }
        guard suffix?.lowercased() == "mp3", let bitRate, bitRate > 0 else { return true }
        return bitRate > target
    }

    /// The `timeOffset` (whole seconds) for a stream that should play from
    /// `position`, or 0 to stream the whole song: near the start, that's
    /// about as quick and can be cached. A whole-second offset can start up
    /// to a second early; the player seeks the rest of the way.
    public static func offset(forPosition position: Double, duration: Double) -> Int {
        guard position.isFinite, position > margin else { return 0 }
        var seconds = position.rounded(.down)
        if duration.isFinite, duration > 0 {
            seconds = min(seconds, (duration - endGuard).rounded(.down))
        }
        return seconds > margin ? Int(seconds) : 0
    }

    /// Whether a seek to `target` (seconds into the song) should restart a
    /// transcoded stream that starts `streamStart` seconds into the song:
    /// when the target is before the stream's start, or isn't within (or
    /// `margin` past) any of the `playable` ranges, also in seconds into
    /// the song.
    public static func shouldRestart(seekingTo target: Double, streamStart: Double,
                                     playable: [ClosedRange<Double>]) -> Bool {
        if target < streamStart { return true }
        return !playable.contains { $0.lowerBound <= target && target <= $0.upperBound + margin }
    }
}
