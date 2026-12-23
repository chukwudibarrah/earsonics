import AppIntents
import AppIntentsTesting
import MediaIntents
import XCTest

/// What Siri AI does, through Apple's testing framework: asks the app's query
/// for a phrase, then has the play intent play what it found. (Speaking to
/// Siri, and how it words the phrase, needs a real device.)
@available(iOS 27.0, *)
final class SiriAIUITests: XCTestCase {
    private var definitions: IntentDefinitions!

    @MainActor
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        addTeardownBlock { @MainActor in app.terminate() }
        app.launchEnvironment = [
            "EARSONICS_UITEST_SERVER_URL": TestServer.details.url,
            "EARSONICS_UITEST_USERNAME": TestServer.details.username,
            "EARSONICS_UITEST_PASSWORD": TestServer.details.password,
            "EARSONICS_UITEST_CLEAR_LOCAL_QUEUE": "1",
        ]
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Not Now"].waitForExistence(timeout: 4) { springboard.buttons["Not Now"].tap() }
        XCTAssertTrue(app.buttons.matching(identifier: "albumCard").firstMatch.waitForExistence(timeout: 20), "no albums on Home")
        definitions = IntentDefinitions(bundleIdentifier: "com.wonderworks.earsonics.dev")
        return app
    }

    @MainActor
    private func ask(_ criteria: AudioSearch.Criteria) async throws -> DynamicPropertyPathCollection {
        try await definitions.valueQueries["SiriAudioQuery"].values(for: AudioSearch(criteria: criteria)).items
    }

    @MainActor
    func testAskingForASongPlaysIt() async throws {
        let app = launch()
        let songs = try await DemoServerAPI.randomSongs(100)
        // Plain titles, so the phrase means only one thing.
        let song = try XCTUnwrap(songs.first {
            ($0["title"] as? String ?? "").wholeMatch(of: /[A-Z][a-z]{4,}( [A-Z][a-z]{4,})?/) != nil
                && ($0["artist"] as? String ?? "").wholeMatch(of: /[A-Za-z ]{4,}/) != nil
        })
        let title = song["title"] as! String, artist = song["artist"] as! String

        let found = try await ask(.searchQuery("\(title) by \(artist)"))
        XCTAssertEqual(found.count, 1, "nothing found for \(title) by \(artist)")
        let item: (any IntentValueExpressing)? = try found[0]

        let play = definitions.intents["PlayAudioIntent"].makeIntent(
            audioEntity: item, playbackAttributes: [definitions.enums["SiriPlaybackAttribute"].makeCase("shuffle")])
        try await play.run()
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20), "nothing started playing")
        XCTAssertTrue(miniPlayer.buttons["Pause"].waitForExistence(timeout: 20), "it isn't playing")
        XCTAssertTrue(miniPlayer.label.localizedCaseInsensitiveContains(artist) || miniPlayer.label.localizedCaseInsensitiveContains(title),
                      "playing something else: \(miniPlayer.label)")
    }

    @MainActor
    func testVagueAndUnknownRequests() async throws {
        _ = launch()
        let anything = try await ask(.unspecified)
        XCTAssertEqual(anything.count, 1, "“Play earsonics” finds nothing")
        let nothing = try await ask(.searchQuery("zzqx no such record 9917"))
        XCTAssertEqual(nothing.count, 0)
    }
}
