//
//  earsonicsUITests.swift
//  earsonicsUITests
//
//  Created by MacDaddy on 02/05/2026.
//

import XCTest

/// Remote-driven navigation tests, run against the test server (`TestServer`)
/// through the debug-only launch hook in `ServerStore`, so the simulator's
/// saved servers are never touched. They need network access and a library
/// with starred albums and artists and at least one playlist.
///
/// The main check is the tab-switch bug: open a page inside a tab, switch tab
/// from the sidebar, and the new tab must actually appear — the page must not
/// stay on screen with the new tab loading behind it.
final class earsonicsUITests: RemoteTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        // No restored queue, and nothing shared with other tests through the
        // demo account's server-side queue (tests run in parallel): these
        // checks are about navigation, with no music playing.
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
    }

    // MARK: - Tab switching from detail pages
    // Search isn't covered: tvOS's full-screen keyboard doesn't respond to
    // automated remote presses in the simulator. It uses the same fix as
    // the screens below — check it by hand.

    /// Control: Home pushes through a navigation path and has always worked.
    func testHomeAlbumThenSwitchTab() {
        press(.select)                        // focus starts on the first "Just arrived" album
        waitFor(app.buttons["Play next"], "album page didn't open")
        switchTabFromDetail(to: "Artists", detailMarker: app.buttons["Play next"])
    }

    func testFavouritesAlbumThenSwitchTab() {
        selectTabFromRoot("Favourites")
        waitForFavouritesToLoad()
        press(.right)                         // Songs → Albums (selects on focus)
        press(.down)                          // into the album grid
        press(.select)
        waitFor(app.buttons["Play next"], "album page didn't open")
        switchTabFromDetail(to: "Home", detailMarker: app.buttons["Play next"])
    }

    func testFavouritesArtistThenSwitchTab() {
        selectTabFromRoot("Favourites")
        waitForFavouritesToLoad()
        press(.right); press(.right)          // Songs → Albums → Artists
        press(.down)
        press(.select)
        waitFor(app.buttons["Play all"], "artist page didn't open")
        switchTabFromDetail(to: "Home", detailMarker: app.buttons["Play all"])
    }

    /// Two levels deep through the shared artist page, in a second tab:
    /// Favourites → artist → album.
    func testFavouritesArtistAlbumThenSwitchTab() {
        selectTabFromRoot("Favourites")
        waitForFavouritesToLoad()
        press(.right); press(.right)
        press(.down)
        press(.select)
        waitFor(app.buttons["Play all"], "artist page didn't open")
        // It used to start on an album, which Top songs then pushed away,
        // leaving nothing focused.
        XCTAssertTrue(waitUntil(timeout: 5) { self.app.buttons["Play all"].hasFocus }, "the page didn't start on Play all")
        openFirstAlbumFromArtistPage()
        switchTabFromDetail(to: "Home", detailMarker: app.buttons["Play next"])
    }

    func testArtistsTabArtistThenSwitchTab() {
        openFirstArtistFromArtistsTab()
        switchTabFromDetail(to: "Home", detailMarker: app.buttons["Play all"])
    }

    /// Two levels deep: Artists → artist → album, opened from inside the
    /// artist page.
    func testArtistsTabAlbumThenSwitchTab() {
        openFirstArtistFromArtistsTab()
        openFirstAlbumFromArtistPage()
        switchTabFromDetail(to: "Home", detailMarker: app.buttons["Play next"])
    }

    /// Control after the 1.08 fix: Playlists was rebuilt on Home's pattern.
    func testPlaylistThenSwitchTab() {
        selectTabFromRoot("Playlists")
        waitFor(app.buttons["New playlist"], "Playlists didn't load")
        press(.down)                          // first playlist row
        press(.select)
        waitFor(app.buttons["Rename"], "playlist page didn't open")
        switchTabFromDetail(to: "Home", detailMarker: app.buttons["Rename"])
    }

    func testSettingsServerEditorThenSwitchTab() {
        selectTabFromRoot("Settings")
        press(.select)                        // "Manage servers" (focused on arrival)
        // Row labels combine their texts, so match by substring.
        waitFor(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add server'")).firstMatch,
                "server list didn't open")
        press(.select)                        // first server row
        waitFor(app.buttons["Test connection"], "server editor didn't open")
        switchTabFromDetail(to: "Home", detailMarker: app.buttons["Test connection"])
    }
}

/// Settings choice rows open their list, save the choice, and leave the
/// other Settings pages working. Silent: starts with an empty queue.
final class SettingsNavigationUITests: RemoteTestCase {
    func testChoosingAQualityThenOpeningManageServers() {
        // No launch argument for the quality itself: arguments override what
        // the app saves, so the new choice could never show.
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        selectTabFromRoot("Settings")

        for _ in 0..<6 where !focused.label.hasPrefix("Quality") { press(.down, pause: 0.5) }
        XCTAssertTrue(focused.label.hasPrefix("Quality"), "couldn't reach Quality; focused: \(focused.label)")

        choose("MP3 320 kbps")
        XCTAssertTrue(focused.label.contains("MP3 320 kbps"), "Quality didn't update: \(focused.label)")
        choose("Original (lossless)")   // leave the setting as it was
        XCTAssertTrue(focused.label.contains("Original (lossless)"), "Quality didn't update: \(focused.label)")

        // Other pages still open with their content.
        for _ in 0..<6 where !focused.label.contains("Manage servers") { press(.up, pause: 0.5) }
        press(.select, pause: 1.5)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add server'")).firstMatch
                        .waitForExistence(timeout: 5),
                      "Manage servers opened blank after using a choice list")
    }

    /// "Rate earsonics" shows its QR code and closes back to Settings.
    func testRateEarsonicsShowsItsQRCode() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        selectTabFromRoot("Settings")

        for _ in 0..<30 where !focused.label.hasPrefix("Rate earsonics") { press(.down, pause: 0.4) }
        XCTAssertTrue(focused.label.hasPrefix("Rate earsonics"), "couldn't reach Rate earsonics; focused: \(focused.label)")

        press(.select, pause: 1.5)
        let qr = app.images["QR code for the earsonics App Store review page"]
        XCTAssertTrue(qr.waitForExistence(timeout: 5), "the review QR code didn't appear")
        XCTAssertTrue(focused.label == "Close", "Close isn't focused in the sheet; focused: \(focused.label)")
        press(.select, pause: 1.5)
        XCTAssertTrue(waitUntil(timeout: 5) { !qr.exists }, "the sheet didn't close")
        XCTAssertTrue(focused.label.hasPrefix("Rate earsonics"), "didn't return to the row; focused: \(focused.label)")
    }

    /// "Report a problem" shows what's in the report with its QR code, and
    /// nothing of the server's address or username.
    func testReportAProblemShowsItsQRCode() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        selectTabFromRoot("Settings")

        for _ in 0..<30 where !focused.label.hasPrefix("Report a problem") { press(.down, pause: 0.4) }
        XCTAssertTrue(focused.label.hasPrefix("Report a problem"), "couldn't reach it; focused: \(focused.label)")

        press(.select, pause: 1.5)
        let qr = app.images["QR code for a problem report by email"]
        XCTAssertTrue(qr.waitForExistence(timeout: 5), "the QR code didn't appear")
        let report = app.staticTexts["problemReport"].label
        XCTAssertTrue(report.contains("App: earsonics"), "unexpected report: \(report)")
        XCTAssertTrue(report.contains("connected"), "unexpected report: \(report)")
        let host = URL(string: TestServer.details.url)?.host() ?? TestServer.details.url
        XCTAssertFalse(report.contains(host), "the server's address is in the report: \(report)")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "report"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(focused.label == "Close", "Close isn't focused in the sheet; focused: \(focused.label)")
        press(.select, pause: 1.5)
        XCTAssertTrue(waitUntil(timeout: 5) { !qr.exists }, "the sheet didn't close")
        XCTAssertTrue(focused.label.hasPrefix("Report a problem"), "didn't return to the row; focused: \(focused.label)")
    }

    /// The end of About says who, and what, makes the app.
    func testAboutSaysHowTheAppIsMade() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        selectTabFromRoot("Settings")

        let claude = app.staticTexts["Claude, Anthropic’s AI model"]
        for _ in 0..<35 where !(claude.exists && claude.isHittable) { press(.down, pause: 0.3) }
        XCTAssertTrue(claude.exists, "About doesn't say how earsonics is made")
        for _ in 0..<3 { press(.down, pause: 0.4) }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "about"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// From the focused Quality row: opens its choices, picks `name`, and
    /// waits to be back on the row.
    private func choose(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        press(.select, pause: 1.5)
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5),
                      "the Quality choices didn't open (blank page?)", file: file, line: line)
        for _ in 0..<4 where !focused.label.hasPrefix(name) { press(.down, pause: 0.5) }
        for _ in 0..<4 where !focused.label.hasPrefix(name) { press(.up, pause: 0.5) }
        XCTAssertTrue(focused.label.hasPrefix(name), "couldn't move to \(name); focused: \(focused.label)",
                      file: file, line: line)
        press(.select, pause: 1.5)
        XCTAssertTrue(waitUntil(timeout: 5) { self.focused.label.hasPrefix("Quality") },
                      "didn't return to Settings; focused: \(focused.label)", file: file, line: line)
    }
}
