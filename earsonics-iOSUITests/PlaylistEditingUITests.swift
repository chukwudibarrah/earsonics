import XCTest

/// Renaming, deleting and taking songs out of a playlist, checked on the
/// server. Uses a playlist of its own, deleted afterwards. Silent: nothing
/// plays.
final class PlaylistEditingUITests: XCTestCase {
    /// What the server has for the test's playlist, by id.
    private static func playlist(_ id: String) async throws -> (name: String, songIDs: [String])? {
        let response = try await DemoServerAPI.call("getPlaylist.view", [("id", id)])
        guard let playlist = response["playlist"] as? [String: Any], let name = playlist["name"] as? String else { return nil }
        return (name, (playlist["entry"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
    }

    @MainActor
    func testEditingAPlaylist() async throws {
        continueAfterFailure = true   // async: a failure can't stop the test
        // a, b, a again, c, d. Sorts first, so its card is at the top.
        let random = try await DemoServerAPI.randomSongs(12)
        var unique: [(id: String, title: String)] = []
        for song in random {
            guard let id = song["id"] as? String, let title = song["title"] as? String,
                  !unique.contains(where: { $0.id == id || $0.title == title }) else { continue }
            unique.append((id, title))
        }
        try XCTSkipIf(unique.count < 4, "the server gave too few songs")
        let (a, b, c, d) = (unique[0], unique[1], unique[2], unique[3])
        let name = "00 earsonics test \(UUID().uuidString.prefix(6))"
        let created = try await DemoServerAPI.call("createPlaylist.view",
                                                   [("name", name)] + [a, b, a, c, d].map { ("songId", $0.id) })
        let id = try XCTUnwrap((created["playlist"] as? [String: Any])?["id"] as? String, "couldn't make a playlist")
        addTeardownBlock { _ = try? await DemoServerAPI.call("deletePlaylist.view", [("id", id)]) }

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

        XCTAssertTrue(app.tab("Library").waitForExistence(timeout: 20))
        app.tab("Library").tap()
        let playlists = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlists'")).firstMatch
        XCTAssertTrue(playlists.waitForExistence(timeout: 10), "Library has no Playlists")
        playlists.tap()
        func card(_ name: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        }
        for _ in 0..<15 where !(card(name).waitForExistence(timeout: 2) && card(name).isHittable) { app.swipeUp() }

        // Rename from the card.
        card(name).press(forDuration: 1.2)
        rename(to: name + " B", in: app)
        // As soon as the app says so, not once the whole list has reloaded
        // (the demo server can take 20 seconds over that).
        let confirmation = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Renamed to'")).firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 30), "the server didn't rename it")
        XCTAssertTrue(card(name + " B").waitForExistence(timeout: 2), "the card kept its old name")
        let renamed = try await Self.playlist(id)
        XCTAssertEqual(renamed?.name, name + " B")

        // Rename again from the page.
        card(name + " B").tap()
        let more = app.navigationBars.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "the page has no More")
        XCTAssertTrue(row(a.title, in: app).waitForExistence(timeout: 40), "the playlist's songs didn't load")
        more.tap()
        rename(to: name + " C", in: app)
        XCTAssertTrue(app.navigationBars[name + " C"].waitForExistence(timeout: 30), "the page kept its old name")

        // Take out the second copy of the first song; the first stays.
        let copies = rows(a.title, in: app)
        XCTAssertEqual(copies.count, 2)
        removeFromPlaylist(copies.element(boundBy: 1), in: app)
        XCTAssertTrue(waitUntil(40) { self.rows(a.title, in: app).count == 1 }, "the song is still listed twice")
        let afterRemoval = try await Self.playlist(id)
        XCTAssertEqual(afterRemoval?.songIDs, [a.id, b.id, c.id, d.id], "the wrong song was taken out")

        // Changed elsewhere since it loaded: positions are off by one, so
        // nothing is taken out, and the page catches up.
        _ = try await DemoServerAPI.call("updatePlaylist.view", [("playlistId", id), ("songIndexToRemove", "0")])
        removeFromPlaylist(row(b.title, in: app), in: app)
        XCTAssertTrue(waitUntil(40) { !self.row(a.title, in: app).exists }, "the page didn't catch up")
        let afterChange = try await Self.playlist(id)
        XCTAssertEqual(afterChange?.songIDs, [b.id, c.id, d.id], "a song was taken out by an old position")
        attachScreenshot("Playlist page")

        // Delete: asks first, then goes back.
        more.tap()
        app.buttons["Delete Playlist"].firstMatch.tap()
        let question = app.alerts["Delete “\(name) C”?"]
        XCTAssertTrue(question.waitForExistence(timeout: 5), "deleting didn't ask")
        attachScreenshot("Delete question")
        question.buttons["Cancel"].tap()
        let afterCancel = try await Self.playlist(id)
        XCTAssertNotNil(afterCancel, "Cancel deleted it")
        more.tap()
        app.buttons["Delete Playlist"].firstMatch.tap()
        question.buttons["Delete"].tap()
        XCTAssertTrue(app.navigationBars["Playlists"].waitForExistence(timeout: 30), "the page didn't close")
        XCTAssertFalse(card(name + " C").exists, "the deleted playlist still has a card")
        let afterDelete = try await Self.playlist(id)
        XCTAssertNil(afterDelete, "it's still on the server")
    }

    // MARK: - Steps

    @MainActor
    private func rename(to name: String, in app: XCUIApplication) {
        let rename = app.buttons["Rename"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5), "no Rename in the menu")
        rename.tap()
        let alert = app.alerts["Rename Playlist"]
        let field = alert.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Rename didn't ask for a name")
        let old = field.value as? String ?? ""
        XCTAssertTrue(old.hasPrefix("00 earsonics test"), "the name isn't filled in: “\(old)”")
        // The cursor starts at the end.
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + name)
        // Typing hides the keyboard for a moment and the alert moves with it,
        // so a tap straight away can miss.
        let save = alert.buttons["Save"]
        var last = CGRect.null
        for _ in 0..<10 where save.frame != last {
            last = save.frame
            Thread.sleep(forTimeInterval: 0.7)
        }
        save.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "Save didn't close the alert")
    }

    /// Song rows read "Title, Artist, 3:21".
    @MainActor
    private func rows(_ title: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label MATCHES '.*, [0-9]+:[0-9]{2}$'", title + ", "))
    }

    @MainActor
    private func row(_ title: String, in app: XCUIApplication) -> XCUIElement { rows(title, in: app).firstMatch }

    @MainActor
    private func removeFromPlaylist(_ row: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 where !(row.isHittable && row.frame.maxY < app.frame.height - 160) { app.swipeUp(velocity: .slow) }
        row.press(forDuration: 1.2)
        let remove = app.buttons["Remove from Playlist"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "the song's menu has no Remove from Playlist")
        for _ in 0..<3 where !remove.isHittable { app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
        remove.tap()
    }

    @MainActor
    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return condition()
    }
}
