// EarsonicsCore/ProblemReport.swift
import Foundation

/// What "Report a Problem" sends: the app and device, how the player is set,
/// and the `ProblemLog`. The user sees all of it first and sends it
/// themselves, by email. The server's address, the username, the password
/// and what's playing aren't in it.
public struct ProblemReport: Sendable {
    public static let address = "earsonics@willproseforfood.com"

    var details: [String]
    var events: [ProblemLog.Entry]

    /// As things are now. `isConnected`: whether the server answered last time.
    public static func current(isConnected: Bool, log: ProblemLog = .shared) -> ProblemReport {
        let player = AudioPlayerService.shared
        let client = SubsonicClient.shared
        let info = Bundle.main.infoDictionary ?? [:]
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let network = NetworkMonitor.shared.current

        var details = [
            "App: earsonics \(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))",
            "Device: \(model), \(systemName) \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)",
        ]
        if let server = client.server {
            let scheme = URL(string: server.baseURL)?.scheme?.lowercased() == "http" ? "http" : "https"
            details.append("Server: \(client.software(of: server) ?? "unknown"), \(scheme), "
                           + (isConnected ? "connected" : "not connected"))
        } else {
            details.append("Server: none")
        }
        details.append("Network: " + (network.isOnline ? (network.isCostly ? "mobile data or low data" : "online") : "offline"))
        details.append("Player: \(player.isPlaying ? "playing" : player.isBuffering ? "loading" : "not playing"), "
                       + "\(player.queue.count) in the queue")
        let crossfade = Int(UserDefaults.standard.double(forKey: PlaybackPreferences.crossfadeKey))
        var settings = "Settings: \(StreamQuality.current.rawValue), crossfade \(crossfade)s, "
            + "even volume \(player.normalizeVolume ? "on" : "off"), "
            + "queue sync \(PlaybackPreferences.syncQueueWithServer ? "on" : "off")"
        #if os(macOS)
        settings += ", volume \(Int(player.outputVolume * 100))%"
        #endif
        details.append(settings)
        return ProblemReport(details: details, events: log.entries)
    }

    /// The whole report, newest event first.
    public var text: String {
        let lines = events.reversed().map { event in
            event.date.formatted(Self.dateFormat) + "  " + event.text + (event.count > 1 ? " (×\(event.count))" : "")
        }
        return (details + ["", "Recent events:"] + (lines.isEmpty ? ["none"] : lines)).joined(separator: "\n")
    }

    /// Opens an email with the report in it, below room to say what happened.
    public var emailURL: URL {
        let body = "What went wrong?\n\n\n\n---\n" + text
        return URL(string: "mailto:\(Self.address)?subject=\(Self.encode("earsonics: problem report"))&body=\(Self.encode(body))")!
    }

    /// Without the oldest events, so that its email link is at most this
    /// long: a QR code can't hold them all.
    public func shortened(toFit maxLength: Int) -> ProblemReport {
        var report = self
        while !report.events.isEmpty, report.emailURL.absoluteString.utf8.count > maxLength { report.events.removeFirst() }
        return report
    }

    private static func encode(_ text: String) -> String {
        var allowed = CharacterSet(charactersIn: "a"..."z")
        allowed.insert(charactersIn: "A"..."Z")
        allowed.insert(charactersIn: "0"..."9")
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    /// The same everywhere, whatever the device's language.
    private static let dateFormat = Date.VerbatimFormatStyle(
        format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
        locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian))

    #if os(tvOS)
    private static let systemName = "tvOS"
    #elseif os(macOS)
    private static let systemName = "macOS"
    #else
    private static let systemName = "iOS"
    #endif

    /// The kind of device, e.g. "iPhone18,2" or "Mac16,1".
    private static var model: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated + " simulator"
        }
        #if os(macOS)
        let key = "hw.model"
        #else
        let key = "hw.machine"
        #endif
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(key, &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
