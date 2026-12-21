import XCTest

/// The Home Screen widgets: after the app has run, the Recently Played
/// widget shows the server's albums, and tapping one plays it in the app.
/// Adds the widget to the simulator's Home Screen (and leaves it there, so a
/// second run finds it).
final class WidgetUITests: XCTestCase {
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    @MainActor
    func testTappingAnAlbumPlaysIt() throws {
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
        if springboard.buttons["Not Now"].waitForExistence(timeout: 4) { springboard.buttons["Not Now"].tap() }
        XCTAssertTrue(app.buttons.matching(identifier: "albumCard").firstMatch.waitForExistence(timeout: 20),
                      "no albums on Home")
        // Time to save what the widgets show.
        Thread.sleep(forTimeInterval: 5)
        XCUIDevice.shared.press(.home)

        let album = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play '")).firstMatch
        if !album.waitForExistence(timeout: 5) { try addWidget(named: "Recently Played") }
        XCTAssertTrue(album.waitForExistence(timeout: 20), "the widget shows no albums; \(dump("no-albums"))")
        attachScreenshot("widget")
        let label = album.label
        album.tap()

        // The album plays in the app, which stays where it was (in the background).
        XCTAssertTrue(waitUntil(timeout: 30) {
            self.nowPlayingTitle(in: app) != nil
        }, "tapping “\(label)” played nothing; \(dump("after-tap"))")
        attachScreenshot("after tap")
    }

    /// The Now Playing widget's Pause, Play and Next work the app's player.
    /// Starts playback from the Recently Played widget (see above).
    @MainActor
    func testNowPlayingWidgetControlsPlayback() throws {
        try testTappingAnAlbumPlaysIt()
        let app = XCUIApplication()
        XCUIDevice.shared.press(.home)

        let pause = springboard.buttons["Pause"]
        if !pause.waitForExistence(timeout: 5) { try addWidget(named: "Now Playing") }
        XCTAssertTrue(pause.waitForExistence(timeout: 20), "the widget shows nothing playing; \(dump("np-playing"))")
        let title = nowPlayingTitle(in: app)
        XCUIDevice.shared.press(.home)

        springboard.buttons["Pause"].tap()
        XCTAssertTrue(springboard.buttons["Play"].waitForExistence(timeout: 15),
                      "Pause in the widget didn't pause; \(dump("np-paused"))")
        XCTAssertTrue(waitUntil(timeout: 10) { self.isPaused(app) }, "the app is still playing")
        XCUIDevice.shared.press(.home)

        XCTAssertTrue(springboard.buttons["Play"].waitForExistence(timeout: 5))
        springboard.buttons["Play"].tap()
        XCTAssertTrue(springboard.buttons["Pause"].waitForExistence(timeout: 15),
                      "Play in the widget didn't play; \(dump("np-resumed"))")
        attachScreenshot("now playing widget")

        springboard.buttons["Next"].tap()
        XCTAssertTrue(waitUntil(timeout: 20) {
            let now = self.nowPlayingTitle(in: app)
            return now != nil && now != title
        }, "Next in the widget didn't move on from \(title ?? "nothing"); \(dump("np-next"))")
    }

    /// The widgets follow the app's Theme, not the phone's appearance:
    /// Light in the app gives a light widget, and back to Dark a dark one.
    /// (Leaves the app on Dark and Orange, its defaults.)
    @MainActor
    func testWidgetsFollowTheAppsTheme() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        addTeardownBlock { @MainActor in app.terminate() }
        app.launchEnvironment = [
            "EARSONICS_UITEST_SERVER_URL": TestServer.details.url,
            "EARSONICS_UITEST_USERNAME": TestServer.details.username,
            "EARSONICS_UITEST_PASSWORD": TestServer.details.password,
        ]
        app.launch()
        if springboard.buttons["Not Now"].waitForExistence(timeout: 4) { springboard.buttons["Not Now"].tap() }
        XCUIDevice.shared.press(.home)
        let widget = springboard.icons.matching(NSPredicate(format: "value == 'Widget' AND label BEGINSWITH 'earsonics'"))
            .firstMatch
        if !widget.waitForExistence(timeout: 5) { try addWidget(named: "Recently Played") }
        XCTAssertTrue(widget.waitForExistence(timeout: 10), "no earsonics widget; \(dump("theme-widget"))")

        try setTheme("Light", accent: "Blue", in: app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(waitUntil(timeout: 20) { self.backgroundBrightness(of: widget) > 0.8 },
                      "the widget isn't light (\(backgroundBrightness(of: widget))); \(dump("theme-light"))")
        attachScreenshot("light theme")

        try setTheme("Dark", accent: "Orange", in: app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(waitUntil(timeout: 20) { self.backgroundBrightness(of: widget) < 0.2 },
                      "the widget isn't dark (\(backgroundBrightness(of: widget))); \(dump("theme-dark"))")
        attachScreenshot("dark theme")
    }

    /// Picks the theme and highlight colour in the app's Settings.
    @MainActor private func setTheme(_ theme: String, accent: String, in app: XCUIApplication) throws {
        app.activate()
        let settings = app.tabBars.buttons["Settings"].exists ? app.tabBars.buttons["Settings"] : app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "no Settings tab")
        settings.tap()
        let segment = app.segmentedControls.buttons[theme]
        if !segment.exists {
            let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Appearance'")).firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5), "no Appearance in Settings")
            card.tap()
        }
        XCTAssertTrue(segment.waitForExistence(timeout: 5), "no \(theme) theme")
        segment.tap()
        app.buttons[accent].tap()
    }

    /// How bright the widget's background is (0 black to 1 white), from a
    /// spot at its left edge halfway down, inside its margin. (The element
    /// also covers the name under the widget, so its width gives the
    /// widget's height: the widgets used are square.)
    @MainActor private func backgroundBrightness(of widget: XCUIElement) -> CGFloat {
        let frame = widget.frame
        let screenshot = XCUIScreen.main.screenshot().image
        guard let image = screenshot.cgImage else { return -1 }
        let scale = CGFloat(image.width) / screenshot.size.width
        let x = Int((frame.minX + 8) * scale), y = Int((frame.minY + frame.width / 2) * scale)
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return (CGFloat(pixel[0]) + CGFloat(pixel[1]) + CGFloat(pixel[2])) / (3 * 255)
    }

    /// Whether the app's mini player is there and paused.
    @MainActor private func isPaused(_ app: XCUIApplication) -> Bool {
        app.activate()
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        return miniPlayer.waitForExistence(timeout: 2) && miniPlayer.buttons["Play"].exists
    }

    /// What's playing, from the app's mini player (the app is opened to
    /// read it); nil unless it's playing.
    @MainActor private func nowPlayingTitle(in app: XCUIApplication) -> String? {
        app.activate()
        let miniPlayer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Now playing:'")).firstMatch
        guard miniPlayer.waitForExistence(timeout: 2), miniPlayer.buttons["Pause"].exists else { return nil }
        return miniPlayer.label
    }

    /// Adds earsonics' widget called `name` (its first size) to the Home Screen.
    @MainActor private func addWidget(named name: String) throws {
        // Edit the Home Screen: long-press an empty spot.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 2)
        let edit = springboard.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "the Home Screen didn't go into editing; \(dump("edit"))")
        edit.tap()
        let addWidget = springboard.buttons["Add Widget"]
        XCTAssertTrue(addWidget.waitForExistence(timeout: 5), "no Add Widget; \(dump("add-widget"))")
        addWidget.tap()

        let search = springboard.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "no widget search; \(dump("search"))")
        search.tap()
        search.typeText("earsonics")
        // The search result, not the earsonics widgets already on the Home Screen.
        let result = springboard.collectionViews["add-sheet-collection-view"].cells
            .matching(NSPredicate(format: "label BEGINSWITH 'earsonics'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10), "earsonics has no widgets; \(dump("results"))")
        result.tap()
        Thread.sleep(forTimeInterval: 2)
        // The gallery shows one widget a page: swipe to the one wanted.
        let named = springboard.staticTexts[name]
        for _ in 0..<4 where !(named.exists && named.isHittable) {
            springboard.swipeLeft()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(named.exists, "no \(name) in the gallery; \(dump("gallery-\(name)"))")
        attachScreenshot("gallery")
        let add = springboard.buttons.matching(NSPredicate(format: "label ENDSWITH 'Add Widget'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no Add Widget in the gallery; \(dump("gallery"))")
        add.tap()
        Thread.sleep(forTimeInterval: 2)
        let done = springboard.buttons["Done"]
        if done.waitForExistence(timeout: 3) { done.tap() }
        Thread.sleep(forTimeInterval: 2)
    }

    /// Writes the Home Screen's elements to a file, and returns its path for a message.
    @MainActor private func dump(_ name: String) -> String {
        let path = "/tmp/widget-\(name).txt"
        try? springboard.debugDescription.write(toFile: path, atomically: true, encoding: .utf8)
        attachScreenshot(name)
        return "elements in \(path)"
    }

    @MainActor private func attachScreenshot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/widget-\(name).png"))
    }

    private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return condition()
    }
}
