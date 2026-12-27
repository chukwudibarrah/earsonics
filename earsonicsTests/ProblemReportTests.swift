import Foundation
import Testing
@testable import earsonics
@testable import EarsonicsCore

/// The report is emailed to the developer, so what matters most is what
/// isn't in it.
@Suite("Problem report") @MainActor
struct ProblemReportTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "problem-log-\(UUID().uuidString).json")
    private let secrets = ["music.example.com", "192.168.1.20", "anna", "hunter2", "sesame", "Road Trip", "Blue Lines"]

    @Test func nothingPrivateGetsIn() throws {
        let log = ProblemLog(file: file)
        let url = URL(string: "https://music.example.com/rest/stream.view?u=anna&t=hunter2&s=sesame")!
        let failure = NSError(domain: NSURLErrorDomain, code: -1001, userInfo: [
            NSLocalizedDescriptionKey: "anna timed out at music.example.com",
            NSURLErrorFailingURLErrorKey: url, NSURLErrorFailingURLStringErrorKey: url.absoluteString,
            NSUnderlyingErrorKey: NSError(domain: "kCFErrorDomainCFNetwork", code: -1001,
                                          userInfo: [NSLocalizedDescriptionKey: "192.168.1.20"]),
        ])
        log.note("Playback failed", failure)
        log.note("Couldn't connect to the server",
                 SubsonicError.serverError(code: 40, message: "Wrong password hunter2 for anna"))
        log.noteFailure("rename “Road Trip”", failure, file: "EarsonicsCore/LibraryStore.swift", line: 83)
        log.noteFailure("open Blue Lines", SubsonicError.httpError(502), file: "earsonics/TVNavigator.swift", line: 74)

        let report = ProblemReport(details: [], events: log.entries)
        let sent = report.text + (report.emailURL.absoluteString.removingPercentEncoding ?? "")
        let saved = try String(contentsOf: file, encoding: .utf8)
        for secret in secrets {
            #expect(!sent.contains(secret), "“\(secret)” is in the report")
            #expect(!saved.contains(secret), "“\(secret)” is in the log file")
        }
        // Still useful.
        #expect(sent.contains("Playback failed: NSURLErrorDomain -1001 (kCFErrorDomainCFNetwork -1001)"))
        #expect(sent.contains("Couldn't connect to the server: server error 40"))
        #expect(sent.contains("Couldn't rename (LibraryStore.swift:83)"))
        #expect(sent.contains("Couldn't open (TVNavigator.swift:74): HTTP 502"))
    }

    /// The active server's details never reach the report's own lines.
    @Test func theServerIsDescribedNotNamed() {
        let client = SubsonicClient.shared
        let before = client.server
        defer { client.server = before }
        client.server = Server(name: "Road Trip", url: "https://music.example.com", username: "anna", password: "hunter2")
        let text = ProblemReport.current(isConnected: false, log: ProblemLog(file: file)).text
        for secret in secrets { #expect(!text.contains(secret), "“\(secret)” is in the report") }
        #expect(text.contains("Server: unknown, https, not connected"))
        #expect(text.contains("App: earsonics "))
    }

    @Test func aBadReplyIsDescribedByItsFields() {
        struct Reply: Decodable { let songCount: Int }
        do {
            _ = try JSONDecoder().decode(Reply.self, from: Data(#"{"songCount": "anna"}"#.utf8))
            Issue.record("it decoded")
        } catch {
            #expect(ProblemLog.code(for: error) == "unexpected type in the reply at songCount")
        }
    }

    @Test func repeatsAreCountedAndTheLogStaysShort() {
        let log = ProblemLog(file: file)
        log.note("Playback failed")
        log.note("Playback failed")
        #expect(log.entries.map(\.count) == [2])
        for _ in 0..<ProblemLog.limit {
            log.note("App opened")
            log.note("Playback failed")
        }
        #expect(log.entries.count == ProblemLog.limit)
        // Still there the next time the app opens: it may have crashed.
        #expect(ProblemLog(file: file).entries.map(\.text) == log.entries.map(\.text))
    }

    @Test func aQRCodeGetsTheNewestEvents() throws {
        let events = (0..<60).map { ProblemLog.Entry(date: .now, text: "Event number \($0) & more = 100%") }
        let report = ProblemReport(details: ["App: earsonics"], events: events).shortened(toFit: 1100)
        let link = report.emailURL
        #expect(link.absoluteString.utf8.count <= 1100)
        let body = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "body" }?.value)
        #expect(body.contains("Event number 59 & more = 100%"))
        #expect(!body.contains("Event number 0 "))
        // What the screen shows is what's sent.
        #expect(body.hasSuffix(report.text))
        #expect(body.hasPrefix("What went wrong?\n"))
        #expect(link.absoluteString.hasPrefix("mailto:earsonics@willproseforfood.com?subject="))
    }
}
