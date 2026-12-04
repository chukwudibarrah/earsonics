import XCTest

/// Up reaches the Now Playing pill from the top of every tab, wherever focus
/// is (it used to work only from items below the pill, on the right), and
/// Down goes back into the page. Paused right after starting, so silent.
final class NowPlayingFocusUITests: RemoteTestCase {
    func testUpReachesNowPlayingFromEveryTab() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        startPlayingFirstHomeAlbum()
        pressPlayPause(expecting: "paused")
        press(.menu, pause: 1.5)   // back to Home's shelves

        // Where focus lands on each tab, plus the spots reported not to work:
        // Home's third album and Tracks' Shuffle play (moves right first).
        let cases: [(tab: String, rights: Int)] = [("Home", 0), ("Home", 2), ("Artists", 0), ("Genres", 0), ("Tracks", 0),
                                                   ("Tracks", 1), ("Playlists", 0), ("Favourites", 0), ("Settings", 0)]
        for (tab, rights) in cases {
            selectTabFromRoot(tab)
            for _ in 0..<rights { press(.right, pause: 0.6) }
            let start = focused.label
            for _ in 0..<8 where !miniPlayer.hasFocus { press(.up, pause: 0.6) }
            XCTAssertTrue(miniPlayer.hasFocus, "\(tab): Up didn't reach Now Playing from “\(start)”; focused: \(focused.debugDescription)")
            // Down goes back into the page (to the nearest item below the
            // pill; SwiftUI doesn't remember where focus came from).
            press(.down, pause: 1)
            XCTAssertTrue(focused.exists && !miniPlayer.hasFocus && focusedSidebarTab == nil,
                          "\(tab): Down from Now Playing didn't go back into the page; focused: \(focused.debugDescription)")
        }
    }

    /// Right from the open sidebar goes into the page, not to the Now Playing
    /// pill level with the sidebar's first items (from which Down went back
    /// to the sidebar). Both when the sidebar is open at launch (tvOS 27.2)
    /// and after Menu. Uses the server's saved queue, so the pill shows
    /// without playing anything.
    func testRightFromTheSidebarGoesIntoThePage() {
        app.launchEnvironment = Self.demoEnvironment
        app.launch()
        XCTAssertTrue(app.staticTexts["Keep spinning"].waitForExistence(timeout: 30),
                      "Home didn't finish loading from the demo server")
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10), "no saved queue on the server, so no Now Playing pill")

        // At launch, while the sidebar is open (earlier tvOS kept it closed).
        if sidebarHasFocus {
            press(.right, pause: 0.8)
            XCTAssertTrue(focused.exists && !miniPlayer.hasFocus && !sidebarHasFocus,
                          "at launch, Right from the sidebar didn't go into the page; focused: \(focused.debugDescription)")
        }
        XCTAssertTrue(waitUntil(timeout: 15) { self.focused.exists && !self.sidebarHasFocus },
                      "focus didn't reach Home's content after launch; focused: \(focused.debugDescription)")

        // After Menu opens the sidebar.
        press(.menu, pause: 1)
        XCTAssertTrue(sidebarHasFocus, "Menu didn't open the sidebar; focused: \(focused.debugDescription)")
        press(.right, pause: 0.8)
        XCTAssertTrue(focused.exists && !miniPlayer.hasFocus && !sidebarHasFocus,
                      "after Menu, Right from the sidebar didn't go into the page; focused: \(focused.debugDescription)")

        // The pill is still reachable from the page.
        for _ in 0..<6 where !miniPlayer.hasFocus { press(.up, pause: 0.6) }
        XCTAssertTrue(miniPlayer.hasFocus, "Up didn't reach Now Playing from the page; focused: \(focused.debugDescription)")
    }
}
