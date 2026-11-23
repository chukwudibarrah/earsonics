import XCTest

/// Saving and restoring the play queue across launches, locally and through
/// the server. Runs against the demo server; the demo account's shared queue
/// is put back after each test.
final class QueuePersistenceUITests: RemoteTestCase {

    private var savedDemoQueue: DemoServerAPI.SavedQueue?

    override func setUp() async throws {
        try await super.setUp()
        savedDemoQueue = try await DemoServerAPI.snapshotQueue()
    }

    override func tearDown() async throws {
        // Close the app first, so it can't save over the restored queue.
        app?.terminate()
        if let savedDemoQueue { try await DemoServerAPI.restoreQueue(savedDemoQueue) }
        try await super.tearDown()
    }

    /// Sync off: the on-device copy alone brings back the queue, paused, at
    /// the same track and position; "Resume playing" brings it back playing.
    func testQueueRestoresFromTheDeviceAfterRelaunch() throws {
        let localOnly = ["-syncQueueWithServer", "NO"]
        app.launchArguments = localOnly + ["-queueLaunchBehaviour", "restorePaused"]
        launchToHome(extraEnvironment: ["EARSONICS_UITEST_CLEAR_LOCAL_QUEUE": "1"])
        startPlayingFirstHomeAlbum()
        Thread.sleep(forTimeInterval: 12)                 // play a little
        pressPlayPause(expecting: "paused")
        let title = currentTitle
        Thread.sleep(forTimeInterval: 2)                  // let the save land
        app.terminate()

        launchToHome()                                    // same arguments
        XCTAssertTrue(waitForMiniPlayer(containing: "paused", timeout: 15),
                      "the queue wasn't restored; mini player: \(miniPlayerValue)")
        XCTAssertEqual(currentTitle, title)

        // It resumes where it left off rather than from the start.
        pressPlayPause(expecting: "playing")
        let elapsed = try openNowPlayingAndReadElapsed()
        XCTAssertGreaterThanOrEqual(elapsed, 10, "playback restarted from \(elapsed)s instead of the saved position")
        app.terminate()

        app.launchArguments = localOnly + ["-queueLaunchBehaviour", "resumePlaying"]
        launchToHome()
        XCTAssertTrue(waitForMiniPlayer(containing: "playing", timeout: 30),
                      "“Resume playing” didn't resume; mini player: \(miniPlayerValue)")
        XCTAssertEqual(currentTitle, title, "resumed a different song; mini player: \(miniPlayerValue)")
    }

    /// Sync on: what's playing here is saved on the server, as earsonics, at
    /// the right song and position — what another app would pick up.
    func testQueueIsSavedToTheServer() async throws {
        continueAfterFailure = true   // see RemoteTestCase.continueAfterFailure
        app.launchArguments = ["-syncQueueWithServer", "YES"]
        launchToHome(extraEnvironment: ["EARSONICS_UITEST_CLEAR_LOCAL_QUEUE": "1"])
        startPlayingFirstHomeAlbum()
        try await Task.sleep(for: .seconds(8))
        pressPlayPause(expecting: "paused")
        let title = currentTitle
        try await Task.sleep(for: .seconds(4))

        let serverQueue = try await DemoServerAPI.playQueue()
        let queue = try XCTUnwrap(serverQueue, "no queue on the server")
        try skipIfAnotherUserChanged(queue)
        XCTAssertEqual(queue["changedBy"] as? String, "earsonics")
        let entries = queue["entry"] as? [[String: Any]] ?? []
        let index = try XCTUnwrap(queue["currentIndex"] as? Int)
        let entry = try XCTUnwrap(entries.indices.contains(index) ? entries[index] : nil,
                                  "current index \(index) is outside the saved queue")
        XCTAssertEqual(entry["title"] as? String, title)
        XCTAssertGreaterThan(entries.count, 1, "only the current song was saved, not the whole album")
        let position = queue["position"] as? Int ?? 0
        XCTAssertGreaterThanOrEqual(position, 6_000, "saved position \(position) ms is behind where playback paused")
    }

    /// A queue another app saved more recently is picked up on launch.
    func testQueueFromAnotherAppIsPickedUp() async throws {
        continueAfterFailure = true   // see RemoteTestCase.continueAfterFailure
        let songs = try await DemoServerAPI.randomSongs(3)
        XCTAssertEqual(songs.count, 3)
        let ids = songs.compactMap { $0["id"] as? String }
        let expectedTitle = try XCTUnwrap(songs[1]["title"] as? String)
        try await DemoServerAPI.savePlayQueue(ids: ids, currentIndex: 1, positionMs: 30_000)

        app.launchArguments = ["-syncQueueWithServer", "YES", "-queueLaunchBehaviour", "restorePaused"]
        launchToHome(extraEnvironment: ["EARSONICS_UITEST_CLEAR_LOCAL_QUEUE": "1"])
        XCTAssertTrue(waitForMiniPlayer(containing: "paused", timeout: 15),
                      "the other app's queue wasn't restored; mini player: \(miniPlayerValue)")
        if currentTitle != expectedTitle { try await skipIfAnotherUserChangedTheQueue() }
        XCTAssertEqual(currentTitle, expectedTitle)
    }

    /// A queue saved more recently by another device or app is offered when
    /// the app becomes active and isn't playing; Continue plays it from there.
    func testContinueFromAnotherDevice() async throws {
        continueAfterFailure = true   // see RemoteTestCase.continueAfterFailure
        let songs = try await DemoServerAPI.randomSongs(3)
        XCTAssertEqual(songs.count, 3)
        let ids = songs.compactMap { $0["id"] as? String }
        let expectedTitle = try XCTUnwrap(songs[1]["title"] as? String)
        try await DemoServerAPI.savePlayQueue(ids: ids, currentIndex: 1, positionMs: 30_000)

        // Start fresh, so the launch itself doesn't restore it: the offer must.
        app.launchArguments = ["-syncQueueWithServer", "YES", "-queueLaunchBehaviour", "startFresh"]
        launchToHome(extraEnvironment: ["EARSONICS_UITEST_CLEAR_LOCAL_QUEUE": "1",
                                        "EARSONICS_UITEST_CONTINUE_OFFERS": "1"])
        let alert = app.alerts["Continue listening?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15), "no offer to continue the other device's queue")
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", expectedTitle)).count > 0,
                      "the offer doesn't name the song")
        // Continue is the first button, so it has focus.
        press(.select)
        XCTAssertTrue(waitForMiniPlayer(containing: "playing", timeout: 30),
                      "Continue didn't start playing; mini player: \(miniPlayerValue)")
        if currentTitle != expectedTitle { try await skipIfAnotherUserChangedTheQueue() }
        XCTAssertEqual(currentTitle, expectedTitle)
    }

    /// The usual case: launching picks up the other device's queue, paused.
    /// That says nothing on its own, so the offer to carry on still shows.
    func testContinueAfterTheLaunchPicksUpAnotherDevicesQueue() async throws {
        continueAfterFailure = true   // see RemoteTestCase.continueAfterFailure
        let songs = try await DemoServerAPI.randomSongs(3)
        XCTAssertEqual(songs.count, 3)
        let expectedTitle = try XCTUnwrap(songs[1]["title"] as? String)
        try await DemoServerAPI.savePlayQueue(ids: songs.compactMap { $0["id"] as? String }, currentIndex: 1,
                                              positionMs: 30_000)

        app.launchArguments = ["-syncQueueWithServer", "YES", "-queueLaunchBehaviour", "restorePaused"]
        launchToHome(extraEnvironment: ["EARSONICS_UITEST_CLEAR_LOCAL_QUEUE": "1",
                                        "EARSONICS_UITEST_CONTINUE_OFFERS": "1"])
        let alert = app.alerts["Continue listening?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15), "no offer after the launch restored the other device's queue")
        press(.select)
        XCTAssertTrue(waitForMiniPlayer(containing: "playing", timeout: 30),
                      "Continue didn't start playing; mini player: \(miniPlayerValue)")
        if currentTitle != expectedTitle { try await skipIfAnotherUserChangedTheQueue() }
        XCTAssertEqual(currentTitle, expectedTitle)
    }

    /// Reproduces a failure seen once: a queue restored from the server, then
    /// Play pressed on that same album's page (which resumes the restored
    /// queue rather than reloading the album).
    func testPlayOnTheRestoredAlbumResumesIt() async throws {
        continueAfterFailure = true   // see RemoteTestCase.continueAfterFailure
        // Find the first "Just arrived" album and save its tracks as "another
        // app", currently on track 3, 30 s in.
        let newest = try await DemoServerAPI.call("getAlbumList2.view", [("type", "newest"), ("size", "1")])
        let albumID = try XCTUnwrap(((newest["albumList2"] as? [String: Any])?["album"] as? [[String: Any]])?.first?["id"] as? String)
        let album = try await DemoServerAPI.call("getAlbum.view", [("id", albumID)])
        let tracks = (album["album"] as? [String: Any])?["song"] as? [[String: Any]] ?? []
        XCTAssertGreaterThan(tracks.count, 3)
        let expectedTitle = try XCTUnwrap(tracks[2]["title"] as? String)
        try await DemoServerAPI.savePlayQueue(ids: tracks.compactMap { $0["id"] as? String }, currentIndex: 2, positionMs: 30_000)

        app.launchArguments = ["-syncQueueWithServer", "YES", "-queueLaunchBehaviour", "restorePaused"]
        launchToHome(extraEnvironment: ["EARSONICS_UITEST_CLEAR_LOCAL_QUEUE": "1"])
        XCTAssertTrue(waitForMiniPlayer(containing: "paused", timeout: 15),
                      "the queue wasn't restored; mini player: \(miniPlayerValue)")
        if currentTitle != expectedTitle { try await skipIfAnotherUserChangedTheQueue() }
        XCTAssertEqual(currentTitle, expectedTitle)
        startPlayingFirstHomeAlbum()
        XCTAssertEqual(currentTitle, expectedTitle, "Play reloaded the album instead of resuming the restored queue")
    }

    // MARK: - Helpers

    /// The demo account is public, and other people's apps save their queues
    /// to it too. If one did so mid-test, the result says nothing about
    /// earsonics: skip, naming the client, rather than fail.
    private func skipIfAnotherUserChangedTheQueue() async throws {
        if let queue = try await DemoServerAPI.playQueue() { try skipIfAnotherUserChanged(queue) }
    }

    private func skipIfAnotherUserChanged(_ queue: [String: Any]) throws {
        let client = queue["changedBy"] as? String ?? "?"
        if !["earsonics", "earsonics-iOS", "earsonicsUITests"].contains(client) {
            throw XCTSkip("another user of the public demo (client “\(client)”) replaced its queue mid-test")
        }
    }

    private var currentTitle: String {
        miniPlayerValue.components(separatedBy: ", ").first ?? ""
    }

    /// Moves focus up to the mini player, opens Now Playing, and reads the
    /// elapsed time (the first "m:ss" label).
    private func openNowPlayingAndReadElapsed() throws -> Int {
        // The pill sits top-right: go along the first shelf towards it first,
        // since Up from the leftmost card has nothing above it.
        for _ in 0..<5 { press(.right, pause: 0.5) }
        for _ in 0..<4 where !miniPlayer.hasFocus { press(.up, pause: 0.6) }
        XCTAssertTrue(miniPlayer.hasFocus, "couldn't reach the mini player; focused: \(focused.debugDescription)")
        press(.select, pause: 2)
        let times = app.staticTexts.matching(NSPredicate(format: "label MATCHES '^[0-9]+:[0-9]{2}$'"))
        XCTAssertTrue(times.firstMatch.waitForExistence(timeout: 5), "Now Playing didn't open")
        let parts = times.firstMatch.label.split(separator: ":").compactMap { Int($0) }
        return try XCTUnwrap(parts.count == 2 ? parts[0] * 60 + parts[1] : nil)
    }
}
