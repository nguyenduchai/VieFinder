import AppKit
import XCTest

@MainActor
final class FileSearchUITests: XCTestCase {
    private var app: XCUIApplication?
    private var root: URL?
    private var clipboard: [NSPasteboardItem] = []
    override func setUp() async throws {
        try await super.setUp(); continueAfterFailure = false
        clipboard = NSPasteboard.general.pasteboardItems?.map { item in
            let copy = NSPasteboardItem(); for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }; return copy
        } ?? []
    }
    override func tearDown() async throws {
        if let app, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "Search-AX"; tree.lifetime = .keepAlways; add(tree); app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        NSPasteboard.general.clearContents(); if !clipboard.isEmpty { NSPasteboard.general.writeObjects(clipboard) }
        try await super.tearDown()
    }
    func testWorkspaceFolderFiltersSavedQueriesRelaunchAndOriginRevealInLightMode() throws { try workflow("light") }
    func testWorkspaceFolderFiltersSavedQueriesRelaunchAndOriginRevealInDarkMode() throws { try workflow("dark") }
    func testEvidenceFilenameSearchAndSavedQueryNeverModifySource() throws {
        let root = try fixture(), app = launch("dark"), source = root.appendingPathComponent("A/Sub/Nguyễn-Account.PDF")
        let original = try attributes(source), bytes = try Data(contentsOf: source)
        open(root.appendingPathComponent("A"), app)
        command("Mark Current Folder as Evidence Source", app)
        XCTAssertTrue(app.staticTexts["evidenceReadOnly"].waitForExistence(timeout: 10))
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(app.buttons["closeFileSearch"].waitForExistence(timeout: 10))
        edit("nguyen", app.textFields["fileSearchName"]); app.buttons["runFileSearch"].click()
        XCTAssertTrue(results(app).staticTexts["Nguyễn-Account.PDF"].waitForExistence(timeout: 15))
        edit("Evidence filename query", app.textFields["smartFolderName"]); app.buttons["saveSmartFolder"].click(); message("Smart Folder saved", app)
        app.buttons["closeFileSearch"].click()
        let pane = pane(1, app); pane.tables["fileTable"].staticTexts["Sub"].doubleClick()
        XCTAssertTrue(pane.tables["fileTable"].staticTexts["Nguyễn-Account.PDF"].waitForExistence(timeout: 10))
        pane.tables["fileTable"].staticTexts["Nguyễn-Account.PDF"].click()
        app.menuBars.menuBarItems["File"].click()
        XCTAssertFalse(app.menuItems["Rename…"].isEnabled); XCTAssertFalse(app.menuItems["Batch Rename…"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(try Data(contentsOf: source), bytes); XCTAssertEqual(try attributes(source), original)
    }

    private func workflow(_ appearance: String) throws {
        let root = try fixture(), app = launch(appearance)
        let originals = ["A/Sub/Nguyễn-Account.PDF", "A/notes.txt", "B/Account.xlsx", "B/Report.PDF"].map { root.appendingPathComponent($0) }
        let before = try originals.map { (try Data(contentsOf: $0), try attributes($0)) }
        open(root.appendingPathComponent("A"), app)
        app.typeKey("2", modifierFlags: .command); app.buttons["activatePane2"].click()
        app.typeKey("o", modifierFlags: [.command, .shift]); selectFolder(root.appendingPathComponent("B"), app)
        XCTAssertTrue(pane(2, app).staticTexts["Account.xlsx"].waitForExistence(timeout: 10))
        app.buttons["activatePane1"].click(); app.typeKey("f", modifierFlags: .command)
        let done = app.buttons["closeFileSearch"], run = app.buttons["runFileSearch"]
        XCTAssertTrue(done.waitForExistence(timeout: 10)); XCTAssertFalse(run.isEnabled)
        let table = results(app); XCTAssertFalse(table.staticTexts["Nguyễn-Account.PDF"].exists)
        edit("nguyen", app.textFields["fileSearchName"]); run.click()
        XCTAssertTrue(table.staticTexts["Nguyễn-Account.PDF"].waitForExistence(timeout: 10)); XCTAssertFalse(table.staticTexts["Account.xlsx"].exists)
        edit("Account", app.textFields["fileSearchName"]); XCTAssertFalse(table.staticTexts["Nguyễn-Account.PDF"].exists)
        run.click(); XCTAssertTrue(table.staticTexts["Account.xlsx"].waitForExistence(timeout: 10))
        selectScope("Current Folder", app)
        XCTAssertEqual(app.popUpButtons["fileSearchScope"].value as? String, "Current Folder")
        run.click(); XCTAssertTrue(table.staticTexts["Nguyễn-Account.PDF"].waitForExistence(timeout: 10)); XCTAssertFalse(table.staticTexts["Account.xlsx"].exists)
        selectScope("Workspace", app)
        XCTAssertEqual(app.popUpButtons["fileSearchScope"].value as? String, "Workspace")
        edit("pdf", app.textFields["fileSearchExtension"]); edit("bad", app.textFields["fileSearchMinimum"]); XCTAssertFalse(run.isEnabled)
        edit("3", app.textFields["fileSearchMinimum"]); edit("3", app.textFields["fileSearchMaximum"]); run.click()
        XCTAssertTrue(table.staticTexts["Nguyễn-Account.PDF"].waitForExistence(timeout: 10)); XCTAssertFalse(table.staticTexts["Report.PDF"].exists)
        XCTAssertTrue(app.staticTexts["fileSearchSemantics"].isHittable)
        let shot = XCTAttachment(screenshot: app.sheets.firstMatch.screenshot()); shot.name = "Phase14-Search-" + appearance; shot.lifetime = .keepAlways; add(shot)
        edit("Account PDFs", app.textFields["smartFolderName"]); app.buttons["saveSmartFolder"].click(); message("Smart Folder saved", app)
        edit("2", app.textFields["fileSearchMinimum"]); XCTAssertFalse(table.staticTexts["Nguyễn-Account.PDF"].exists)
        app.buttons["saveSmartFolder"].click(); message("Smart Folder saved", app); done.click()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'smartFolder-'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10)); let savedID = saved.identifier
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'smartFolder-'")).count, 1)
        app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate(); XCTAssertTrue(app.buttons[savedID].waitForExistence(timeout: 15)); XCTAssertFalse(done.exists)
        app.buttons[savedID].click(); XCTAssertTrue(done.waitForExistence(timeout: 10)); XCTAssertFalse(results(app).staticTexts["Nguyễn-Account.PDF"].exists)
        XCTAssertEqual(app.textFields["fileSearchName"].value as? String, "Account")
        XCTAssertEqual(app.textFields["fileSearchMinimum"].value as? String, "2")
        let added = root.appendingPathComponent("B/Account-added.PDF"); try Data("abc".utf8).write(to: added)
        run.click(); XCTAssertTrue(results(app).staticTexts["Account-added.PDF"].waitForExistence(timeout: 10))
        results(app).staticTexts["Account-added.PDF"].click(); try FileManager.default.removeItem(at: added)
        app.buttons["revealFileSearchResult"].click(); XCTAssertTrue(app.staticTexts["fileSearchError"].waitForExistence(timeout: 10))
        XCTAssertTrue(done.exists); XCTAssertEqual(pane(1, app).textFields["folderPath"].value as? String, root.appendingPathComponent("A").path)
        run.click(); XCTAssertTrue(results(app).staticTexts["Nguyễn-Account.PDF"].waitForExistence(timeout: 10))
        results(app).staticTexts["Nguyễn-Account.PDF"].click(); app.buttons["revealFileSearchResult"].click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: done); waitForExpectations(timeout: 15)
        XCTAssertEqual(pane(1, app).textFields["folderPath"].value as? String, root.appendingPathComponent("A/Sub").path)
        XCTAssertEqual(pane(2, app).textFields["folderPath"].value as? String, root.appendingPathComponent("B").path)
        for cancel in [true, false] {
            app.buttons[savedID].rightClick(); let item = app.menuItems["Delete Smart Folder…"]; item.click(); if item.isHittable { app.typeKey(.return, modifierFlags: []) }
            let confirmation = app.sheets.containing(.button, identifier: "Delete Smart Folder").firstMatch
            XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
            confirmation.buttons[cancel ? "Cancel" : "Delete Smart Folder"].click()
            if cancel { XCTAssertTrue(app.buttons[savedID].exists) }
        }
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons[savedID]); waitForExpectations(timeout: 10)
        for (index, url) in originals.enumerated() { XCTAssertEqual(try Data(contentsOf: url), before[index].0); XCTAssertEqual(try attributes(url), before[index].1) }
    }

    private func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderSearchUI-\(UUID().uuidString)"); self.root = root
        for (name, contents) in [("A/Sub/Nguyễn-Account.PDF","abc"),("A/notes.txt","TOKEN-ONLY-IN-CONTENT"),("B/Account.xlsx","123456789"),("B/Report.PDF","report")] {
            let file = root.appendingPathComponent(name); try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(contents.utf8).write(to: file)
        }
        return root
    }
    private func launch(_ appearance: String) -> XCUIApplication {
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 15)); return app
    }
    private func open(_ url: URL, _ app: XCUIApplication) { app.typeKey("o", modifierFlags: [.command, .shift]); selectFolder(url, app) }
    private func selectFolder(_ url: URL, _ app: XCUIApplication) {
        app.activate()
        let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10)); app.activate(); app.typeKey("g", modifierFlags: [.command, .shift])
        let path = app.textFields["PathTextField"]; XCTAssertTrue(path.waitForExistence(timeout: 10)); app.activate(); path.click(); path.typeKey("a", modifierFlags: .command)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.path+"/", forType: .string); path.typeKey("v", modifierFlags: .command); path.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: path); waitForExpectations(timeout: 10); app.activate(); panel.buttons["OKButton"].click()
    }
    private func command(_ title: String, _ app: XCUIApplication) {
        app.menuBars.menuBarItems["File"].click(); let item = app.menuItems[title]; XCTAssertTrue(item.isEnabled); item.click(); if item.isHittable { app.typeKey(.return, modifierFlags: []) }
    }
    private func results(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: "fileSearchResults").firstMatch }
    private func selectScope(_ title: String, _ app: XCUIApplication) {
        app.activate()
        let popup = app.popUpButtons["fileSearchScope"]
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: popup); waitForExpectations(timeout: 10)
        popup.click()
        let item = popup.menuItems[title]
        if !item.waitForExistence(timeout: 2) { popup.typeKey(.space, modifierFlags: []) }
        XCTAssertTrue(item.waitForExistence(timeout: 5)); XCTAssertTrue(item.isEnabled)
        item.click(); if item.isHittable { app.typeKey(.return, modifierFlags: []) }
    }
    private func pane(_ number: Int, _ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: "pane-\(number)").firstMatch }
    private func edit(_ text: String, _ field: XCUIElement) { field.click(); field.typeKey("a", modifierFlags: .command); field.typeKey(.delete, modifierFlags: []); if !text.isEmpty { field.typeText(text) } }
    private func message(_ text: String, _ app: XCUIApplication) {
        expectation(for: NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text), evaluatedWith: app.staticTexts["fileSearchMessage"]); waitForExpectations(timeout: 15)
    }
    private func attributes(_ url: URL) throws -> String {
        let values = try FileManager.default.attributesOfItem(atPath: url.path)
        return "\(values[.size] ?? "")|\(values[.modificationDate] ?? "")|\(values[.creationDate] ?? "")|\(values[.systemFileNumber] ?? "")|\(values[.posixPermissions] ?? "")"
    }
}
