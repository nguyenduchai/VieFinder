import AppKit
import XCTest

@MainActor
final class DocumentsWorkspaceUITests: XCTestCase {
    private var app: XCUIApplication?
    private var root: URL?

    override func tearDown() async throws {
        if let app, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Documents-accessibility"; tree.lifetime = .keepAlways; add(tree)
            attach(app, "Documents-final")
            app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        app = nil; root = nil
        try await super.tearDown()
    }

    func testDocumentsDefaultsAndZoomRestoreFourPaneLayoutInLightAppearance() throws {
        let (app, _) = try launch("light")
        XCTAssertTrue(pane(1, app).exists && pane(2, app).exists)
        XCTAssertFalse(pane(3, app).exists)
        XCTAssertTrue(app.scrollViews["fileInspector"].exists && app.buttons["hideShelf"].exists)
        XCTAssertTrue(app.popUpButtons["workspacePicker"].exists)
        attach(app, "Documents-Default-Light")
        app.buttons["hideShelf"].click()
        app.typeKey("4", modifierFlags: .command)
        XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
        pane(4, app).buttons["activatePane4"].click()
        app.typeKey(.return, modifierFlags: [.command, .shift])
        XCTAssertTrue(pane(4, app).exists && !pane(1, app).exists)
        app.typeKey(.return, modifierFlags: [.command, .shift])
        XCTAssertTrue(pane(1, app).waitForExistence(timeout: 5) && pane(4, app).exists)
        attach(app, "Documents-Four-Panes-Light")
    }

    func testTabsRestoreIndependentFoldersAndViewModesInDarkAppearance() throws {
        let (app, root) = try launch("dark")
        try open(root, app)
        enter(root.appendingPathComponent("A"), pane: 1, app)
        view("Icons", app)
        XCTAssertTrue(pane(1, app).collectionViews["fileIcons"].waitForExistence(timeout: 10))
        app.typeKey("t", modifierFlags: .command)
        XCTAssertEqual(tabs(app).count, 2)
        enter(root.appendingPathComponent("B"), pane: 1, app)
        let a = tabs(app).matching(NSPredicate(format: "label CONTAINS %@", "A")).firstMatch
        XCTAssertTrue(a.exists); a.click()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", root.appendingPathComponent("A").path), object: pane(1, app).textFields["folderPath"])], timeout: 10), .completed)
        XCTAssertTrue(pane(1, app).collectionViews["fileIcons"].exists)
        attach(app, "Documents-Tabs-Dark")
        app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate()
        XCTAssertTrue(pane(1, app).collectionViews["fileIcons"].waitForExistence(timeout: 15))
        XCTAssertEqual(tabs(app).count, 2)
        app.typeKey("w", modifierFlags: [.command, .control])
        XCTAssertTrue(pane(1, app).tables["fileTable"].staticTexts["B.txt"].waitForExistence(timeout: 10))
        XCTAssertEqual(pane(1, app).textFields["folderPath"].value as? String, root.appendingPathComponent("B").path)
        XCTAssertEqual(tabs(app).count, 0) // A single tab hides the tab strip.
    }

    func testShelfReviewedCopyConflictAndReferenceRemovalKeepOriginals() throws {
        let (app, root) = try launch("light")
        try open(root, app)
        enter(root.appendingPathComponent("A"), pane: 1, app)
        pane(1, app).tables["fileTable"].staticTexts["A.txt"].click()
        app.buttons["collectOnShelf"].click()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "fileShelfItems").firstMatch.staticTexts["A.txt"].waitForExistence(timeout: 10))
        enter(root.appendingPathComponent("Destination"), pane: 2, app)
        app.buttons["copyShelfToPane"].click()
        XCTAssertTrue(app.buttons["confirmShelfTransfer"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", root.appendingPathComponent("Destination").path, root.appendingPathComponent("Destination").path)).firstMatch.exists)
        app.buttons["confirmShelfTransfer"].click()
        XCTAssertTrue(pane(2, app).staticTexts["A.txt"].waitForExistence(timeout: 15))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("Destination/A.txt")), Data("original-A".utf8))
        // Enqueue switched the shared drawer to Transfers; switch back explicitly.
        shelfPanel(app)
        app.buttons["copyShelfToPane"].click(); app.buttons["confirmShelfTransfer"].click()
        XCTAssertTrue(app.staticTexts["A.txt already exists."].waitForExistence(timeout: 15))
        app.buttons["Keep Both"].click()
        XCTAssertTrue(pane(2, app).staticTexts["A copy.txt"].waitForExistence(timeout: 15))
        shelfPanel(app)
        app.buttons["removeShelfReferences"].click()
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "fileShelfItems").firstMatch.exists)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("A/A.txt")), Data("original-A".utf8))
        attach(app, "Documents-Shelf-Copy")
    }

    func testShelfCannotMoveEvidenceSourceInDarkAppearance() throws {
        let (app, root) = try launch("dark")
        try open(root, app); enter(root.appendingPathComponent("A"), pane: 1, app)
        app.menuBars.menuBarItems["File"].click(); app.menuItems["Mark Current Folder as Evidence Source"].click()
        XCTAssertTrue(pane(1, app).staticTexts["evidenceReadOnly"].waitForExistence(timeout: 10))
        pane(1, app).tables["fileTable"].staticTexts["A.txt"].click(); app.buttons["collectOnShelf"].click()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "fileShelfItems").firstMatch.waitForExistence(timeout: 10))
        enter(root.appendingPathComponent("Destination"), pane: 2, app)
        XCTAssertTrue(app.buttons["copyShelfToPane"].isEnabled)
        XCTAssertFalse(app.buttons["moveShelfToPane"].isEnabled)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("A/A.txt")), Data("original-A".utf8))
        attach(app, "Documents-Shelf-Evidence-Dark")
    }

    func testCentralSearchModeAndCommandPalettePreserveBrowserSelection() throws {
        let (app, root) = try launch("light")
        try open(root, app); enter(root.appendingPathComponent("A"), pane: 1, app)
        pane(1, app).tables["fileTable"].staticTexts["A.txt"].click()
        app.typeKey("f", modifierFlags: [.command, .control])
        XCTAssertTrue(app.buttons["closeWorkspaceSearch"].waitForExistence(timeout: 10))
        let query = app.textFields["fileSearchName"]
        XCTAssertTrue(query.exists); replace("A.txt", query)
        app.buttons["runFileSearch"].click()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "fileSearchResults").firstMatch.staticTexts["A.txt"].waitForExistence(timeout: 15))
        attach(app, "Documents-Central-Search-Light")
        app.radioButtons["Indexed Text & OCR"].click()
        XCTAssertTrue(app.textFields["centralOCRQuery"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["centralOCRSearch"].isEnabled)
        XCTAssertFalse(app.buttons["startOCR"].exists)
        app.buttons["closeWorkspaceSearch"].click()
        XCTAssertTrue(pane(1, app).tables["fileTable"].staticTexts["A.txt"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.scrollViews["fileInspector"].staticTexts["inspector-Filename"].exists)
        app.typeKey("p", modifierFlags: [.command, .control])
        let command = app.textFields["commandQuery"]
        XCTAssertTrue(command.waitForExistence(timeout: 10)); replace("Quad Pane", command)
        XCTAssertTrue(app.buttons["command-quad"].exists)
        app.buttons["command-quad"].click()
        XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
    }

    func testNativeAlternateViewsRetainSelectionAndQuickLook() throws {
        let (app, root) = try launch("dark")
        try open(root, app); enter(root.appendingPathComponent("A"), pane: 1, app)
        pane(1, app).tables["fileTable"].staticTexts["A.txt"].click()
        view("Icons", app)
        let icons = pane(1, app).collectionViews["fileIcons"]
        XCTAssertTrue(icons.waitForExistence(timeout: 10))
        icons.staticTexts["A.txt"].firstMatch.click()
        app.typeKey(.space, modifierFlags: [])
        let quickLook = app.windows["quickLookPanel"]
        XCTAssertTrue(quickLook.waitForExistence(timeout: 10))
        app.typeKey(.escape, modifierFlags: []); absent(quickLook)
        icons.staticTexts["A.txt"].firstMatch.rightClick()
        try XCTUnwrap(app.menuItems.matching(identifier: "Quick Look").allElementsBoundByIndex.first { $0.isHittable }).click()
        XCTAssertTrue(quickLook.waitForExistence(timeout: 10))
        app.typeKey(.escape, modifierFlags: []); absent(quickLook)
        view("Gallery", app)
        XCTAssertTrue(pane(1, app).descendants(matching: .any).matching(identifier: "fileGallery").firstMatch.waitForExistence(timeout: 10))
        attach(app, "Documents-Gallery-Dark")
        view("Columns", app)
        XCTAssertTrue(pane(1, app).descendants(matching: .any).matching(identifier: "fileColumns").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(pane(1, app).tables["fileTable"].staticTexts["A.txt"].exists)
        view("List", app)
        XCTAssertTrue(pane(1, app).tables["fileTable"].exists)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("A/A.txt")), Data("original-A".utf8))
    }

    func testSettingsEnableVerifiedOrdinaryCopiesAndDefaultHashWithoutChangingOriginals() throws {
        let (app, root) = try launch("light")
        app.typeKey(",", modifierFlags: .command)
        let section = app.descendants(matching: .any).matching(identifier: "settingsSection-operations").firstMatch
        XCTAssertTrue(section.waitForExistence(timeout: 10)); section.click()
        app.checkBoxes["verifyRegularCopies"].click()
        app.popUpButtons["defaultHashAlgorithm"].click(); app.menuItems["SHA-512"].click()
        app.typeKey("w", modifierFlags: .command)
        try open(root, app); enter(root.appendingPathComponent("A"), pane: 1, app)
        let original = root.appendingPathComponent("A/A.txt"), bytes = try Data(contentsOf: original)
        pane(1, app).tables["fileTable"].staticTexts["A.txt"].click()
        XCTAssertTrue(app.popUpButtons["hashAlgorithm"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.popUpButtons["hashAlgorithm"].value as? String, "SHA-512")
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(pane(1, app).tables["fileTable"].staticTexts["A copy.txt"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'copy hash matched' OR value CONTAINS 'copy hash matched'")).firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("A/A copy.txt")), bytes)
        attach(app, "Settings-Verified-Copy")
    }

    private func launch(_ appearance: String) throws -> (XCUIApplication, URL) {
        continueAfterFailure = false
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("CaseFinderDocuments-\(UUID())")
        self.root = root
        for name in ["A", "B", "Destination"] {
            let directory = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if name != "Destination" { try Data("original-\(name)".utf8).write(to: directory.appendingPathComponent("\(name).txt")) }
        }
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate()
        XCTAssertTrue(pane(2, app).waitForExistence(timeout: 15))
        return (app, root)
    }
    private func pane(_ number: Int, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "pane-\(number)").firstMatch
    }
    private func tabs(_ app: XCUIApplication) -> XCUIElementQuery {
        pane(1, app).buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'paneTab-'"))
    }
    private func enter(_ url: URL, pane number: Int, _ app: XCUIApplication) {
        let field = pane(number, app).textFields["folderPath"]
        replace(url.path, field); field.typeKey(.return, modifierFlags: [])
        if url.lastPathComponent == "Destination" {
            XCTAssertTrue(pane(number, app).staticTexts["Folder is empty"].waitForExistence(timeout: 10))
        } else { XCTAssertTrue(pane(number, app).staticTexts["\(url.lastPathComponent).txt"].firstMatch.waitForExistence(timeout: 10)) }
    }
    private func open(_ root: URL, _ app: XCUIApplication) throws {
        pane(1, app).buttons["activatePane1"].click()
        app.typeKey("o", modifierFlags: [.command, .shift])
        let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15)); app.typeKey("g", modifierFlags: [.command, .shift])
        let path = app.textFields["PathTextField"]
        XCTAssertTrue(path.waitForExistence(timeout: 10)); replace(root.path + "/", path)
        path.typeKey(.return, modifierFlags: []); absent(path); panel.buttons["OKButton"].click()
        XCTAssertTrue(pane(1, app).tables["fileTable"].staticTexts["A"].waitForExistence(timeout: 15))
    }
    private func view(_ title: String, _ app: XCUIApplication) {
        app.menuBars.menuBarItems["View"].click(); app.menuItems["File View"].hover(); app.menuItems[title].click()
    }
    private func shelfPanel(_ app: XCUIApplication) {
        let shelf = app.radioButtons.matching(NSPredicate(format: "label BEGINSWITH 'File Shelf'")).firstMatch
        XCTAssertTrue(shelf.waitForExistence(timeout: 5)); shelf.click()
    }
    private func replace(_ value: String, _ field: XCUIElement) {
        let board = NSPasteboard.general
        let saved: [NSPasteboardItem] = board.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
        defer { board.clearContents(); if !saved.isEmpty { board.writeObjects(saved) } }
        field.click(); field.typeKey("a", modifierFlags: .command)
        board.clearContents(); board.setString(value, forType: .string); field.typeKey("v", modifierFlags: .command)
    }
    private func absent(_ element: XCUIElement) {
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)], timeout: 10), .completed)
    }
    private func attach(_ app: XCUIApplication, _ name: String) {
        guard app.windows.firstMatch.exists else { return }
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
