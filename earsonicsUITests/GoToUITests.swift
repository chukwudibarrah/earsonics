import XCTest

/// "Go to album" and "Go to artist": from Now Playing's More, and from a
/// song's menu. The page opens on the Artists tab; an
/// album opens over its artist, so Menu goes back there. Paused right after
/// starting, so silent.
final class GoToUITests: RemoteTestCase {
    private var closePlayer: XCUIElement { app.buttons["Close player"] }

    /// Up from the page to the pill, then Select: Now Playing.
    private func openNowPlaying() {
        for _ in 0..<8 where !miniPlayer.hasFocus { press(.up, pause: 0.6) }
        XCTAssertTrue(miniPlayer.hasFocus, "couldn't reach Now Playing; focused: \(focused.debugDescription)")
        press(.select, pause: 1.5)
        waitFor(closePlayer, "Now Playing didn't open")
        // Focus starts on the progress bar, as it always has.
        XCTAssertEqual(focused.label, "Playback position", "Now Playing opened with focus on “\(focused.label)”")
    }

    /// Now Playing's More, then `choice` from its list.
    private func choose(_ choice: String) {
        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), "no More in Now Playing")
        for _ in 0..<4 where focused.frame.midY < more.frame.minY { press(.down, pause: 0.6) }
        for _ in 0..<6 where !more.hasFocus { press(.right, pause: 0.6) }
        XCTAssertTrue(more.hasFocus, "couldn't reach More at \(more.frame); focused: \(focused.debugDescription)")
        press(.select, pause: 1.5)
        // In the sheet, where the item can show up as more than one element.
        let item = app.sheets.buttons.matching(NSPredicate(format: "label == %@", choice)).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "More has no \(choice)")
        for _ in 0..<4 where !item.hasFocus { press(.down, pause: 0.6) }
        XCTAssertTrue(item.hasFocus, "couldn't reach \(choice); focused: \(focused.debugDescription)")
        press(.select)
    }

    func testGoToAlbumAndArtistFromNowPlaying() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        startPlayingFirstHomeAlbum()
        pressPlayPause(expecting: "paused")
        press(.menu, pause: 1.5)   // back to Home's shelves

        // Go to album: Now Playing closes, the album opens over its artist.
        openNowPlaying()
        choose("Go to album")
        XCTAssertTrue(waitUntil(timeout: 15) { !self.closePlayer.exists }, "Now Playing didn't close")
        waitFor(app.buttons["Play next"], "the album page didn't open")
        press(.menu, pause: 1.5)
        waitFor(app.buttons["Play all"], "Menu didn't go back to the album's artist")

        // Go to artist, from the artist page itself: opens it afresh.
        openNowPlaying()
        choose("Go to artist")
        XCTAssertTrue(waitUntil(timeout: 15) { !self.closePlayer.exists }, "Now Playing didn't close")
        waitFor(app.buttons["Play all"], "the artist page didn't open")
        XCTAssertFalse(app.buttons["Play next"].exists, "the album page is still on screen")
    }

    /// More › Rate, and saving the queue as a playlist, which is checked on
    /// the server and then deleted.
    func testRatingASongAndSavingTheQueue() async throws {
        continueAfterFailure = true   // async: a failure can't stop the test (see RemoteTestCase)
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        startPlayingFirstHomeAlbum()
        pressPlayPause(expecting: "paused")
        press(.menu, pause: 1.5)
        openNowPlaying()
        choose("Rate")
        XCTAssertTrue(app.sheets.buttons["4 Stars"].firstMatch.waitForExistence(timeout: 5), "Rate didn't offer stars")
        focusChoice("4 Stars")
        recordEvidence(named: "Rate")
        press(.select, pause: 1.5)
        let shown = app.staticTexts["nowPlaying.rating"]
        XCTAssertTrue(shown.waitForExistence(timeout: 10), "the rating isn't in Now Playing")
        XCTAssertEqual(shown.label, "4 Stars")
        recordEvidence(named: "Rated")

        // More has focus still: rate it again to take the rating away.
        choose("Rate")
        XCTAssertTrue(app.sheets.buttons["Remove rating"].firstMatch.waitForExistence(timeout: 5), "no Remove rating")
        focusChoice("Remove rating")
        press(.select, pause: 1.5)
        XCTAssertTrue(waitUntil(timeout: 10) { !shown.exists }, "the rating is still there")

        let queue = app.buttons["Queue"]
        for _ in 0..<6 where !queue.hasFocus { press(.left, pause: 0.6) }
        press(.select, pause: 1.5)
        let save = app.buttons["Save as playlist"]
        _ = try XCTUnwrap(save.waitForExistence(timeout: 5) ? save : nil, "no Save in the queue")
        for _ in 0..<4 where focused.frame.minY > save.frame.maxY { press(.up, pause: 0.6) }
        for _ in 0..<4 where !save.hasFocus { press(focused.frame.minX < save.frame.minX ? .right : .left, pause: 0.6) }
        XCTAssertTrue(save.hasFocus, "couldn't reach Save; focused: \(focused.debugDescription)")
        recordEvidence(named: "Queue with Save")
        let before = try await savedQueues()
        press(.select, pause: 2)
        recordEvidence(named: "Save queue")
        press(.down, pause: 0.6)    // to Cancel, or Save beside it
        if focused.label == "Cancel" { press(.right, pause: 0.6) }
        XCTAssertEqual(focused.label, "Save", "couldn't reach Save; focused: \(focused.debugDescription)")
        press(.select, pause: 1.5)
        var new: [[String: Any]] = []
        for _ in 0..<15 where new.isEmpty {
            try await Task.sleep(for: .seconds(1))
            new = try await savedQueues().filter { playlist in
                !before.contains { $0["id"] as? String == playlist["id"] as? String }
            }
        }
        let playlist = try XCTUnwrap(new.first, "the playlist isn't on the server")
        _ = try await DemoServerAPI.call("deletePlaylist.view", [("id", playlist["id"] as? String ?? "")])
        XCTAssertGreaterThan(playlist["songCount"] as? Int ?? 0, 1, "it was saved without its songs")
    }

    /// Down a sheet to `choice`. By the focused element's label: a choice
    /// shows up as more than one element, and only one of them has focus.
    private func focusChoice(_ choice: String) {
        let isFocused = {
            self.focused.label == choice || self.focused.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", choice)).count > 0
        }
        for _ in 0..<7 where !isFocused() { press(.down, pause: 0.6) }
        XCTAssertTrue(isFocused(), "couldn't reach \(choice); focused: \(focused.debugDescription)")
    }

    /// Playlists with the name the app fills in ("Queue, 31 Dec 2026").
    private func savedQueues() async throws -> [[String: Any]] {
        let playlists = try await DemoServerAPI.call("getPlaylists.view")["playlists"] as? [String: Any]
        return (playlists?["playlist"] as? [[String: Any]] ?? []).filter { ($0["name"] as? String)?.hasPrefix("Queue, ") == true }
    }

    func testGoToArtistFromASongsMenu() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        selectTabFromRoot("Tracks")
        let play = app.buttons["Play"]
        waitFor(play, "the Tracks page didn't show Play")
        // Down from the buttons to the first song, then hold Select for its menu.
        for _ in 0..<3 where focused.frame.minY < 300 || ["Play", "Shuffle play"].contains(focused.label) {
            press(.down, pause: 0.6)
        }
        remote.press(.select, forDuration: 1.5)
        // Menu items are cells, not buttons.
        let goToArtist = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Go to artist'")).firstMatch
        waitFor(goToArtist, "the song's menu has no Go to artist")
        let focusedItem = { self.focused.label == "Go to artist" || self.focused.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Go to artist'")).count > 0 }
        for _ in 0..<12 where !focusedItem() { press(.down, pause: 0.5) }
        XCTAssertTrue(focusedItem(), "couldn't reach Go to artist; focused: \(focused.debugDescription)")
        press(.select)
        waitFor(app.buttons["Play all"], "the artist page didn't open")
    }

    /// An artist's page lists their top songs (as on iPhone and iPad) when
    /// the server has them, above the albums. Silent: nothing plays.
    func testArtistPageShowsTopSongs() async throws {
        continueAfterFailure = true   // async: a failure can't stop the test (see RemoteTestCase)
        let name = await MainActor.run { () -> String in
            app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
            launchToHome()
            // The playing song's artist: more likely to have top songs than
            // the first in the list (the demo's has none).
            startPlayingFirstHomeAlbum()
            pressPlayPause(expecting: "paused")
            press(.menu, pause: 1.5)
            openNowPlaying()
            choose("Go to artist")
            let title = app.staticTexts["artist.name"]
            XCTAssertTrue(title.waitForExistence(timeout: 10), "no artist name on the page")
            return title.label
        }
        let expected = try await DemoServerAPI.topSongTitles(artist: name)
        await MainActor.run {
            let heading = app.staticTexts["artist.topSongsHeading"]
            guard let first = expected.first else {
                XCTAssertFalse(heading.waitForExistence(timeout: 5), "Top songs showed, but the server has none for \(name)")
                return
            }
            XCTAssertTrue(heading.waitForExistence(timeout: 15), "no Top songs for \(name); the server has \(expected)")
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", first)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "Top songs doesn't start with “\(first)”")
        }
    }

    /// Start radio from Now Playing's More: the same song carries on (with
    /// songs like it after it; the picking is covered by RadioTests).
    func testStartRadioFromNowPlaying() {
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        startPlayingFirstHomeAlbum()
        let title = miniPlayerValue.components(separatedBy: ", ").first ?? ""
        pressPlayPause(expecting: "paused")
        press(.menu, pause: 1.5)
        openNowPlaying()
        choose("Start radio")
        XCTAssertTrue(waitForMiniPlayer(containing: "playing", timeout: 30) || closePlayer.exists,
                      "the radio didn't start")
        XCTAssertTrue(waitUntil(timeout: 10) { self.app.staticTexts[title].exists },
                      "“\(title)” isn't the song playing after Start radio")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Couldn’t'")).firstMatch.exists)
        press(.playPause, pause: 0.5)   // silence
    }
}
