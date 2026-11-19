import AppKit
import XCTest

@MainActor
final class BatchRenameUITests: XCTestCase {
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
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "BatchRename-AX"; tree.lifetime = .keepAlways; add(tree); app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        NSPasteboard.general.clearContents(); if !clipboard.isEmpty { NSPasteboard.general.writeObjects(clipboard) }
        try await super.tearDown()
    }
    func testPreviewApplyUndoInvalidationAndRelaunchInLightMode() throws { try workflow("light") }
    func testPreviewApplyUndoInvalidationAndRelaunchInDarkMode() throws { try workflow("dark") }
    func testEvidenceProtectedSelectionDisablesBatchRename() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderRenameProtectedUI-\(UUID().uuidString)"); self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("original.txt"); try Data("evidence".utf8).write(to: file)
        let before = try FileManager.default.attributesOfItem(atPath: file.path)
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 15))
        app.buttons["openFolderButton"].click(); selectFolder(root, app)
        XCTAssertTrue(app.tables["fileTable"].staticTexts["original.txt"].waitForExistence(timeout: 10))
        command("Mark Current Folder as Evidence Source", app)
        XCTAssertTrue(app.staticTexts["evidenceReadOnly"].waitForExistence(timeout: 10))
        app.tables["fileTable"].staticTexts["original.txt"].click()
        app.menuBars.menuBarItems["File"].click(); XCTAssertFalse(app.menuItems["Batch Rename…"].isEnabled)
        app.typeKey(.escape, modifierFlags: []); XCTAssertFalse(app.buttons["closeBatchRename"].exists)
        try verify(file, (Data("evidence".utf8), before))
    }

    private func workflow(_ appearance: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderRenameUI-\(UUID().uuidString)"); self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["IMG_0001.JPG", "IMG_0002.JPG"] { try Data(name.utf8).write(to: root.appendingPathComponent(name)) }
        let originals = ["IMG_0001.JPG", "IMG_0002.JPG"].map { root.appendingPathComponent($0) }
        let before = try originals.map { (try Data(contentsOf: $0), try FileManager.default.attributesOfItem(atPath: $0.path)) }
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 15))
        app.buttons["openFolderButton"].click(); selectFolder(root, app)
        let browser = app.tables["fileTable"]
        XCTAssertTrue(browser.staticTexts["IMG_0001.JPG"].waitForExistence(timeout: 10))
        browser.staticTexts["IMG_0001.JPG"].click(); app.typeKey("a", modifierFlags: .command)
        command("Batch Rename…", app)
        let done = app.buttons["closeBatchRename"], apply = app.buttons["applyBatchRename"], preview = app.buttons["previewBatchRename"]
        XCTAssertTrue(done.waitForExistence(timeout: 10)); XCTAssertFalse(apply.isEnabled)
        let table = app.descendants(matching: .any).matching(identifier: "batchRenameTable").firstMatch
        XCTAssertFalse(table.staticTexts["IMG_0001.JPG"].exists)
        edit("Anh_hien_truong_", app.textFields["renamePrefix"])
        app.checkBoxes["renameOriginal"].click(); app.checkBoxes["renameCounter"].click()
        preview.click()
        XCTAssertTrue(table.staticTexts["Anh_hien_truong_001.JPG"].waitForExistence(timeout: 10))
        XCTAssertTrue(table.staticTexts["Anh_hien_truong_002.JPG"].exists && apply.isEnabled)
        for original in originals { XCTAssertTrue(FileManager.default.fileExists(atPath: original.path)) }
        edit("-draft", app.textFields["renameSuffix"]); XCTAssertFalse(apply.isEnabled)
        XCTAssertFalse(table.staticTexts["Anh_hien_truong_001.JPG"].exists)
        edit("", app.textFields["renameSuffix"]); preview.click()
        XCTAssertTrue(table.staticTexts["Anh_hien_truong_001.JPG"].waitForExistence(timeout: 10))
        screenshot(app, "Phase13-BatchRename-" + appearance)
        apply.click(); message("Batch applied", app)
        let undo = app.buttons["undoBatchRename"]
        XCTAssertTrue(undo.isEnabled && !apply.isEnabled && !app.textFields["renamePrefix"].isEnabled)
        try verifyRenamed(root, before: before)
        undo.click(); message("Original names restored", app)
        XCTAssertFalse(undo.isEnabled)
        for (index, original) in originals.enumerated() { try verify(original, before[index]) }
        // A collision and malformed numeric text both block Apply without changing names.
        app.checkBoxes["renameCounter"].click(); preview.click()
        message("No applicable changes", app); XCTAssertFalse(apply.isEnabled)
        app.checkBoxes["renameCounter"].click(); edit("bad", app.textFields["renameCounterStart"]); preview.click()
        message("No applicable changes", app); XCTAssertFalse(apply.isEnabled)
        edit("1", app.textFields["renameCounterStart"]); preview.click()
        XCTAssertTrue(table.staticTexts["Anh_hien_truong_001.JPG"].waitForExistence(timeout: 10)); XCTAssertTrue(apply.isEnabled)
        apply.click(); message("Batch applied", app); done.click()
        XCTAssertTrue(browser.staticTexts["Anh_hien_truong_001.JPG"].waitForExistence(timeout: 10))
        XCTAssertFalse(browser.staticTexts["IMG_0001.JPG"].exists)
        app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate(); XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(done.exists); try verifyRenamed(root, before: before)
    }
    private func verifyRenamed(_ root: URL, before: [(Data, [FileAttributeKey: Any])]) throws {
        for index in 0..<2 {
            try verify(root.appendingPathComponent("Anh_hien_truong_00\(index + 1).JPG"), before[index])
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("IMG_000\(index + 1).JPG").path))
        }
    }
    private func verify(_ url: URL, _ before: (Data, [FileAttributeKey: Any])) throws {
        XCTAssertEqual(try Data(contentsOf: url), before.0)
        let after = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual(after[.modificationDate] as? Date, before.1[.modificationDate] as? Date)
        XCTAssertEqual(after[.systemFileNumber] as? NSNumber, before.1[.systemFileNumber] as? NSNumber)
        XCTAssertEqual(after[.posixPermissions] as? NSNumber, before.1[.posixPermissions] as? NSNumber)
    }
    private func command(_ title: String, _ app: XCUIApplication) {
        app.menuBars.menuBarItems["File"].click(); let item = app.menuItems[title]; XCTAssertTrue(item.isEnabled); item.click()
        if item.isHittable { app.typeKey(.return, modifierFlags: []) }
    }
    private func edit(_ value: String, _ field: XCUIElement) {
        field.click(); field.typeKey("a", modifierFlags: .command); field.typeKey(.delete, modifierFlags: [])
        if !value.isEmpty { field.typeText(value) }
    }
    private func selectFolder(_ root: URL, _ app: XCUIApplication) {
        let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10)); app.typeKey("g", modifierFlags: [.command, .shift])
        let path = app.textFields["PathTextField"]; XCTAssertTrue(path.waitForExistence(timeout: 10)); path.click(); path.typeKey("a", modifierFlags: .command)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(root.path+"/", forType: .string)
        path.typeKey("v", modifierFlags: .command); path.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: path); waitForExpectations(timeout: 10)
        panel.buttons["OKButton"].click()
    }
    private func message(_ text: String, _ app: XCUIApplication) {
        let field = app.staticTexts["batchRenameMessage"]
        expectation(for: NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text), evaluatedWith: field); waitForExpectations(timeout: 15)
    }
    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
