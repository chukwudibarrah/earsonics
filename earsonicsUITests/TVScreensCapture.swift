import XCTest

/// Screenshots of the main Apple TV screens, for checking the look before
/// and after visual changes. Skipped unless asked for:
///
///     TEST_RUNNER_EARSONICS_TV_SCREENS=1 xcodebuild test … \
///         -only-testing:earsonicsUITests/TVScreensCapture
final class TVScreensCapture: RemoteTestCase {
    @MainActor
    func testCaptureScreens() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EARSONICS_TV_SCREENS"] == "1",
                          "set TEST_RUNNER_EARSONICS_TV_SCREENS=1 to capture the screens")
        continueAfterFailure = true
        // EARSONICS_TV_APPEARANCE=light (or system) captures that theme.
        if let appearance = ProcessInfo.processInfo.environment["EARSONICS_TV_APPEARANCE"] {
            app.launchArguments += ["-appearance", appearance]
        }
        launchToHome()
        capture("01-home")

        // An album, then Now Playing.
        startPlayingFirstHomeAlbum()
        Thread.sleep(forTimeInterval: 3)
        capture("02-album")
        // Now Playing, from the pill: Up from Play reaches it.
        for _ in 0..<4 where !miniPlayer.hasFocus { press(.up, pause: 0.6) }
        if miniPlayer.hasFocus {
            press(.select, pause: 3)
            capture("02b-now-playing")
            press(.menu, pause: 1)
        }
        press(.menu)

        for (index, tab) in ["Artists", "Genres", "Tracks", "Playlists", "Favourites", "Settings"].enumerated() {
            selectTabFromRoot(tab)
            Thread.sleep(forTimeInterval: 4)
            capture(String(format: "%02d-%@", index + 3, tab.lowercased()))
        }
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
