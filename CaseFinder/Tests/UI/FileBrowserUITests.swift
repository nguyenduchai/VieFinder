import AppKit
import XCTest

@MainActor
final class FileBrowserUITests: XCTestCase {
    func testFolderPickerListingDoubleClickAndBackForward() throws {
        try withFixtureApp { app, root in
            try openFolder(app: app, url: root)
            XCTAssertTrue(app.staticTexts["alpha.txt"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["Name"].firstMatch.exists)
            XCTAssertTrue(app.buttons["Size"].firstMatch.exists)
            XCTAssertTrue(app.buttons["Kind"].firstMatch.exists)
            XCTAssertTrue(app.buttons["Date Modified"].firstMatch.exists)
            app.staticTexts["Reports"].firstMatch.doubleClick()
            XCTAssertTrue(app.staticTexts["child.txt"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertEqual(app.textFields["folderPath"].value as? String, root.appendingPathComponent("Reports").path)
            app.typeKey("[", modifierFlags: .command)
            XCTAssertTrue(app.staticTexts["alpha.txt"].firstMatch.waitForExistence(timeout: 10))
            app.typeKey("]", modifierFlags: .command)
            XCTAssertTrue(app.staticTexts["child.txt"].firstMatch.waitForExistence(timeout: 10))
            let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            screenshot.name = "FileBrowser-Dark"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
    }

    func testPathNavigationEmptyFolderAndFailure() throws {
        try withFixtureApp { app, root in
            try openFolder(app: app, url: root)
            XCTAssertTrue(app.staticTexts["alpha.txt"].firstMatch.waitForExistence(timeout: 10))
            enterPath(app: app, path: root.appendingPathComponent("Empty").path)
            XCTAssertTrue(app.staticTexts["Folder is empty"].firstMatch.waitForExistence(timeout: 10))
            enterPath(app: app, path: root.appendingPathComponent("missing").path)
            XCTAssertTrue(app.staticTexts["Unable to open missing"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts["Folder is empty"].firstMatch.exists)
            app.typeKey("[", modifierFlags: .command)
            XCTAssertTrue(app.staticTexts["alpha.txt"].firstMatch.waitForExistence(timeout: 10))
        }
    }

    func testFavoriteUsesNativeFolderPanelAndCancelPreservesTheBrowser() throws {
        try withFixtureApp { app, _ in
            app.activate()
            app.buttons["favorite-Documents"].click()
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch.waitForExistence(timeout: 15))
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.textFields["folderPath"].value as? String, "")
        }
    }

    func testFileDoubleClickReachesTheDefaultApplication() throws {
        try withFixtureApp { app, root in
            let file = root.appendingPathComponent("alpha.txt")
            let applicationURL = try XCTUnwrap(NSWorkspace.shared.urlForApplication(toOpen: file))
            let identifier = try XCTUnwrap(Bundle(url: applicationURL)?.bundleIdentifier)
            let external = XCUIApplication(bundleIdentifier: identifier)
            try openFolder(app: app, url: root)
            let item = app.staticTexts["alpha.txt"].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 10))
            item.doubleClick()
            XCTAssertTrue(external.wait(for: .runningForeground, timeout: 15))
            // Do not terminate another application or touch its existing documents.
            app.activate()
        }
    }

    private func openFolder(app: XCUIApplication, url: URL) throws {
        app.activate()
        app.typeKey("o", modifierFlags: [.command, .shift])
        let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        app.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.textFields["PathTextField"].waitForExistence(timeout: 5))
        app.activate()
        let field = app.textFields["PathTextField"]
        field.click()
        field.typeKey("a", modifierFlags: .command)
        paste(url.path + "/", into: field)
        XCTAssertEqual(app.textFields["PathTextField"].value as? String, url.path + "/")
        app.typeKey(.return, modifierFlags: [])
        let pathGone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.textFields["PathTextField"])
        XCTAssertEqual(XCTWaiter.wait(for: [pathGone], timeout: 10), .completed)
        XCTAssertTrue(panel.buttons["OKButton"].waitForExistence(timeout: 5))
        app.activate()
        panel.buttons["OKButton"].click()
    }

    private func enterPath(app: XCUIApplication, path: String) {
        app.activate()
        let windowID = app.windows.firstMatch.identifier
        let window = app.windows.matching(identifier: windowID).firstMatch
        let field = window.textFields["folderPath"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let frame = field.frame
        let origin = window.frame.origin
        XCTAssertFalse(frame.isEmpty || frame.isNull || frame.isInfinite)
        // SwiftUI can replace the field's AX node after a listing/error update.
        // Click its current geometry relative to the stable owning window, then
        // send keys through the application rather than an obsolete AX identity.
        window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - origin.x, dy: frame.midY - origin.y)).click()
        app.typeKey("a", modifierFlags: .command)
        paste(path, into: app)
        XCTAssertEqual(window.textFields["folderPath"].value as? String, path)
        app.typeKey(.return, modifierFlags: [])
    }

    private func withFixtureApp(_ body: (XCUIApplication, URL) throws -> Void) throws {
        continueAfterFailure = false
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("CaseFinderUI-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Reports"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Empty"), withIntermediateDirectories: true)
        try Data("Synthetic Phase 1 test document.\n".utf8).write(to: root.appendingPathComponent("alpha.txt"))
        try Data("Synthetic child.\n".utf8).write(to: root.appendingPathComponent("Reports/child.txt"))
        defer { try? FileManager.default.removeItem(at: root) }
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = "dark"
        defer { app.terminate() }
        app.launch(); app.prepareLegacyBrowserLayout()
        XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 10))
        try body(app, root)
    }

    private func paste(_ text: String, into element: XCUIElement) {
        // Unicode/path entry must not depend on the user's active input method.
        let pasteboard = NSPasteboard.general
        let saved: [NSPasteboardItem] = pasteboard.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        } ?? []
        defer {
            pasteboard.clearContents()
            if !saved.isEmpty { pasteboard.writeObjects(saved) }
        }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        element.typeKey("v", modifierFlags: .command)
    }
}
