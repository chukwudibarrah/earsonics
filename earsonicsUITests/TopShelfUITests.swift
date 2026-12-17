import XCTest

/// The Top Shelf: after the app has run, focusing its icon on the Home
/// Screen shows the server's albums, and selecting one opens its page in the
/// app. Needs earsonics in the Home Screen's top row (only apps there show a
/// Top Shelf); skipped otherwise.
final class TopShelfUITests: RemoteTestCase {
    private let pineBoard = XCUIApplication(bundleIdentifier: "com.apple.PineBoard")

    @MainActor
    func testSelectingAnAlbumOpensItsPage() throws {
        launchToHome()   // saves the snapshot the Top Shelf reads
        Thread.sleep(forTimeInterval: 5)
        press(.home, pause: 3)

        try focusAppIcon()
        // The shelf's items appear above the row; move up into them.
        let shelfItem = pineBoard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] ' · '")).firstMatch
        XCTAssertTrue(shelfItem.waitForExistence(timeout: 20),
                      "the Top Shelf showed no albums; screen: \(pineBoard.debugDescription)")
        attachScreenshot("top shelf")

        press(.up, pause: 2)
        let focusedItem = pineBoard.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true"))
        attachScreenshot("top shelf item focused")
        XCTAssertTrue(focusedItem.label.contains(" · "), "Up didn't reach a shelf item; focused: \(focusedItem.debugDescription)")

        press(.select, pause: 3)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "selecting the item didn't open earsonics")
        waitFor(app.buttons["Play next"], "the album's page didn't open")
        attachScreenshot("album opened")
    }

    /// Moves focus on the Home Screen to earsonics' icon, which must be in the top row.
    private func focusAppIcon() throws {
        let focused = { self.pineBoard.descendants(matching: .any).element(matching: NSPredicate(format: "hasFocus == true")) }
        // To the top row's start.
        for _ in 0..<6 { press(.up, pause: 0.4) }
        for _ in 0..<8 { press(.left, pause: 0.4) }
        for _ in 0..<8 {
            if focused().label.hasPrefix("earsonics") { break }
            press(.right, pause: 0.6)
        }
        let label = focused().label
        try XCTSkipUnless(label.hasPrefix("earsonics"),
                          "earsonics isn't in the Home Screen's top row (focus ended on “\(label)”)")
        Thread.sleep(forTimeInterval: 3)
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "/tmp/topshelf-\(name.replacingOccurrences(of: " ", with: "-")).png"))
    }
}
