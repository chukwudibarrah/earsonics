import XCTest

/// Editing the queue with the remote: hold Select on a song for Play Next,
/// Move and Remove. Paused right after starting, so silent.
final class QueueEditingUITests: RemoteTestCase {
    private var rows: XCUIElementQuery { app.buttons.matching(identifier: "queue.row") }

    /// The queue's songs in order, without their numbers. Rows read
    /// "2, Title, Artist, FLAC, 3:21"; the playing one has no number.
    private var songs: [String] {
        rows.allElementsBoundByIndex.map(\.label).map(withoutNumber)
    }

    private func withoutNumber(_ label: String) -> String {
        label.replacingOccurrences(of: "^[0-9]+, ", with: "", options: .regularExpression)
    }

    private func chooseFromMenu(_ choice: String) {
        remote.press(.select, forDuration: 1.5)
        let item = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", choice)).firstMatch
        waitFor(item, "the song's menu has no \(choice)")
        let isFocused = { self.focused.label == choice || self.focused.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", choice)).count > 0 }
        for _ in 0..<5 where !isFocused() { press(.down, pause: 0.5) }
        XCTAssertTrue(isFocused(), "couldn't reach \(choice); focused: \(focused.debugDescription)")
        press(.select, pause: 1.5)
    }

    /// Opens the queue of a newly added album with at least five songs.
    private func openQueue() async throws {
        let response = try await DemoServerAPI.call("getAlbumList2.view", [("type", "newest"), ("size", "8")])
        let albums = (response["albumList2"] as? [String: Any])?["album"] as? [[String: Any]] ?? []
        let position = try XCTUnwrap(albums.firstIndex { (5...20).contains($0["songCount"] as? Int ?? 0) },
                                     "no new album with 5 to 20 songs")
        app.launchArguments = ["-queueLaunchBehaviour", "startFresh", "-syncQueueWithServer", "NO"]
        launchToHome()
        for _ in 0..<position { press(.right, pause: 0.6) }
        startPlayingFirstHomeAlbum()
        pressPlayPause(expecting: "paused")
        for _ in 0..<8 where !miniPlayer.hasFocus { press(.up, pause: 0.6) }
        press(.select, pause: 1.5)
        let queue = app.buttons["Queue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 5), "Now Playing didn't open")
        for _ in 0..<4 where focused.frame.minY < queue.frame.minY - 20 { press(.down, pause: 0.6) }
        for _ in 0..<6 where !queue.hasFocus { press(focused.frame.minX < queue.frame.minX ? .right : .left, pause: 0.6) }
        XCTAssertTrue(queue.hasFocus, "couldn't reach Queue; focused: \(focused.debugDescription)")
        press(.select, pause: 1.5)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "the queue didn't open")
        XCTAssertGreaterThanOrEqual(songs.count, 5)
    }

    func testMovingAndRemovingSongs() async throws {
        continueAfterFailure = true   // async: a failure can't stop the test (see RemoteTestCase)
        try await openQueue()
        let start = Array(songs.prefix(5))
        guard start.count == 5 else { return }

        // Move the second song down two places.
        press(.down)
        XCTAssertEqual(withoutNumber(focused.label), start[1], "focus isn't on the second song")
        chooseFromMenu("Move")
        XCTAssertTrue(app.staticTexts["queue.hint"].label.contains("Back to cancel"), "Move didn't start")
        press(.down)
        recordEvidence(named: "Moving a song")
        press(.down)
        XCTAssertEqual(Array(songs.prefix(5)), [start[0], start[2], start[3], start[1], start[4]])
        let title = start[1].components(separatedBy: ", ")[0]
        XCTAssertTrue(focused.label.hasPrefix("Moving \(title)") && focused.label.contains(", 4 of "),
                      "VoiceOver would read “\(focused.label)”")
        press(.select)
        XCTAssertFalse(app.staticTexts["queue.hint"].label.contains("Back to cancel"), "Select didn't put it down")
        XCTAssertTrue(app.buttons["Queue"].exists || rows.firstMatch.exists, "the queue closed")

        // Up now moves focus again, not the song.
        press(.up)
        XCTAssertEqual(withoutNumber(focused.label), start[3])
        XCTAssertEqual(songs[3], start[1])

        // Move it up as far as it goes, then cancel: everything as it was.
        chooseFromMenu("Move")
        for _ in 0..<3 { press(.up, pause: 0.6) }
        XCTAssertEqual(Array(songs.prefix(4)), [start[0], start[3], start[2], start[1]], "it went above the playing song, or didn't move")
        press(.menu)
        XCTAssertTrue(rows.firstMatch.exists, "Back closed the queue instead of cancelling the move")
        XCTAssertEqual(Array(songs.prefix(4)), [start[0], start[2], start[3], start[1]])

        // Carried past the bottom of the screen, the list follows it; Back
        // brings it home.
        chooseFromMenu("Move")
        for _ in 0..<12 { press(.down, pause: 0.4) }
        try await Task.sleep(for: .seconds(1))
        let carried = rows.matching(NSPredicate(format: "label == %@", start[3])).firstMatch   // no number while moving
        XCTAssertTrue(carried.exists && app.frame.contains(carried.frame), "the song being moved went off the screen")
        recordEvidence(named: "Carried down a long queue")
        press(.menu, pause: 1.5)
        XCTAssertEqual(withoutNumber(focused.label), start[3], "focus didn't come back with the song")
        XCTAssertTrue(focused.label.hasPrefix("3, "), "it didn't go back to its place: \(focused.label)")

        // Remove it; focus goes to the song that takes its place.
        let count = songs.count
        chooseFromMenu("Remove from queue")
        XCTAssertTrue(waitUntil(timeout: 5) { self.songs.count == count - 1 || self.songs.prefix(3).last == start[1] })
        XCTAssertEqual(Array(songs.prefix(3)), [start[0], start[2], start[1]])
        XCTAssertEqual(withoutNumber(focused.label), start[1], "focus didn't go to the next song")

        // Play Next, from further down.
        press(.down)
        XCTAssertEqual(withoutNumber(focused.label), start[4])
        chooseFromMenu("Play next")
        XCTAssertEqual(Array(songs.prefix(4)), [start[0], start[4], start[2], start[1]])
        recordEvidence(named: "Queue after editing")

        // Back still closes the queue.
        press(.menu, pause: 1.5)
        XCTAssertFalse(rows.firstMatch.exists, "Back didn't close the queue")
        XCTAssertTrue(app.buttons["Queue"].exists, "Back closed Now Playing too")
    }
}
