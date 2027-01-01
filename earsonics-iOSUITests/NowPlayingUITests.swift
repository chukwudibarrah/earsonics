import XCTest

/// The full Now Playing screen: opens from the mini player, its transport
/// works, and the queue and lyrics panels show. Plays a few seconds of audio.
final class NowPlayingUITests: XCTestCase {
    @MainActor
    func testNowPlayingScreen() throws {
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

        // Play an album.
        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(15) { play.isEnabled }, "the album's songs didn't load")
        // Open Now Playing from the mini player.
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20), "no mini player")
        let firstTitle = miniPlayer.label
        miniPlayer.tap()
        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "Now Playing didn't open")

        // Pause, then play again (the screen's own button, not the mini
        // player's behind it).
        let playPause = app.buttons["nowPlaying.playPause"]
        XCTAssertEqual(playPause.label, "Pause")
        playPause.tap()
        XCTAssertTrue(waitUntil(10) { playPause.label == "Play" }, "pause didn't work")
        playPause.tap()
        XCTAssertTrue(waitUntil(15) { playPause.label == "Pause" }, "play didn't work")

        // The queue shows what's next; Next moves on.
        app.buttons["Queue"].tap()
        XCTAssertTrue(app.staticTexts["Up Next"].waitForExistence(timeout: 5), "the queue didn't show")
        app.buttons["nowPlaying.next"].tap()
        app.buttons["Lyrics"].tap()
        XCTAssertTrue(waitUntil(15) {
            app.staticTexts["No lyrics"].exists || app.scrollViews.count > 0
        }, "the lyrics panel didn't show")

        playPause.tap()
        close.tap()
        XCTAssertTrue(waitUntil(10) { !close.exists }, "Now Playing didn't close")
        XCTAssertNotEqual(miniPlayer.label, firstTitle, "Next didn't change the song")
    }

    /// Stars in Now Playing rate the song on the server, and the queue can be
    /// saved as a playlist, which is checked there and then deleted.
    @MainActor
    func testRatingASongAndSavingTheQueue() async throws {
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        _ = try XCTUnwrap(album.waitForExistence(timeout: 20) ? album : nil, "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        _ = play.waitForExistence(timeout: 15)
        XCTAssertTrue(waitUntil(15) { play.isEnabled }, "the album's songs didn't load")
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        _ = try XCTUnwrap(miniPlayer.exists ? miniPlayer : nil, "no mini player")
        miniPlayer.tap()
        let playPause = app.buttons["nowPlaying.playPause"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 10))
        playPause.tap()   // silent from here

        // The fourth star, then the same one again to take the rating away.
        let stars = app.descendants(matching: .any)["starRating"].firstMatch
        _ = try XCTUnwrap(stars.waitForExistence(timeout: 5) ? stars : nil, "no stars in Now Playing")
        let rating = { stars.value as? String }
        for _ in 0..<2 where rating() != "No Rating" {   // someone else's, on the demo
            let count = Int(rating()?.prefix(1) ?? "") ?? 1
            stars.coordinate(withNormalizedOffset: CGVector(dx: (Double(count) - 0.5) / 5, dy: 0.5)).tap()
            _ = waitUntil(10) { rating() == "No Rating" }
        }
        let fourth = stars.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        fourth.tap()
        XCTAssertTrue(waitUntil(10) { rating() == "4 Stars" }, "it shows \(rating() ?? "nothing")")
        attach(XCUIScreen.main.screenshot(), "stars")
        fourth.tap()
        XCTAssertTrue(waitUntil(10) { rating() == "No Rating" }, "it shows \(rating() ?? "nothing")")

        // Save the queue under a name of its own.
        app.buttons["Queue"].tap()
        let save = app.buttons["Save Queue as Playlist"]
        _ = try XCTUnwrap(save.waitForExistence(timeout: 5) ? save : nil, "no Save in the queue")
        attach(XCUIScreen.main.screenshot(), "queue")
        save.tap()
        let alert = app.alerts["Save Queue as Playlist"]
        _ = try XCTUnwrap(alert.waitForExistence(timeout: 5) ? alert : nil, "it didn't ask for a name")
        let field = alert.textFields.firstMatch
        XCTAssertTrue((field.value as? String)?.hasPrefix("Queue, ") == true, "no name filled in: \(field.value ?? "")")
        let name = " test \(Int.random(in: 1000...9999))"
        field.typeText(name)
        attach(XCUIScreen.main.screenshot(), "saveQueue")
        alert.buttons["Save"].tap()

        var saved: [String: Any]?
        for _ in 0..<15 where saved == nil {
            try await Task.sleep(for: .seconds(1))
            let playlists = try await DemoServerAPI.call("getPlaylists.view")["playlists"] as? [String: Any]
            saved = (playlists?["playlist"] as? [[String: Any]])?.first { ($0["name"] as? String)?.hasSuffix(name) == true }
        }
        let playlist = try XCTUnwrap(saved, "the playlist isn't on the server")
        _ = try await DemoServerAPI.call("deletePlaylist.view", [("id", playlist["id"] as? String ?? "")])
        XCTAssertGreaterThan(playlist["songCount"] as? Int ?? 0, 1, "it was saved without its songs")
    }

    @MainActor
    private func attach(_ screenshot: XCUIScreenshot, _ name: String) {
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Up Next can be edited: swipe to remove, swipe to play next, clear.
    @MainActor
    func testEditingUpNext() throws {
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(15) { play.isEnabled })
        // The album's first four songs, from its track list ("Title, Artist,
        // 3:55"). The list only has the rows on screen (three on an iPhone,
        // below the cover), so scroll down for the rest, then back to Play.
        let tracks = app.buttons.matching(NSPredicate(format: "label MATCHES '.*, [0-9]+:[0-9]{2}$'"))
        var rows: [String] = []
        for _ in 0..<6 {
            for label in tracks.allElementsBoundByIndex.map(\.label) where !rows.contains(label) {
                rows.append(label)
            }
            if rows.count > 3 { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertGreaterThan(rows.count, 3, "an album with fewer than four songs")
        let titles = rows.prefix(4).map { $0.components(separatedBy: ", ").first ?? "" }
        // Back up to Play, clear of the navigation bar: a swipe can stop with
        // it under the bar, where XCTest still calls it hittable but a tap
        // goes to the bar.
        let navigationBar = app.navigationBars.firstMatch
        let playIsClear = { play.isHittable && play.frame.minY >= navigationBar.frame.maxY }
        for _ in 0..<8 where !playIsClear() { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(playIsClear(), "couldn't scroll back to Play; Play: \(play.frame), bar: \(navigationBar.frame)")
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20))
        miniPlayer.tap()
        app.buttons["nowPlaying.playPause"].tap()   // pause: the test needs no sound
        app.buttons["Queue"].tap()
        XCTAssertTrue(app.staticTexts["Up Next"].waitForExistence(timeout: 5))

        // Rows are labelled "Title, Artist"; only on-screen rows exist, so
        // scroll to a row before swiping it.
        let list = app.collectionViews["queueList"]
        func row(_ title: String) -> XCUIElement {
            list.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title + ", ")).firstMatch
        }
        func scrollTo(_ title: String) {
            // Slowly, both ways: a quick swipe can carry a short list (an
            // unfolded iPhone Duo's queue panel) past the row.
            let visible = { row(title).exists && row(title).isHittable }
            for _ in 0..<10 where !visible() { list.swipeUp(velocity: .slow) }
            for _ in 0..<10 where !visible() { list.swipeDown(velocity: .slow) }
        }
        func upNextOrder() -> [String] {
            list.buttons.matching(NSPredicate(format: "label CONTAINS ', '")).allElementsBoundByIndex
                .map { $0.label.components(separatedBy: ", ").first ?? "" }
        }

        // Swipe left to remove the first song in Up Next.
        XCTAssertTrue(row(titles[1]).waitForExistence(timeout: 5))
        row(titles[1]).swipeLeft()
        app.buttons["Remove"].tap()
        XCTAssertTrue(waitUntil(5) { !row(titles[1]).exists }, "the song wasn't removed")

        // Swipe right to play a later song next: it must follow the current one.
        scrollTo(titles[3])
        row(titles[3]).swipeRight()
        app.buttons["Play Next"].tap()
        for _ in 0..<6 where !row(titles[0]).exists { list.swipeDown() }
        XCTAssertTrue(waitUntil(5) { Array(upNextOrder().prefix(2)) == [titles[0], titles[3]] },
                      "Play Next didn't move the song up; order: \(upNextOrder())")

        // Clear Up Next.
        app.buttons["Clear"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Clear '")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Nothing up next"].waitForExistence(timeout: 5), "Up Next wasn't cleared")
        XCTAssertTrue(row(titles[0]).exists, "clearing removed the playing song")
    }

    /// Dragging the position thumb seeks, and the song carries on from
    /// there (the slider doesn't always report the end of a drag).
    @MainActor
    func testScrubbing() throws {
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(15) { play.isEnabled }, "the album's songs didn't load")
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20), "no mini player")
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 15), "the album's Play didn't become Pause")
        miniPlayer.tap()

        let slider = app.sliders["nowPlaying.position"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        func seconds() -> Double {
            let time = (slider.value as? String ?? "").components(separatedBy: " of ").first ?? ""
            let parts = time.split(separator: ":").compactMap { Double($0) }
            return parts.count == 2 ? parts[0] * 60 + parts[1] : -1
        }
        let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5))
        start.press(forDuration: 0.5, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                    withVelocity: 150, thenHoldForDuration: 0.3)
        let landed = seconds()
        XCTAssertGreaterThan(landed, 30, "the drag didn't move the position")
        // An uncached converted stream waits for its download to reach the
        // new position, which can take a while.
        XCTAssertTrue(waitUntil(30) { seconds() >= landed + 3 }, "the song didn't carry on from the new position")
    }

    /// With the app in the background (a locked phone, CarPlay), the next
    /// song still starts when one ends. The crossfade ran on a display link,
    /// which stops in the background: the next song started silent and the
    /// queue never moved on.
    @MainActor
    func testNextSongPlaysInTheBackground() throws {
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(15) { play.isEnabled }, "the album's songs didn't load")
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20), "no mini player")
        let firstSong = miniPlayer.label
        miniPlayer.tap()

        // Near the end of the first song, then into the background.
        let slider = app.sliders["nowPlaying.position"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        slider.adjust(toNormalizedSliderPosition: 0.96)
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 25)
        app.activate()

        app.buttons["Close"].tap()
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        XCTAssertNotEqual(miniPlayer.label, firstSong, "the next song didn't start while in the background")
        XCTAssertTrue(app.buttons["Pause"].exists, "playback stopped while in the background")
    }

    /// A queue another device saved more recently is offered when the app
    /// opens and isn't playing; Continue plays it from there.
    @MainActor
    func testContinueFromAnotherDevice() async throws {
        continueAfterFailure = true
        let saved = try await DemoServerAPI.snapshotQueue()
        let songs = try await DemoServerAPI.randomSongs(3)
        XCTAssertEqual(songs.count, 3)
        let expectedTitle = try XCTUnwrap(songs[1]["title"] as? String)
        try await DemoServerAPI.savePlayQueue(ids: songs.compactMap { $0["id"] as? String }, currentIndex: 1,
                                              positionMs: 30_000)

        let app = XCUIApplication()
        app.launchEnvironment = [
            "EARSONICS_UITEST_SERVER_URL": TestServer.details.url,
            "EARSONICS_UITEST_USERNAME": TestServer.details.username,
            "EARSONICS_UITEST_PASSWORD": TestServer.details.password,
            "EARSONICS_UITEST_CLEAR_LOCAL_QUEUE": "1",
            "EARSONICS_UITEST_CONTINUE_OFFERS": "1",
        ]
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "YES"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Not Now"].waitForExistence(timeout: 4) { springboard.buttons["Not Now"].tap() }

        let continueButton = app.buttons["continueBanner.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 20), "no offer to continue the other device's queue")
        XCTAssertTrue(app.staticTexts[expectedTitle].exists, "the offer doesn't name the song")
        continueButton.tap()
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Now playing: \(expectedTitle)")).firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20), "Continue didn't load the other device's song")
        XCTAssertTrue(waitUntil(20) { app.buttons["Pause"].exists }, "Continue didn't start playing")
        app.terminate()
        try await DemoServerAPI.restoreQueue(saved)
    }

    /// Sleep timer, end of song: when the song finishes, playback stops with
    /// the next song ready (paused), rather than carrying on.
    @MainActor
    func testSleepTimerStopsAtTheEndOfTheSong() throws {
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20), "no mini player")
        let firstSong = miniPlayer.label
        miniPlayer.tap()

        // Sleep Timer › End of Song, from the ••• menu.
        let more = app.buttons["nowPlaying.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        app.buttons["Sleep Timer"].tap()
        app.buttons["End of Song"].tap()
        let timerStatus = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'End of song'")).firstMatch
        XCTAssertTrue(timerStatus.waitForExistence(timeout: 5), "no sleep timer shown")

        let slider = app.sliders["nowPlaying.position"]
        slider.adjust(toNormalizedSliderPosition: 0.97)
        let playPause = app.buttons["nowPlaying.playPause"]
        XCTAssertTrue(waitUntil(40) { playPause.label == "Play" }, "playback didn't stop at the end of the song")
        app.buttons["Close"].tap()
        XCTAssertTrue(waitUntil(10) { miniPlayer.label != firstSong }, "the next song isn't ready")
        XCTAssertFalse(timerStatus.exists, "the sleep timer didn't clear")
    }

    /// With the tab bar minimised (scrolled down), the mini player is
    /// compact, and still has Next, not only Play/Pause. (Previous would
    /// leave too little room for the title.)
    @MainActor
    func testCompactMiniPlayerHasNext() throws {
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(15) { play.isEnabled })
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20))

        // Scroll the album down: the tab bar minimises, the mini player goes compact.
        for _ in 0..<3 { app.swipeUp(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Compact mini player"
        shot.lifetime = .keepAlways
        add(shot)

        let next = app.buttons["Next"]
        XCTAssertTrue(next.exists && next.isHittable, "no Next in the compact mini player")
        let before = miniPlayer.label
        next.tap()
        XCTAssertTrue(waitUntil(15) { miniPlayer.label != before }, "Next didn't move on; still \(before)")
        // The test needs no more sound. (The album's own Play is "Pause" too.)
        let pause = app.buttons.matching(identifier: "Pause").firstMatch
        if pause.waitForExistence(timeout: 10) { pause.tap() }
    }

    /// From Now Playing, Add to Playlist says what happened: the message
    /// shows over Now Playing (it used to be hidden behind it), and adding a
    /// song the playlist already has asks first (it never asked on iPhone,
    /// and nothing happened). Uses a playlist of its own, deleted afterwards.
    @MainActor
    func testAddToPlaylistFromNowPlayingSaysWhatHappened() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        addTeardownBlock { @MainActor in app.terminate() }
        let name = "earsonics UI test \(UUID().uuidString.prefix(6))"
        addTeardownBlock {
            // Remove the playlist from the shared demo server, whatever happened.
            let response = try? await DemoServerAPI.call("getPlaylists.view")
            let playlists = (response?["playlists"] as? [String: Any])?["playlist"] as? [[String: Any]] ?? []
            for playlist in playlists where playlist["name"] as? String == name {
                if let id = playlist["id"] as? String { _ = try? await DemoServerAPI.call("deletePlaylist.view", [("id", id)]) }
            }
        }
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(15) { play.isEnabled })
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20))
        miniPlayer.tap()
        let playPause = app.buttons["nowPlaying.playPause"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 10), "Now Playing didn't open")
        playPause.tap()   // pause: the test needs no sound

        // The menu lists every playlist (the demo has many), so an item can
        // be below the bottom until the menu is scrolled.
        let menu = app.collectionViews.containing(.button, identifier: "music.note.list").firstMatch
        func scrollMenu(to item: XCUIElement) {
            for _ in 0..<15 where !(item.exists && item.isHittable) { menu.swipeUp(velocity: .slow) }
        }

        // A new playlist with the song: the message shows over Now Playing.
        let addToPlaylist = app.buttons["Add to Playlist"].firstMatch
        XCTAssertTrue(addToPlaylist.waitForExistence(timeout: 5))
        addToPlaylist.tap()
        let newPlaylist = app.buttons["New Playlist…"]
        scrollMenu(to: newPlaylist)
        newPlaylist.tap()
        let nameField = app.alerts["New Playlist"].textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.typeText(name)
        app.alerts["New Playlist"].buttons["Create"].tap()
        // Now Playing's own banner: the app's, behind it, is in the element tree too.
        let message = app.staticTexts["nowPlaying.message"]
        XCTAssertTrue(waitUntil(10) { message.exists && message.label == "Created “\(name)”" },
                      "no message over Now Playing after creating the playlist")

        // The same song again: it asks, rather than doing nothing.
        let entry = app.buttons[name]
        for _ in 0..<3 where !(entry.exists && entry.isHittable) {
            addToPlaylist.tap()
            XCTAssertTrue(menu.waitForExistence(timeout: 5), "the playlist menu didn't open")
            scrollMenu(to: entry)
            if entry.exists && entry.isHittable { break }
            // Not there yet (the list reloads after creating): close and retry.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertTrue(entry.exists && entry.isHittable, "the new playlist isn't in the menu")
        entry.tap()
        let question = app.alerts["Already in Playlist"]
        XCTAssertTrue(question.waitForExistence(timeout: 10), "adding a song the playlist has didn't ask")
        question.buttons["Cancel"].tap()
        XCTAssertFalse(question.exists)
    }

    /// Favouriting and downloading say they worked: a song's download from
    /// its menu (start and removal), and its favourite from Now Playing
    /// (added and removed, leaving the demo account as it was).
    @MainActor
    func testQuietActionsAreConfirmed() throws {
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        XCTAssertTrue(waitUntil(15) { play.isEnabled })

        // Download the first song from its menu, then remove it.
        let track = app.buttons.matching(NSPredicate(format: "label MATCHES '.*, [0-9]+:[0-9]{2}$'")).firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 10), "no songs on the album page")
        let title = track.label.components(separatedBy: ", ").first ?? ""
        let message = app.staticTexts["message"]
        track.press(forDuration: 1.2)
        // The menu's Download, not the album's own (downloadButton).
        let download = app.buttons.matching(NSPredicate(format: "label == 'Download' AND identifier != 'downloadButton'")).firstMatch
        XCTAssertTrue(download.waitForExistence(timeout: 5), "the song's menu has no Download")
        download.tap()
        XCTAssertTrue(waitUntil(5) { message.exists && message.label == "Downloading “\(title)”" },
                      "no message after Download; message: \(message.exists ? message.label : "none")")
        track.press(forDuration: 1.2)
        let remove = app.buttons["Remove Download"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "the song's menu has no Remove Download")
        remove.tap()
        XCTAssertTrue(waitUntil(5) { message.exists && message.label == "Removed “\(title)” from Downloads" },
                      "no message after Remove Download; message: \(message.exists ? message.label : "none")")

        // Favourite from Now Playing, then undo it.
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        play.tapToPlay(showing: miniPlayer)
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20))
        miniPlayer.tap()
        let playPause = app.buttons["nowPlaying.playPause"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 10), "Now Playing didn't open")
        playPause.tap()   // pause: the test needs no sound
        // Now Playing's own heart: the album page behind it has one with the same labels.
        let heart = app.buttons["nowPlaying.favourite"].firstMatch
        let add = app.buttons.matching(NSPredicate(format: "identifier == 'nowPlaying.favourite' AND label == 'Add to Favourites'")).firstMatch
        let removeFavourite = app.buttons.matching(NSPredicate(format: "identifier == 'nowPlaying.favourite' AND label == 'Remove from Favourites'")).firstMatch
        XCTAssertTrue(heart.waitForExistence(timeout: 5), "no favourite button in Now Playing")
        let wasFavourite = removeFavourite.exists
        let nowPlayingMessage = app.staticTexts["nowPlaying.message"]
        for expected in wasFavourite ? ["Removed from Favourites", "Added to Favourites"]
                                     : ["Added to Favourites", "Removed from Favourites"] {
            (expected == "Added to Favourites" ? add : removeFavourite).tap()
            XCTAssertTrue(waitUntil(10) { nowPlayingMessage.exists && nowPlayingMessage.label == expected },
                          "expected “\(expected)”; message: \(nowPlayingMessage.exists ? nowPlayingMessage.label : "none")")
            // The next message is the same text only if the button didn't change; wait for it to.
            let next = expected == "Added to Favourites" ? removeFavourite : add
            XCTAssertTrue(next.waitForExistence(timeout: 5), "the favourite button didn't change")
        }
    }

    /// Start Radio from a song's menu: that song plays, it says so, and
    /// songs like it follow in Up Next.
    @MainActor
    func testStartRadioFromASong() throws {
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

        let album = app.buttons.matching(identifier: "albumCard").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 20), "no albums on Home")
        album.tap()
        let track = app.buttons.matching(NSPredicate(format: "label MATCHES '.*, [0-9]+:[0-9]{2}$'")).firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 15), "no songs on the album page")
        let title = track.label.components(separatedBy: ", ").first ?? ""
        track.press(forDuration: 1.2)
        app.buttons["Start Radio"].tap()

        let message = app.staticTexts["message"]
        XCTAssertTrue(waitUntil(15) { message.exists && message.label == "Radio from “\(title)”" },
                      "no Radio message; message: \(message.exists ? message.label : "none")")
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Now playing: \(title), ")).firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 20), "“\(title)” isn't playing")
        miniPlayer.tap()
        app.buttons["nowPlaying.playPause"].tap()   // pause: the test needs no sound
        app.buttons["Queue"].tap()
        XCTAssertTrue(app.staticTexts["Up Next"].waitForExistence(timeout: 5), "nothing follows the song")
        XCTAssertFalse(app.staticTexts["Nothing up next"].exists)
    }

    @MainActor
    private func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return condition()
    }
}
