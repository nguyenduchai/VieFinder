import AppKit
import XCTest

@MainActor
final class MultipleWindowUITests: XCTestCase {
    private var app: XCUIApplication?
    private var root: URL?

    override func tearDown() async throws {
        if let app, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Multiple-Windows-accessibility"; tree.lifetime = .keepAlways; add(tree)
            attach(app, name: "Multiple-Windows-final")
            app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        app = nil; root = nil
        try await super.tearDown()
    }

    func testNewWindowRoutesMenusAndSettingsToTheCorrectWindow() throws {
        let (app, root) = try launch(appearance: "light")
        let first = app.windows.firstMatch
        try open(root, in: first, app)
        rename("Window A", app)
        enter(root.appendingPathComponent("A"), pane: 1, in: first)
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(pane(2, in: first).waitForExistence(timeout: 10))
        let firstID = first.identifier
        app.typeKey("n", modifierFlags: .command)
        windowCount(2, app); app.prepareLegacyBrowserLayout()
        let second = otherWindow(than: firstID, app)
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        rename("Window B", app)
        enter(root.appendingPathComponent("B"), pane: 1, in: second)
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(pane(2, in: second).waitForExistence(timeout: 10))
        enter(root.appendingPathComponent("C"), pane: 2, in: second)
        let a = app.windows[firstID]
        focus(a)
        app.typeKey("1", modifierFlags: .command)
        absent(pane(2, in: a))
        XCTAssertTrue(pane(2, in: second).exists)
        XCTAssertEqual(pane(1, in: a).textFields["folderPath"].value as? String, root.appendingPathComponent("A").path)
        XCTAssertEqual(pane(2, in: second).textFields["folderPath"].value as? String, root.appendingPathComponent("C").path)
        app.menuBars.menuBarItems["View"].click()
        app.menuItems["Show Sidebar"].click()
        absent(workspace("Window A", in: a))
        XCTAssertTrue(workspace("Window B", in: second).exists)

        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows.containing(.any, identifier: "settingsSection-general").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        app.menuBars.menuBarItems["File"].click()
        XCTAssertFalse(app.menuItems["New Folder…"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("w", modifierFlags: .command)
        absent(settings)
        focus(a)
        app.typeKey("n", modifierFlags: [.command, .shift])
        let nameField = a.textFields["operationName"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        replace("Only in A", nameField)
        a.buttons["New Folder"].click()
        XCTAssertTrue(pane(1, in: a).staticTexts["Only in A"].waitForExistence(timeout: 10))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/Only in A").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("B/Only in A").path))
        attach(app, name: "Phase5-Independent-Windows-Light")
    }

    func testQuitRelaunchRestoresTwoWindowFramesPathsLayoutsAndActivePanes() throws {
        let (app, root) = try launch(appearance: "dark")
        let first = app.windows.firstMatch
        try open(root, in: first, app)
        rename("Restore A", app)
        enter(root.appendingPathComponent("A"), pane: 1, in: first)
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(pane(2, in: first).waitForExistence(timeout: 10))
        enter(root.appendingPathComponent("B"), pane: 2, in: first)
        let firstID = first.identifier
        // Use the native title bar and resize border, rather than setting test-only frame data.
        let initialFrame = first.frame
        let corner = first.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -1, dy: -1))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: 80, dy: 35)), withVelocity: .slow, thenHoldForDuration: 0.3)
        let title = first.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: first.frame.width / 2, dy: 12))
        title.click(forDuration: 0.3, thenDragTo: title.withOffset(CGVector(dx: -70, dy: -25)), withVelocity: .slow, thenHoldForDuration: 0.3)
        let firstFrame = first.frame
        XCTAssertGreaterThan(firstFrame.width, initialFrame.width + 40)
        XCTAssertGreaterThan(firstFrame.height, initialFrame.height + 15)
        XCTAssertLessThan(firstFrame.minX, initialFrame.minX - 30)
        first.buttons["Hide Sidebar"].click()
        absent(workspace("Restore A", in: first))
        app.typeKey("n", modifierFlags: .command)
        windowCount(2, app); app.prepareLegacyBrowserLayout()
        let second = otherWindow(than: firstID, app)
        rename("Restore B", app)
        enter(root.appendingPathComponent("C"), pane: 1, in: second)
        app.typeKey("2", modifierFlags: [.command, .shift])
        XCTAssertTrue(pane(2, in: second).waitForExistence(timeout: 10))
        enter(root.appendingPathComponent("D"), pane: 2, in: second)
        let secondID = second.identifier, secondFrame = second.frame
        attach(app, name: "Phase5-Before-Quit-Dark")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch()
        windowCount(2, app)
        let restoredA = app.windows[firstID], restoredB = app.windows[secondID]
        XCTAssertTrue(pane(2, in: restoredA).staticTexts["B.txt"].waitForExistence(timeout: 15))
        XCTAssertTrue(pane(2, in: restoredB).staticTexts["D.txt"].waitForExistence(timeout: 15))
        XCTAssertTrue(pane(1, in: restoredA).staticTexts["A.txt"].exists)
        XCTAssertTrue(pane(1, in: restoredB).staticTexts["C.txt"].exists)
        XCTAssertTrue(pane(2, in: restoredA).buttons["activatePane2"].label.contains("Active"))
        XCTAssertTrue(pane(2, in: restoredB).buttons["activatePane2"].label.contains("Active"))
        XCTAssertGreaterThan(pane(2, in: restoredA).frame.minX, pane(1, in: restoredA).frame.minX + 100)
        XCTAssertGreaterThan(pane(2, in: restoredB).frame.minY, pane(1, in: restoredB).frame.minY + 100)
        assertFrame(restoredA.frame, equals: firstFrame)
        assertFrame(restoredB.frame, equals: secondFrame)
        XCTAssertFalse(workspace("Restore A", in: restoredA).exists)
        XCTAssertTrue(workspace("Restore B", in: restoredB).exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch.exists)
        // The last active window receives a menu shortcut immediately after restoration.
        app.typeKey("1", modifierFlags: .command)
        absent(pane(2, in: restoredB))
        XCTAssertTrue(pane(2, in: restoredA).exists)
        attach(app, name: "Phase5-Restored-Windows-Dark")
    }

    func testOpenWorkspaceInWindowRaisesExistingAndCloseKeepsOtherWindowAlive() throws {
        let (app, root) = try launch(appearance: "light")
        let original = app.windows.firstMatch
        try open(root, in: original, app)
        rename("Case A", app)
        enter(root.appendingPathComponent("A"), pane: 1, in: original)
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(pane(2, in: original).waitForExistence(timeout: 10))
        enter(root.appendingPathComponent("D"), pane: 2, in: original)
        command("New Workspace…", app); name("Case B", app)
        workspace("Case A", in: original).click()
        XCTAssertTrue(pane(2, in: original).buttons["activatePane2"].waitForExistence(timeout: 10))
        XCTAssertTrue(pane(2, in: original).buttons["activatePane2"].label.contains("Active"))
        workspace("Case B", in: original).click()
        XCTAssertNotEqual(pane(2, in: original).textFields["folderPath"].value as? String, root.appendingPathComponent("D").path)
        let originalID = original.identifier
        app.menuBars.menuBarItems["Workspace"].click()
        app.menuItems["Open Workspace in New Window"].hover()
        app.menuItems["Open Workspace in New Window"].descendants(matching: .menuItem).matching(identifier: "Case A").firstMatch.click()
        windowCount(2, app)
        let second = otherWindow(than: originalID, app)
        XCTAssertTrue(pane(2, in: second).waitForExistence(timeout: 10))
        XCTAssertTrue(pane(2, in: second).buttons["activatePane2"].label.contains("Active"))
        let secondID = second.identifier
        focus(app.windows[originalID])
        workspace("Case A", in: app.windows[originalID]).click()
        windowCount(2, app)
        // Selection of an owned Workspace raises its window; Cmd-1 must affect that window.
        app.typeKey("1", modifierFlags: .command)
        absent(pane(2, in: second))
        XCTAssertEqual(pane(1, in: app.windows[originalID]).textFields["folderPath"].value as? String, "")
        rename("Case A renamed", app)
        XCTAssertTrue(workspace("Case A renamed", in: app.windows[originalID]).exists)
        app.typeKey("w", modifierFlags: .command)
        absent(app.windows[secondID]); windowCount(1, app)
        XCTAssertEqual(app.state, .runningForeground)
        focus(app.windows[originalID])
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); windowCount(1, app)
        XCTAssertFalse(app.windows[secondID].exists)
        let remaining = app.windows[originalID]
        let closed = workspace("Case A renamed", in: remaining)
        XCTAssertTrue(closed.waitForExistence(timeout: 10))
        closed.rightClick()
        app.menuItems["Open in New Window"].click()
        windowCount(2, app)
        let reopened = otherWindow(than: originalID, app)
        XCTAssertTrue(pane(1, in: reopened).staticTexts["A.txt"].waitForExistence(timeout: 10))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("A/A.txt"), encoding: .utf8), "payload-A")
    }

    func testBackgroundWindowConflictProtectsQuitAndRemainsOwnedByDestination() throws {
        let (app, root) = try launch(appearance: "light")
        let board = NSPasteboard.general, saved = copyPasteboard()
        defer { board.clearContents(); if !saved.isEmpty { board.writeObjects(saved) } }
        let sourceWindow = app.windows.firstMatch
        try open(root, in: sourceWindow, app)
        rename("Source", app)
        enter(root.appendingPathComponent("A"), pane: 1, in: sourceWindow)
        let sourceID = sourceWindow.identifier
        let row = pane(1, in: sourceWindow).descendants(matching: .tableRow).containing(.staticText, identifier: "same.txt").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10)); row.click()
        app.typeKey("c", modifierFlags: .command)
        app.typeKey("n", modifierFlags: .command); windowCount(2, app); app.prepareLegacyBrowserLayout()
        let destination = otherWindow(than: sourceID, app)
        rename("Destination", app)
        enter(root.appendingPathComponent("B"), pane: 1, in: destination)
        let table = pane(1, in: destination).tables["fileTable"]
        XCTAssertTrue(table.waitForExistence(timeout: 10)); table.click()
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(destination.staticTexts["same.txt already exists."].waitForExistence(timeout: 15))
        XCTAssertFalse(app.windows[sourceID].staticTexts["same.txt already exists."].exists)
        focus(app.windows[sourceID]); app.typeKey("q", modifierFlags: .command)
        XCTAssertFalse(app.wait(for: .notRunning, timeout: 1))
        // AppKit can defer Quit while a native sheet is open. Otherwise the
        // application's all-window mutation guard presents its Continue alert.
        if app.staticTexts["A file operation is still running"].waitForExistence(timeout: 2) {
            app.buttons["Continue"].click()
        }
        windowCount(2, app)
        focus(destination)
        XCTAssertTrue(destination.buttons["Cancel"].isHittable)
        destination.buttons["Cancel"].click()
        absent(destination.buttons["Cancel"])
        let status = pane(1, in: destination).staticTexts["operationStatus"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS 'cancelled remaining items'"), object: status)], timeout: 10), .completed)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("A/same.txt"), encoding: .utf8), "source")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("B/same.txt"), encoding: .utf8), "destination")
    }

    private func launch(appearance: String) throws -> (XCUIApplication, URL) {
        continueAfterFailure = false
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("VieFinderWindows-\(UUID().uuidString)")
        self.root = root
        for directory in ["A", "B", "C", "D"] {
            let folder = root.appendingPathComponent(directory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("payload-\(directory)".utf8).write(to: folder.appendingPathComponent("\(directory).txt"))
        }
        try Data("source".utf8).write(to: root.appendingPathComponent("A/same.txt"))
        try Data("destination".utf8).write(to: root.appendingPathComponent("B/same.txt"))
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launch(); app.prepareLegacyBrowserLayout()
        XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 15))
        app.activate(); return (app, root)
    }
    private func otherWindow(than id: String, _ app: XCUIApplication) -> XCUIElement {
        app.windows.matching(NSPredicate(format: "identifier BEGINSWITH 'workspaceWindow-' AND identifier != %@", id)).firstMatch
    }
    private func pane(_ number: Int, in window: XCUIElement) -> XCUIElement {
        window.descendants(matching: .any).matching(identifier: "pane-\(number)").firstMatch
    }
    private func workspace(_ name: String, in window: XCUIElement) -> XCUIElement {
        window.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workspace-' AND label == %@", name)).firstMatch
    }
    private func focus(_ window: XCUIElement) {
        guard let app else { XCTFail("Application is unavailable"); return }
        let title = window.title
        app.menuBars.menuBarItems["Window"].click()
        let item = app.menuItems[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.click()
    }
    private func command(_ title: String, _ app: XCUIApplication) {
        app.menuBars.menuBarItems["Workspace"].click(); app.menuItems[title].click()
    }
    private func rename(_ value: String, _ app: XCUIApplication) { command("Rename Workspace…", app); name(value, app) }
    private func name(_ value: String, _ app: XCUIApplication) {
        let field = app.textFields["workspaceName"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); replace(value, field)
        app.windows.buttons["Save"].click(); absent(field)
    }
    private func enter(_ url: URL, pane number: Int, in window: XCUIElement) {
        let field = pane(number, in: window).textFields["folderPath"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); replace(url.path, field)
        field.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(pane(number, in: window).staticTexts["\(url.lastPathComponent).txt"].waitForExistence(timeout: 10))
    }
    private func open(_ url: URL, in window: XCUIElement, _ app: XCUIApplication) throws {
        app.typeKey("o", modifierFlags: [.command, .shift])
        let panel = window.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        app.typeKey("g", modifierFlags: [.command, .shift])
        let field = app.textFields["PathTextField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); replace(url.path + "/", field)
        field.typeKey(.return, modifierFlags: []); absent(field)
        panel.buttons["OKButton"].click()
        XCTAssertTrue(pane(1, in: window).staticTexts["B"].waitForExistence(timeout: 10))
    }
    private func replace(_ value: String, _ field: XCUIElement) {
        field.click(); field.typeKey("a", modifierFlags: .command)
        let board = NSPasteboard.general, saved = copyPasteboard()
        defer { board.clearContents(); if !saved.isEmpty { board.writeObjects(saved) } }
        board.clearContents(); board.setString(value, forType: .string); field.typeKey("v", modifierFlags: .command)
    }
    private func copyPasteboard() -> [NSPasteboardItem] {
        NSPasteboard.general.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
    }
    private func windowCount(_ count: Int, _ app: XCUIApplication) {
        let query = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH 'workspaceWindow-'"))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", count), object: query)], timeout: 15), .completed)
    }
    private func absent(_ element: XCUIElement) {
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)], timeout: 10), .completed)
    }
    private func assertFrame(_ actual: CGRect, equals expected: CGRect) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 5); XCTAssertEqual(actual.minY, expected.minY, accuracy: 5)
        XCTAssertEqual(actual.width, expected.width, accuracy: 5); XCTAssertEqual(actual.height, expected.height, accuracy: 5)
    }
    private func attach(_ app: XCUIApplication, name: String) {
        for (index, window) in app.windows.allElementsBoundByIndex.enumerated() {
            let attachment = XCTAttachment(screenshot: window.screenshot())
            attachment.name = "\(name)-\(index + 1)"; attachment.lifetime = .keepAlways; add(attachment)
        }
    }
}
