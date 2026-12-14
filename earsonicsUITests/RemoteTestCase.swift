import XCTest

/// Shared setup and Siri Remote helpers for the UI tests. Tests run against
/// the test server (`TestServer`: your own, or the public Navidrome demo)
/// through the debug-only launch hook in `ServerStore`, so the simulator's
/// saved servers are never touched.
@MainActor
class RemoteTestCase: XCTestCase {

    var app: XCUIApplication!
    let remote = XCUIRemote.shared
    let tabOrder = ["Search", "Home", "Artists", "Genres", "Tracks", "Playlists", "Favourites", "Settings"]

    static let demoEnvironment = [
        "EARSONICS_UITEST_SERVER_URL": TestServer.details.url,
        "EARSONICS_UITEST_USERNAME": TestServer.details.username,
        "EARSONICS_UITEST_PASSWORD": TestServer.details.password,
    ]

    override func setUpWithError() throws {
        // Stop a test at its first failure. Not in `async` tests: there a
        // failure can't stop the test and it hangs until the time limit (seen
        // on 2026-11-18), so those set this back to true and use `try
        // XCTUnwrap` wherever later steps depend on an earlier check.
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// Always close the app: playback tests stream real audio, and an app
    /// left running on the test simulator keeps playing after the run.
    override func tearDownWithError() throws {
        app?.terminate()
        try super.tearDownWithError()
    }

    /// Launches against the demo server and waits for Home to load and take
    /// focus.
    func launchToHome(extraEnvironment: [String: String] = [:]) {
        app.launchEnvironment = Self.demoEnvironment.merging(extraEnvironment) { $1 }
        app.launch()
        XCTAssertTrue(app.staticTexts["Keep spinning"].waitForExistence(timeout: 30),
                      "Home didn't finish loading from the demo server")
        // Wait for focus to reach Home's content. tvOS 27.2 opens the sidebar
        // at launch, with Home highlighted, and closes it by itself after
        // about 5 s; until then Select only moves focus into Home (as in
        // Apple's apps) and Menu during the closing animation finds nothing
        // focused. Earlier tvOS kept the sidebar hidden, and Home took focus
        // as soon as its shelves appeared.
        XCTAssertTrue(waitUntil(timeout: 15) { self.focused.exists && !self.sidebarHasFocus },
                      "focus didn't reach Home's content after launch; focused: \(focused.debugDescription)")
    }

    /// Whether something in the sidebar has focus, open or not.
    var sidebarHasFocus: Bool {
        app.collectionViews["Sidebar"].descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true")).count > 0
    }

    // MARK: - Steps

    func openFirstArtistFromArtistsTab() {
        selectTabFromRoot("Artists")
        // Focus may land on the search field; move down to the list.
        for _ in 0..<10 where !focused.label.localizedCaseInsensitiveContains("album") {
            press(.down)
        }
        XCTAssertTrue(focused.label.localizedCaseInsensitiveContains("album"),
                      "couldn't reach an artist row; focused: \(focused.debugDescription)")
        press(.select)
        waitFor(app.buttons["Play all"], "artist page didn't open")
    }

    /// Favourites shows a full-screen spinner until its data arrives; pressing
    /// before then finds nothing to move to (a slow demo server made this flaky).
    func waitForFavouritesToLoad() {
        waitFor(app.buttons["Albums"], "Favourites didn't open")
        XCTAssertTrue(waitUntil(timeout: 30) { !self.app.activityIndicators["Loading favourites..."].exists },
                      "Favourites didn't finish loading")
    }

    /// On an artist page, moves down from the header buttons into the album
    /// grid and opens the first album.
    func openFirstAlbumFromArtistPage() {
        // The albums load after the buttons (slowly, from the demo server),
        // and Down does nothing until they're there.
        XCTAssertTrue(waitUntil(timeout: 20) {
            self.app.buttons.matching(NSPredicate(format: "label CONTAINS ', '")).allElementsBoundByIndex
                .contains { $0.frame.minY > 400 }
        }, "the page's albums didn't load")
        // Artist pages can list Top songs first, under their own heading,
        // with the albums under "Albums"; otherwise the albums come straight
        // after the buttons.
        // (Read each time: the page scrolls as focus moves down.)
        let albumsHeading = app.staticTexts["artist.albumsHeading"]
        let onAnAlbum = { self.focused.frame.minY > (albumsHeading.exists ? albumsHeading.frame.maxY : 400) }
        for _ in 0..<10 {
            press(.down)
            if onAnAlbum() { break }
        }
        // Never Select on the buttons or a song: that would play.
        XCTAssertTrue(onAnAlbum(), "Down didn't reach the albums; focused: \(focused.debugDescription)")
        press(.select)
        waitFor(app.buttons["Play next"], "album page didn't open from the artist page")
    }

    /// From a tab's root screen, Menu opens the sidebar (nothing to pop).
    func selectTabFromRoot(_ name: String) {
        press(.menu, pause: 0.5)
        let opened = waitUntil(timeout: 5) { self.focusedSidebarTab != nil }
        XCTAssertTrue(opened, "Menu didn't open the sidebar; focused: \(focused.debugDescription)")
        moveSidebarFocus(to: name)
        press(.select, pause: 0.5)
        // Wait for focus to land in the new tab before the next press.
        XCTAssertTrue(waitUntil(timeout: 10) { self.focused.exists && self.focusedSidebarTab == nil },
                      "focus didn't move into \(name)")
    }

    /// From a pushed page, reach the sidebar by moving LEFT — the way a user
    /// does — then pick another tab, and require the page to leave the screen.
    /// Never presses Menu here: on a pushed page Menu pops it, which would
    /// make the check pass for the wrong reason.
    func switchTabFromDetail(to name: String, detailMarker: XCUIElement,
                                     file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<6 where focusedSidebarTab == nil {
            press(.left)
        }
        guard focusedSidebarTab != nil else {
            XCTFail("couldn't reach the sidebar by moving left; focused: \(focused.debugDescription)",
                    file: file, line: line)
            return
        }
        moveSidebarFocus(to: name)
        press(.select, pause: 2)

        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                             object: detailMarker)
        let result = XCTWaiter().wait(for: [gone], timeout: 6)
        XCTAssertEqual(result, .completed,
                       "after selecting \(name) in the sidebar, the previous page is still on screen",
                       file: file, line: line)
    }

    func moveSidebarFocus(to name: String) {
        guard let target = tabOrder.firstIndex(of: name) else { return XCTFail("unknown tab \(name)") }
        for _ in 0..<tabOrder.count {
            guard let current = focusedSidebarTab, let index = tabOrder.firstIndex(of: current) else {
                return XCTFail("sidebar not focused; focused: \(focused.debugDescription)")
            }
            if index == target { return }
            press(index > target ? .up : .down, pause: 0.6)
        }
        XCTFail("couldn't move sidebar focus to \(name)")
    }

    // MARK: - Helpers

    var focused: XCUIElement {
        app.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
    }

    /// The tab name if a sidebar item has focus. Depending on the tvOS
    /// version the focused item is a cell whose button carries the tab's
    /// label (seen before 1.10) or that button itself (tvOS 26.5 simulator);
    /// either way it sits in the sidebar at the left edge, which keeps
    /// content buttons such as "Open Settings" from counting.
    var focusedSidebarTab: String? {
        let element = focused
        guard element.exists else { return nil }
        let label: String
        switch element.elementType {
        case .cell: label = element.buttons.firstMatch.label
        case .button where element.frame.minX < 200: label = element.label
        default: return nil
        }
        return tabOrder.contains(label) ? label : nil
    }

    /// Polls `condition` until it holds or `timeout` passes.
    func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return condition()
    }

    func press(_ button: XCUIRemote.Button, pause: TimeInterval = 1) {
        remote.press(button)
        Thread.sleep(forTimeInterval: pause)
    }

    func waitFor(_ element: XCUIElement, _ message: String,
                         file: StaticString = #filePath, line: UInt = #line) {
        let found = element.waitForExistence(timeout: 15)
        XCTAssertTrue(found, "\(message); focused: \(focused.debugDescription)", file: file, line: line)
    }
}

// MARK: - Playback helpers
extension RemoteTestCase {
    var miniPlayer: XCUIElement { app.buttons["miniPlayer"] }

    /// Attaches a screenshot and the element tree to the test result, kept
    /// even if the test later passes.
    func recordEvidence(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "\(name) – screen"
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "\(name) – elements"
        tree.lifetime = .keepAlways
        add(tree)
    }

    /// Opens the first "Just arrived" album and presses Play.
    func startPlayingFirstHomeAlbum() {
        press(.select)
        if !app.buttons["Play next"].waitForExistence(timeout: 15) {
            // Rare (about once per full batch, never reproduced on its own):
            // keep evidence in the result bundle, and see whether a second
            // press works (press lost) or not (focus really elsewhere).
            recordEvidence(named: "Select ignored on Home")
            press(.select)
            let secondWorked = app.buttons["Play next"].waitForExistence(timeout: 10)
            XCTFail("album page didn't open; a second Select \(secondWorked ? "did" : "didn't") open it; focused: \(focused.debugDescription)")
        }
        // Wait for the tracks before pressing Play (Play does nothing while
        // the album is still loading).
        XCTAssertTrue(waitUntil(timeout: 20) { self.app.buttons.matching(NSPredicate(format: "label CONTAINS ':'")).count > 0 },
                      "album tracks didn't load")
        XCTAssertTrue(focused.label.contains("Play"), "expected focus on Play; focused: \(focused.debugDescription)")
        press(.select)
        XCTAssertTrue(waitForMiniPlayer(containing: "playing", timeout: 30),
                      "playback didn't start; mini player: \(miniPlayerValue)")
    }

    func pressPlayPause(expecting state: String, file: StaticString = #filePath, line: UInt = #line) {
        press(.playPause, pause: 0.5)
        XCTAssertTrue(waitForMiniPlayer(containing: state, timeout: 10),
                      "after play/pause expected \(state); mini player: \(String(describing: miniPlayer.value)); focused: \(focused.debugDescription)",
                      file: file, line: line)
        // Make sure it doesn't flip back (a press handled twice would toggle
        // and immediately toggle again).
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(miniPlayerValue.hasSuffix(state),
                      "state flipped back after play/pause: \(miniPlayerValue)", file: file, line: line)
    }

    var miniPlayerValue: String { (miniPlayer.value as? String) ?? "" }

    func waitForMiniPlayer(containing state: String, timeout: TimeInterval) -> Bool {
        waitUntil(timeout: timeout) { self.miniPlayer.exists && self.miniPlayerValue.hasSuffix(state) }
    }
}
