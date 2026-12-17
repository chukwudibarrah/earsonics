import XCTest

/// The Top Shelf: after the app has run, focusing its icon on the Home
/// Screen shows the server's albums, and selecting one opens its page in the
/// app; Play plays it. Needs earsonics in the Home Screen's top row (only
/// apps there show a Top Shelf); see `focusAppIcon()`.
final class TopShelfUITests: RemoteTestCase {
    @MainActor
    func testSelectingAnAlbumOpensItsPage() throws {
        try focusFirstShelfAlbum()
        press(.select, pause: 3)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "selecting the album didn't open earsonics")
        waitFor(app.buttons["Play next"], "the album's page didn't open")
        Thread.sleep(forTimeInterval: 3)   // let the pages finish moving in
        attachScreenshot("album opened")
    }

    /// Play/Pause on a shelf album plays it, and shows Now Playing.
    @MainActor
    func testPlayPlaysTheAlbum() throws {
        try focusFirstShelfAlbum()
        press(.playPause, pause: 3)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "Play didn't open earsonics")
        waitFor(app.buttons["Close player"], "Now Playing didn't open")
        attachScreenshot("now playing")
        XCTAssertTrue(waitForMiniPlayer(containing: "playing", timeout: 30) || app.buttons["Close player"].exists,
                      "nothing is playing")
    }

    /// Runs the app (which saves what the Top Shelf shows), goes to the Home
    /// Screen and moves up from earsonics' icon onto the first album.
    private func focusFirstShelfAlbum() throws {
        launchToHome()
        Thread.sleep(forTimeInterval: 5)
        press(.home, pause: 3)
        try focusAppIcon()
        attachScreenshot("top shelf")
        press(.up, pause: 3)
        attachScreenshot("top shelf album focused")
    }

    /// Moves focus on the Home Screen to earsonics' icon. The Home Screen's
    /// icons aren't visible to UI tests (tvOS 27), so this relies on the test
    /// simulator's layout: Settings first, earsonics second. Elsewhere set
    /// EARSONICS_TOPSHELF_ICON to the icon's position (1 = first).
    private func focusAppIcon() throws {
        let position = Int(ProcessInfo.processInfo.environment["EARSONICS_TOPSHELF_ICON"] ?? "") ?? 2
        for _ in 0..<10 { press(.left, pause: 0.3) }
        for _ in 1..<position { press(.right, pause: 0.8) }
        Thread.sleep(forTimeInterval: 4)
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "/tmp/topshelf-\(name.replacingOccurrences(of: " ", with: "-")).png"))
    }
}
