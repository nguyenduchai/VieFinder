import AppKit
import XCTest

@MainActor
final class FileOperationsUITests: XCTestCase {
    private var activeApp: XCUIApplication?
    private var activeRoot: URL?
    private var originalClipboard: [NSPasteboardItem]?

    override func tearDown() async throws {
        cleanUpAfterTest()
        try await super.tearDown()
    }

    private func cleanUpAfterTest() {
        if let app = activeApp, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Operation-accessibility-state"; tree.lifetime = .keepAlways; add(tree)
            if app.windows.firstMatch.exists {
                let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
                screenshot.name = "Operation-final-screen"; screenshot.lifetime = .keepAlways; add(screenshot)
            }
            app.terminate()
        }
        if let activeRoot { try? FileManager.default.removeItem(at: activeRoot) }
        if let originalClipboard {
            NSPasteboard.general.clearContents()
            if !originalClipboard.isEmpty { NSPasteboard.general.writeObjects(originalClipboard) }
        }
        activeApp = nil; activeRoot = nil
        originalClipboard = nil
    }
    func testNewFolderRenameDuplicateAndTrash() throws {
        try withApp { app, root in
            app.typeKey("n", modifierFlags: [.command, .shift])
            submitName("Created", app: app, button: "New Folder")
            XCTAssertTrue(app.staticTexts["Created"].firstMatch.waitForExistence(timeout: 10))
            app.staticTexts["Created"].firstMatch.click()
            command("Rename…", app: app)
            submitName("Renamed", app: app, button: "Rename")
            XCTAssertTrue(app.staticTexts["Renamed"].firstMatch.waitForExistence(timeout: 10))
            app.staticTexts["Renamed"].firstMatch.click()
            app.typeKey("d", modifierFlags: .command)
            XCTAssertTrue(app.staticTexts["Renamed copy"].firstMatch.waitForExistence(timeout: 10))
            app.staticTexts["Renamed copy"].firstMatch.click()
            command("Move to Trash…", app: app)
            let cancel = app.windows.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 5))
            cancel.click()
            XCTAssertTrue(app.staticTexts["Renamed copy"].firstMatch.exists)
            command("Move to Trash…", app: app)
            app.windows.buttons["Move to Trash"].firstMatch.click()
            let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["Renamed copy"].firstMatch)
            XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 10), .completed)
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Renamed copy").path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Renamed").path))
            attach(app, name: "Phase2-FileOperations-Light")
        }
    }

    func testCopyCutPasteAndKeepBothConflict() throws {
        try withApp { app, root in
            let source = app.staticTexts["alpha.txt"].firstMatch
            source.click()
            app.typeKey("c", modifierFlags: .command)
            app.activate()
            app.staticTexts["Destination"].firstMatch.click()
            app.staticTexts["Destination"].firstMatch.doubleClick()
            waitForPath(root.appendingPathComponent("Destination"), app: app)
            app.tables["fileTable"].click()
            app.typeKey("v", modifierFlags: .command)
            XCTAssertTrue(app.staticTexts["alpha.txt"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Destination/alpha.txt"), encoding: .utf8), "alpha")
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("alpha.txt"), encoding: .utf8), "alpha")
            app.typeKey("v", modifierFlags: .command)
            XCTAssertTrue(app.windows.buttons["Keep Both"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.windows.buttons["Replace"].exists)
            XCTAssertTrue(app.windows.buttons["Skip"].exists)
            app.typeKey("q", modifierFlags: .command)
            XCTAssertFalse(app.wait(for: .notRunning, timeout: 1))
            // AppKit can defer Quit while a sheet is open. If the delegate's
            // separate native alert appears, dismiss its default Continue button.
            if app.staticTexts["A file operation is still running"].firstMatch.waitForExistence(timeout: 2) {
                app.typeKey(.return, modifierFlags: [])
            }
            XCTAssertTrue(app.windows.buttons["Keep Both"].exists)
            app.windows.buttons["Keep Both"].click()
            XCTAssertTrue(app.staticTexts["alpha copy.txt"].firstMatch.waitForExistence(timeout: 10))
            app.staticTexts["alpha copy.txt"].firstMatch.click()
            app.typeKey("x", modifierFlags: .command)
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Destination/alpha copy.txt").path))
            app.typeKey("[", modifierFlags: .command)
            waitForPath(root, app: app)
            XCTAssertTrue(app.staticTexts["Destination"].firstMatch.waitForExistence(timeout: 10))
            app.tables["fileTable"].click()
            app.typeKey("v", modifierFlags: .command)
            XCTAssertTrue(app.staticTexts["alpha copy.txt"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Destination/alpha copy.txt").path))
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("alpha copy.txt"), encoding: .utf8), "alpha")
        }
    }

    func testCopyToMoveToConflictSkipReplaceAndCancel() throws {
        try withApp { app, root in
            let target = root.appendingPathComponent("Destination")
            app.staticTexts["alpha.txt"].firstMatch.click()
            command("Copy To…", app: app)
            try selectFolder(app, url: target)
            XCTAssertTrue(app.staticTexts["1 completed, 0 skipped."].firstMatch.waitForExistence(timeout: 10))
            // A new external version must remain until Replace is explicitly chosen.
            try Data("previous destination".utf8).write(to: target.appendingPathComponent("alpha.txt"))
            app.staticTexts["alpha.txt"].firstMatch.click()
            command("Copy To…", app: app)
            try selectFolder(app, url: target)
            XCTAssertTrue(app.windows.buttons["Skip"].waitForExistence(timeout: 10))
            app.windows.buttons["Skip"].click()
            XCTAssertTrue(app.staticTexts["0 completed, 1 skipped."].firstMatch.waitForExistence(timeout: 10))
            XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("alpha.txt"), encoding: .utf8), "previous destination")
            app.staticTexts["alpha.txt"].firstMatch.click()
            command("Move To…", app: app)
            try selectFolder(app, url: target)
            XCTAssertTrue(app.windows.buttons["Replace"].waitForExistence(timeout: 10))
            attach(app, name: "Phase2-Conflict-Dark")
            app.windows.buttons["Cancel"].firstMatch.click()
            XCTAssertTrue(app.staticTexts["0 completed, 0 skipped; cancelled remaining items."].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("alpha.txt").path))
            app.staticTexts["alpha.txt"].firstMatch.click()
            command("Move To…", app: app)
            try selectFolder(app, url: target)
            XCTAssertTrue(app.windows.buttons["Replace"].waitForExistence(timeout: 10))
            app.windows.buttons["Replace"].click()
            XCTAssertTrue(app.staticTexts["1 completed, 0 skipped."].firstMatch.waitForExistence(timeout: 10))
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("alpha.txt").path))
            XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("alpha.txt"), encoding: .utf8), "alpha")
        }
    }

    func testDragIntoFolderMovesOnSameVolume() throws {
        try withApp { app, root in
            let source = app.staticTexts["alpha.txt"].firstMatch
            let target = app.staticTexts["Destination"].firstMatch
            app.activate()
            // Select and verify the source before dragging. A second mouse-down
            // inside the system double-click interval would open the item.
            let table = app.tables["fileTable"]
            source.click()
            let rows = table.descendants(matching: .tableRow)
            XCTAssertTrue(rows.element(boundBy: 1).isSelected)
            XCTAssertTrue(rows.element(boundBy: 1).staticTexts["alpha.txt"].exists)
            XCTAssertFalse(rows.element(boundBy: 0).isSelected)
            Thread.sleep(forTimeInterval: NSEvent.doubleClickInterval + 0.1)
            source.click(forDuration: 0.3, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 1.5)
            XCTAssertTrue(app.staticTexts["1 completed, 0 skipped."].firstMatch.waitForExistence(timeout: 10))
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("alpha.txt").path))
            XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Destination/alpha.txt"), encoding: .utf8), "alpha")
        }
    }

    func testMultipleFileOptionDropCopiesAndKeepsBothForAllConflicts() throws {
        try withApp { app, root in
            try Data("beta".utf8).write(to: root.appendingPathComponent("beta.txt"))
            app.typeKey("r", modifierFlags: .command)
            XCTAssertTrue(app.staticTexts["beta.txt"].firstMatch.waitForExistence(timeout: 10))
            for attempt in 0..<2 {
                let alpha = app.staticTexts["alpha.txt"].firstMatch
                alpha.click()
                XCUIElement.perform(withKeyModifiers: .command) {
                    app.staticTexts["beta.txt"].firstMatch.click()
                }
                XCUIElement.perform(withKeyModifiers: .option) {
                    alpha.click(forDuration: 0.3, thenDragTo: app.staticTexts["Destination"].firstMatch,
                                withVelocity: .slow, thenHoldForDuration: 1.5)
                }
                if attempt == 1 {
                    XCTAssertTrue(app.windows.buttons["Keep Both"].waitForExistence(timeout: 10))
                    app.windows.checkBoxes["Apply to all conflicts in this operation"].click()
                    app.windows.buttons["Keep Both"].click()
                }
                XCTAssertTrue(app.staticTexts["2 completed, 0 skipped."].firstMatch.waitForExistence(timeout: 10))
                let suffix = attempt == 0 ? "" : " copy"
                for (name, contents) in [("alpha", "alpha"), ("beta", "beta")] {
                    XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("\(name).txt"), encoding: .utf8), contents)
                    XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("Destination/\(name)\(suffix).txt"), encoding: .utf8), contents)
                }
            }
            attach(app, name: "Phase2-MultipleFileCopy-Dark")
        }
    }

    private func command(_ title: String, app: XCUIApplication) {
        app.activate()
        app.menuBars.menuBarItems["File"].click()
        app.menuItems[title].click()
    }
    private func waitForPath(_ url: URL, app: XCUIApplication) {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", url.path), object: app.textFields["folderPath"])
        XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 10), .completed)
    }
    private func submitName(_ value: String, app: XCUIApplication, button: String) {
        let field = app.textFields["operationName"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeKey("a", modifierFlags: .command)
        paste(value, into: field)
        app.windows.buttons[button].firstMatch.click()
    }
    private func selectFolder(_ app: XCUIApplication, url: URL) throws {
        app.activate()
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
    private func withApp(_ body: (XCUIApplication, URL) throws -> Void) throws {
        continueAfterFailure = false
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("CaseFinderOperationsUI-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Destination"), withIntermediateDirectories: true)
        try Data("alpha".utf8).write(to: root.appendingPathComponent("alpha.txt"))
        defer { try? FileManager.default.removeItem(at: root) }
        // Preserve the user's clipboard around the entire Copy/Cut/Paste workflow.
        let saved = savedClipboard()
        originalClipboard = saved
        defer {
            NSPasteboard.general.clearContents()
            if !saved.isEmpty { NSPasteboard.general.writeObjects(saved) }
            originalClipboard = nil
        }
        let app = XCUIApplication()
        activeApp = app
        activeRoot = root
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = name.contains("NewFolder") ? "light" : "dark"
        defer {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Final-operation-state"; tree.lifetime = .keepAlways; add(tree)
            attach(app, name: "Final-operation-screen")
            app.terminate()
        }
        app.launch(); app.prepareLegacyBrowserLayout()
        XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 10))
        app.activate()
        app.buttons["openFolderButton"].click()
        try selectFolder(app, url: root)
        XCTAssertTrue(app.staticTexts["alpha.txt"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["folderPath"].value as? String, root.path)
        try body(app, root)
    }
    private func paste(_ value: String, into element: XCUIElement) {
        let saved = savedClipboard()
        defer { NSPasteboard.general.clearContents(); if !saved.isEmpty { NSPasteboard.general.writeObjects(saved) } }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        element.typeKey("v", modifierFlags: .command)
    }
    private func savedClipboard() -> [NSPasteboardItem] {
        NSPasteboard.general.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
    }
    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
