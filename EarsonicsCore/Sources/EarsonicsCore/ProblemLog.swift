// EarsonicsCore/ProblemLog.swift
import Foundation
import os

/// The last things that went wrong, for "Report a Problem". Kept on the
/// device, and only leaves it if the user sends a report.
///
/// Holds nothing private by construction, rather than by filtering: entries
/// are phrases from the code plus error *codes*. Never an error's message or
/// a server's own text, which can carry addresses, names, song titles or a
/// stream URL with its sign-in token.
public nonisolated final class ProblemLog: Sendable {
    public static let shared = ProblemLog(
        file: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "problem-log.json"))

    public struct Entry: Codable, Equatable, Sendable {
        public var date: Date
        public let text: String
        /// How many times in a row.
        public var count = 1
    }

    static let limit = 60
    private let file: URL
    private let stored: OSAllocatedUnfairLock<[Entry]>

    init(file: URL) {
        self.file = file
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) }
        stored = OSAllocatedUnfairLock(initialState: saved ?? [])
    }

    /// Oldest first, including those from before the app was last opened.
    public var entries: [Entry] { stored.withLock { $0 } }

    /// `what` is a `StaticString` so that no name or address can be put in it.
    public func note(_ what: StaticString, _ error: (any Error)? = nil, at date: Date = .now) {
        add("\(what)" + (error.map { ": " + Self.code(for: $0) } ?? ""), at: date)
    }

    /// A failure the user was told about. `action` may name a playlist or an
    /// artist ("rename “Road Trip”"), so only its verb is kept, with where in
    /// the code it happened.
    func noteFailure(_ action: String, _ error: any Error, file: String, line: Int, at date: Date = .now) {
        let verb = action.prefix { $0 != " " }
        let place = file.split(separator: "/").last ?? ""
        add("Couldn't \(verb) (\(place):\(line)): \(Self.code(for: error))", at: date)
    }

    private func add(_ text: String, at date: Date) {
        stored.withLock { entries in
            if entries.last?.text == text {
                entries[entries.count - 1].count += 1
                entries[entries.count - 1].date = date
            } else {
                entries.append(Entry(date: date, text: text))
                entries.removeFirst(max(0, entries.count - Self.limit))
            }
            try? JSONEncoder().encode(entries).write(to: file, options: .atomic)
        }
    }

    /// What kind of error, without its message.
    static func code(for error: any Error) -> String {
        switch error {
        case let error as SubsonicError:
            switch error {
            case .invalidURL: return "invalid server URL"
            case .httpError(let code): return "HTTP \(code)"
            case .serverError(let code, _): return "server error \(code.map(String.init) ?? "without a code")"
            case .missingData: return "missing data in the reply"
            case .insecureConnectionBlocked: return "unencrypted connection blocked"
            }
        case let error as DecodingError:
            // The path is made of field names from the code.
            switch error {
            case .typeMismatch(_, let context): return "unexpected type in the reply" + path(context)
            case .valueNotFound(_, let context): return "missing value in the reply" + path(context)
            case .keyNotFound(let key, let context): return "missing “\(key.stringValue)” in the reply" + path(context)
            case .dataCorrupted: return "the reply wasn't valid JSON"
            @unknown default: return "unreadable reply"
            }
        default:
            let error = error as NSError
            let cause = (error.userInfo[NSUnderlyingErrorKey] as? NSError).map { " (\($0.domain) \($0.code))" } ?? ""
            return "\(error.domain) \(error.code)\(cause)"
        }
    }

    private static func path(_ context: DecodingError.Context) -> String {
        let keys = context.codingPath.filter { $0.intValue == nil }.map(\.stringValue)
        return keys.isEmpty ? "" : " at " + keys.joined(separator: ".")
    }
}
