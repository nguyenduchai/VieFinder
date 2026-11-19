import AppKit
import XCTest

@MainActor
final class MultiPaneUITests: XCTestCase {
    private var activeApp: XCUIApplication?
    private var root: URL?
    private var savedClipboard: [NSPasteboardItem]?

    override func tearDown() async throws {
        if let app = activeApp, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "MultiPane-accessibility-state"; tree.lifetime = .keepAlways; add(tree)
            if app.windows.firstMatch.exists { attach(app, name: "MultiPane-final-screen") }
            app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        if let savedClipboard { restoreClipboard(savedClipboard) }
        activeApp = nil; root = nil; savedClipboard = nil
        try await super.tearDown()
    }

    func testFourIndependentBrowsersAndActiveMenuCommands() throws {
        let (app, root) = try launch(appearance: "dark")
        layout("4", app: app, count: 4)
        for (index, name) in ["A", "B", "C", "D"].enumerated() {
            enter(root.appendingPathComponent(name), pane: index + 1, app: app)
        }
        pane(1, app).staticTexts["A.txt"].click()
        pane(2, app).staticTexts["B.txt"].click()
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(pane(2, app).staticTexts["B copy.txt"].waitForExistence(timeout: 10))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/A copy.txt").path))
        enter(root.appendingPathComponent("C/missing"), pane: 3, app: app, succeeds: false)
        XCTAssertTrue(pane(3, app).staticTexts["Unable to open missing"].waitForExistence(timeout: 10))
        pane(4, app).staticTexts["Child"].doubleClick()
        waitForPath(root.appendingPathComponent("D/Child"), pane: 4, app: app)
        app.typeKey("[", modifierFlags: .command)
        waitForPath(root.appendingPathComponent("D"), pane: 4, app: app)
        app.typeKey("]", modifierFlags: .command)
        waitForPath(root.appendingPathComponent("D/Child"), pane: 4, app: app)
        XCTAssertTrue(pane(1, app).tables["fileTable"].descendants(matching: .tableRow)
            .matching(NSPredicate(format: "selected == true")).firstMatch.staticTexts["A.txt"].exists)
        attach(app, name: "Phase3-Quad-Dark")
        layout("1", app: app, count: 1)
        waitForPath(root.appendingPathComponent("A"), pane: 1, app: app)
        layout("4", app: app, count: 4)
        waitForPath(root.appendingPathComponent("D/Child"), pane: 4, app: app)
        XCTAssertTrue(pane(3, app).staticTexts["Unable to open missing"].exists)
        XCTAssertTrue(pane(2, app).staticTexts["B copy.txt"].exists)
        pane(4, app).buttons["activatePane4"].click()
        app.typeKey("n", modifierFlags: [.command, .shift])
        submitName("ActiveOnly", app: app)
        XCTAssertTrue(pane(4, app).staticTexts["ActiveOnly"].waitForExistence(timeout: 10))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("D/Child/ActiveOnly").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/ActiveOnly").path))
    }

    func testNativeLayoutsAndMouseResizableDividers() throws {
        let (app, _) = try launch(appearance: "light")
        layout("2", app: app, count: 2)
        let left = pane(1, app).textFields["folderPath"].frame
        let right = pane(2, app).textFields["folderPath"].frame
        XCTAssertLessThan(left.midX, right.midX)
        XCTAssertEqual(left.minY, right.minY, accuracy: 3)
        let vertical = try XCTUnwrap(app.descendants(matching: .splitter).allElementsBoundByIndex.last {
            $0.frame.width <= 3 && $0.frame.height > 100
        })
        dragDivider(app, from: CGPoint(x: vertical.frame.midX, y: vertical.frame.midY), dx: 65, dy: 0)
        XCTAssertGreaterThan(pane(1, app).textFields["folderPath"].frame.width, left.width + 25)
        layout("2", shifted: true, app: app, count: 2)
        let top = pane(1, app).textFields["folderPath"].frame
        let bottom = pane(2, app).textFields["folderPath"].frame
        XCTAssertLessThan(top.midY, bottom.midY)
        XCTAssertEqual(top.minX, bottom.minX, accuracy: 3)
        let horizontal = try XCTUnwrap(app.descendants(matching: .splitter).allElementsBoundByIndex.last {
            $0.frame.height <= 3 && $0.frame.width > 250
        })
        dragDivider(app, from: CGPoint(x: horizontal.frame.midX, y: horizontal.frame.midY), dx: 0, dy: 35)
        XCTAssertGreaterThan(pane(2, app).textFields["folderPath"].frame.minY, bottom.minY + 15)
        layout("4", app: app, count: 4)
        XCTAssertLessThan(pane(1, app).textFields["folderPath"].frame.midX, pane(2, app).textFields["folderPath"].frame.midX)
        XCTAssertLessThan(pane(1, app).textFields["folderPath"].frame.midY, pane(3, app).textFields["folderPath"].frame.midY)
        XCTAssertLessThan(pane(3, app).textFields["folderPath"].frame.midX, pane(4, app).textFields["folderPath"].frame.midX)
        attach(app, name: "Phase3-Quad-Light")
        app.menuBars.menuBarItems["View"].click()
        for title in ["One Pane", "Vertical Split", "Horizontal Split", "Quad Pane", "Next Pane", "Previous Pane"] {
            XCTAssertTrue(app.menuItems[title].exists)
        }
        app.typeKey(.escape, modifierFlags: [])
        // Phase 4 intentionally replaces session-only launch behavior with restoration.
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        app.launch()
        XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
        XCTAssertTrue(pane(1, app).tables["fileTable"].waitForExistence(timeout: 10))
        XCTAssertEqual(pane(2, app).textFields["folderPath"].value as? String, "")
    }

    func testCrossPaneCutPasteAndKeyboardFocus() throws {
        let (app, root) = try launch(appearance: "light")
        layout("2", app: app, count: 2)
        enter(root.appendingPathComponent("A"), pane: 1, app: app)
        enter(root.appendingPathComponent("B"), pane: 2, app: app)
        pane(1, app).staticTexts["A.txt"].click()
        app.typeKey("x", modifierFlags: .command)
        pane(2, app).buttons["activatePane2"].click()
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(pane(2, app).staticTexts["A.txt"].waitForExistence(timeout: 10))
        waitForAbsence(pane(1, app).staticTexts["A.txt"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/A.txt").path))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("B/A.txt"), encoding: .utf8), "payload-A")
        pane(2, app).staticTexts["A.txt"].click()
        pane(1, app).buttons["activatePane1"].click()
        app.typeKey(.tab, modifierFlags: .control)
        XCTAssertTrue(pane(2, app).buttons["activatePane2"].label.contains("Active"))
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(pane(2, app).staticTexts["A copy.txt"].waitForExistence(timeout: 10))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/A copy.txt").path))
        app.typeKey(.tab, modifierFlags: [.control, .shift])
        XCTAssertTrue(pane(1, app).buttons["activatePane1"].label.contains("Active"))
        // Header activation must focus the native table, not leave the old pane's responder active.
        pane(1, app).staticTexts["Child"].click()
        app.typeKey("c", modifierFlags: .command)
        pane(2, app).buttons["activatePane2"].click()
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(app.windows.buttons["Keep Both"].waitForExistence(timeout: 10))
        app.windows.buttons["Keep Both"].click()
        XCTAssertTrue(pane(2, app).staticTexts["Child copy"].waitForExistence(timeout: 10))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/Child copy").path))
    }

    func testMouseMoveAndOptionCopyBetweenPanesWithConflicts() throws {
        let (app, root) = try launch(appearance: "dark")
        layout("2", app: app, count: 2)
        enter(root.appendingPathComponent("A"), pane: 1, app: app)
        enter(root.appendingPathComponent("B"), pane: 2, app: app)
        drag("A.txt", from: 1, to: 2, copy: false, app: app)
        XCTAssertTrue(pane(2, app).staticTexts["A.txt"].waitForExistence(timeout: 10))
        waitForAbsence(pane(1, app).staticTexts["A.txt"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/A.txt").path))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("B/A.txt"), encoding: .utf8), "payload-A")
        drag("B.txt", from: 2, to: 1, copy: true, app: app)
        XCTAssertTrue(pane(1, app).staticTexts["B.txt"].waitForExistence(timeout: 10))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("A/B.txt"), encoding: .utf8), "payload-B")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("B/B.txt").path))
        drag("B.txt", from: 2, to: 1, copy: true, app: app)
        XCTAssertTrue(app.windows.buttons["Keep Both"].waitForExistence(timeout: 10))
        app.windows.buttons["Keep Both"].click()
        XCTAssertTrue(pane(1, app).staticTexts["B copy.txt"].waitForExistence(timeout: 10))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("A/B copy.txt"), encoding: .utf8), "payload-B")
        drag("B.txt", from: 2, to: 1, copy: true, app: app)
        XCTAssertTrue(app.windows.buttons["Cancel"].firstMatch.waitForExistence(timeout: 10))
        app.windows.buttons["Cancel"].firstMatch.click()
        XCTAssertTrue(pane(1, app).staticTexts["0 completed, 0 skipped; cancelled remaining items."].waitForExistence(timeout: 10))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("A/B copy 2.txt").path))
    }

    private func launch(appearance: String) throws -> (XCUIApplication, URL) {
        continueAfterFailure = false
        savedClipboard = snapshotClipboard()
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("CaseFinderMultiPaneUI-\(UUID().uuidString)", isDirectory: true)
        self.root = root
        for name in ["A", "B", "C", "D"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent("\(name)/Child"), withIntermediateDirectories: true)
            try Data("payload-\(name)".utf8).write(to: root.appendingPathComponent("\(name)/\(name).txt"))
            try Data("child-\(name)".utf8).write(to: root.appendingPathComponent("\(name)/Child/child.txt"))
        }
        let app = XCUIApplication()
        activeApp = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.prepareLegacyBrowserLayout()
        app.activate()
        XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 10))
        app.typeKey("o", modifierFlags: [.command, .shift])
        let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        app.activate()
        app.typeKey("g", modifierFlags: [.command, .shift])
        let field = app.textFields["PathTextField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click(); field.typeKey("a", modifierFlags: .command)
        paste(root.path + "/", into: field)
        XCTAssertEqual(field.value as? String, root.path + "/")
        field.typeKey(.return, modifierFlags: [])
        waitForAbsence(field)
        panel.buttons["OKButton"].click()
        waitForPath(root, pane: 1, app: app)
        return (app, root)
    }

    private func pane(_ number: Int, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "pane-\(number)").firstMatch
    }

    private func layout(_ key: String, shifted: Bool = false, app: XCUIApplication, count: Int) {
        app.typeKey(key, modifierFlags: shifted ? [.command, .shift] : .command)
        XCTAssertTrue(pane(count, app).waitForExistence(timeout: 10))
        if count < 4 { waitForAbsence(pane(count + 1, app)) }
        let window = app.windows.firstMatch.frame
        for number in 1...count {
            // The trailing control of each pane's navigation row must remain inside the window.
            let trailing = pane(number, app).buttons["newPaneTab\(number)"].frame
            XCTAssertGreaterThanOrEqual(trailing.minX, window.minX)
            XCTAssertLessThanOrEqual(trailing.maxX, window.maxX + 1)
        }
    }

    private func enter(_ url: URL, pane number: Int, app: XCUIApplication, succeeds: Bool = true) {
        let field = pane(number, app).textFields["folderPath"]
        field.click(); field.typeKey("a", modifierFlags: .command)
        paste(url.path, into: field)
        field.typeKey(.return, modifierFlags: [])
        if succeeds { waitForPath(url, pane: number, app: app) }
    }

    private func waitForPath(_ url: URL, pane number: Int, app: XCUIApplication) {
        let field = pane(number, app).textFields["folderPath"]
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", url.path), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 10), .completed)
        XCTAssertTrue(pane(number, app).tables["fileTable"].waitForExistence(timeout: 10))
        waitForAbsence(pane(number, app).descendants(matching: .any).matching(identifier: "folderLoading").firstMatch)
    }

    private func waitForAbsence(_ element: XCUIElement) {
        let absent = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [absent], timeout: 10), .completed)
    }

    private func submitName(_ name: String, app: XCUIApplication) {
        let field = app.textFields["operationName"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click(); field.typeKey("a", modifierFlags: .command)
        paste(name, into: field)
        app.windows.buttons["New Folder"].click()
    }

    private func drag(_ name: String, from source: Int, to destination: Int, copy: Bool, app: XCUIApplication) {
        let item = pane(source, app).staticTexts[name]
        item.click()
        let selected = pane(source, app).tables["fileTable"].descendants(matching: .tableRow)
            .matching(NSPredicate(format: "selected == true")).firstMatch
        XCTAssertTrue(selected.staticTexts[name].exists)
        Thread.sleep(forTimeInterval: NSEvent.doubleClickInterval + 0.1)
        let start = item.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        // NSTableView's AX frame includes horizontally scrolled-off columns.
        // Target the visible scroll viewport, below the fixture's two/three rows.
        let target = pane(destination, app).scrollViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let action = {
            start.click(forDuration: 0.3, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 1.5)
        }
        if copy { XCUIElement.perform(withKeyModifiers: .option, block: action) }
        else { action() }
    }

    private func dragDivider(_ app: XCUIApplication, from point: CGPoint, dx: CGFloat, dy: CGFloat) {
        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: point.x - window.frame.minX, dy: point.y - window.frame.minY))
        start.click(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    private func paste(_ value: String, into field: XCUIElement) {
        let saved = snapshotClipboard()
        defer { restoreClipboard(saved) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        field.typeKey("v", modifierFlags: .command)
    }

    private func snapshotClipboard() -> [NSPasteboardItem] {
        NSPasteboard.general.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
    }

    private func restoreClipboard(_ items: [NSPasteboardItem]) {
        NSPasteboard.general.clearContents()
        if !items.isEmpty { NSPasteboard.general.writeObjects(items) }
    }
}
