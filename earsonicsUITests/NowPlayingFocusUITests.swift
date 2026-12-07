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
            // (Waits: focus can be between the two while the page scrolls.)
            press(.down, pause: 0.5)
            XCTAssertTrue(waitUntil(timeout: 3) { self.focused.exists && !self.miniPlayer.hasFocus && self.focusedSidebarTab == nil },
                          "\(tab): Down from Now Playing didn't go back into the page; focused: \(focused.debugDescription)")
        }
    }

    /// Up also reaches Now Playing from pages opened inside a tab (album,
    /// artist, genre, playlist), not only from the tabs themselves. Paused
    /// right after starting, so silent.
    func testUpReachesNowPlayingFromOpenedPages() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        startPlayingFirstHomeAlbum()          // stays on the album's page
        pressPlayPause(expecting: "paused")

        func checkUpAndDown(on page: String) {
            let start = focused.label
            for _ in 0..<8 where !miniPlayer.hasFocus { press(.up, pause: 0.6) }
            XCTAssertTrue(miniPlayer.hasFocus, "\(page): Up didn't reach Now Playing from “\(start)”; focused: \(focused.debugDescription)")
            press(.down, pause: 0.5)
            XCTAssertTrue(waitUntil(timeout: 3) { self.focused.exists && !self.miniPlayer.hasFocus && !self.sidebarHasFocus },
                          "\(page): Down from Now Playing didn't go back into the page; focused: \(focused.debugDescription)")
        }

        checkUpAndDown(on: "Home album")
        press(.menu, pause: 1.5)

        // Artists → artist → album, then back to the artist (the album first:
        // opening it needs focus where the artist page puts it).
        openFirstArtistFromArtistsTab()
        openFirstAlbumFromArtistPage()
        checkUpAndDown(on: "artist's album")
        press(.menu, pause: 1.5)
        waitFor(app.buttons["Play all"], "didn't go back to the artist page")
        checkUpAndDown(on: "artist")
        press(.menu, pause: 1.5)

        // Genres → genre.
        selectTabFromRoot("Genres")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS ' songs · '")).firstMatch
            .waitForExistence(timeout: 10), "no genre tiles")
        for _ in 0..<3 where !focused.label.contains(" songs · ") { press(.down) }
        press(.select)
        waitFor(app.buttons["Shuffle"], "the genre page didn't open")
        checkUpAndDown(on: "genre")
        press(.menu, pause: 1.5)

        // Playlists → playlist.
        selectTabFromRoot("Playlists")
        waitFor(app.buttons["New playlist"], "Playlists didn't load")
        press(.down)
        press(.select)
        waitFor(app.buttons["Rename"], "playlist page didn't open")
        checkUpAndDown(on: "playlist")
        press(.menu, pause: 1.5)

        // Favourites → album.
        selectTabFromRoot("Favourites")
        waitForFavouritesToLoad()
        press(.right)                         // Songs → Albums (selects on focus)
        press(.down)
        press(.select)
        waitFor(app.buttons["Play next"], "album page didn't open from Favourites")
        checkUpAndDown(on: "Favourites album")
        press(.menu, pause: 1.5)

        // Settings → Manage servers → a server's editor, then back to the list
        // (the editor first: opening it needs focus where the list puts it).
        selectTabFromRoot("Settings")
        press(.select)                        // "Manage servers" (focused on arrival)
        let addServer = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add server'")).firstMatch
        waitFor(addServer, "server list didn't open")
        press(.select)                        // first server row
        waitFor(app.buttons["Test connection"], "server editor didn't open")
        checkUpAndDown(on: "server editor")
        press(.menu, pause: 1.5)
        waitFor(addServer, "didn't go back to the server list")
        checkUpAndDown(on: "server list")
    }

    /// Right from the open sidebar goes into the page, not to the Now Playing
    /// pill level with the sidebar's first items (from which Down went back
    /// to the sidebar). Both when the sidebar is open at launch (tvOS 27.2)
    /// and after Menu. Plays an album and pauses it, then relaunches, so
    /// the restored queue shows the pill at launch; silent.
    func testRightFromTheSidebarGoesIntoThePage() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        startPlayingFirstHomeAlbum()
        pressPlayPause(expecting: "paused")
        Thread.sleep(forTimeInterval: 2)      // let the paused queue save
        app.terminate()

        // Relaunch: the queue is restored, paused, so the pill is there at launch.
        app.launchArguments = ["-queueLaunchBehaviour", "restorePaused", "-syncQueueWithServer", "NO"]
        app.launchEnvironment = Self.demoEnvironment
        app.launch()
        XCTAssertTrue(app.staticTexts["Keep spinning"].waitForExistence(timeout: 30),
                      "Home didn't finish loading from the demo server")
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10), "the queue wasn't restored, so no Now Playing pill")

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
