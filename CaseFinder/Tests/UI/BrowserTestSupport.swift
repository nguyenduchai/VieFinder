import XCTest

extension XCUIApplication {
    /// Legacy feature scenarios explicitly choose their original one-pane setup.
    /// New Workspace defaults are exercised separately, without launch overrides.
    @MainActor func prepareLegacyBrowserLayout() {
        XCTAssertTrue(windows.firstMatch.waitForExistence(timeout: 15))
        activate()
        XCTAssertTrue(buttons["openFolderButton"].firstMatch.waitForExistence(timeout: 15))
        typeKey("1", modifierFlags: .command)
        if scrollViews["fileInspector"].firstMatch.exists {
            typeKey("i", modifierFlags: .command)
        }
        if buttons["hideShelf"].firstMatch.exists { buttons["hideShelf"].firstMatch.click() }
        // Give legacy resize scenarios their original smaller native window.
        let window = windows.firstMatch
        if window.frame.width > 1100 {
            let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -1, dy: -1))
            corner.click(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: 1000 - window.frame.width, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(buttons["openFolderButton"].firstMatch.waitForExistence(timeout: 10))
    }
}
