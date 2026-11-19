import AppKit
import XCTest

@MainActor
final class HashUITests: XCTestCase {
    private var app: XCUIApplication?
    private var fixture: URL?

    override func tearDown() async throws {
        if let app, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "Hash-accessibility"; tree.lifetime = .keepAlways; add(tree)
            app.terminate()
        }
        if let fixture { try? FileManager.default.removeItem(at: fixture) }
        try await super.tearDown()
    }

    func testExplicitAlgorithmsCopyHashAndSelectionResetInLightAppearance() throws {
        let root = try fixtures(), app = launch("light")
        let id = app.windows.firstMatch.identifier
        let window = app.windows.matching(identifier: id).firstMatch
        app.typeKey("o", modifierFlags: [.command, .shift]); select(root, window, app)
        let table = window.tables["fileTable"]
        XCTAssertTrue(table.staticTexts["A-Vector.txt"].waitForExistence(timeout: 15))
        table.staticTexts["A-Vector.txt"].click(); app.typeKey("i", modifierFlags: .command)
        let calculate = window.buttons["calculateHash"]
        XCTAssertTrue(calculate.waitForExistence(timeout: 10))
        XCTAssertFalse(window.staticTexts["hashValue"].exists)
        calculate.click()
        expectHash("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", window)
        let board = NSPasteboard.general
        let saved = saveClipboard(board)
        defer { board.clearContents(); if !saved.isEmpty { board.writeObjects(saved) } }
        window.buttons["copyHash"].click()
        XCTAssertEqual(board.string(forType: .string), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        window.popUpButtons["hashAlgorithm"].click(); app.menuItems["SHA-512"].click()
        calculate.click()
        expectHash("ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f", window)
        window.popUpButtons["hashAlgorithm"].click(); app.menuItems["MD5 (compatibility)"].click()
        XCTAssertTrue(window.staticTexts["MD5 is for compatibility only. Use SHA-256 for primary integrity checks."].exists)
        calculate.click(); expectHash("900150983cd24fb0d6963f7d28e17f72", window)
        screenshot(window, "Phase8-Hash-Light-MD5")
        table.staticTexts["B-Other.txt"].click()
        XCTAssertTrue(calculate.waitForExistence(timeout: 10))
        XCTAssertFalse(window.staticTexts["hashValue"].exists)
        XCTAssertFalse(window.buttons["copyHash"].exists)
        table.staticTexts["D-Directory"].click()
        XCTAssertTrue(window.staticTexts["Select one regular file to calculate its hash."].waitForExistence(timeout: 10))
        XCTAssertFalse(calculate.exists)
        table.staticTexts["A-Vector.txt"].click()
        XCUIElement.perform(withKeyModifiers: .command) { table.staticTexts["B-Other.txt"].click() }
        XCTAssertTrue(window.staticTexts["2 items selected. Select one item to inspect its metadata."].waitForExistence(timeout: 10))
        XCTAssertFalse(calculate.exists)
    }

    func testCancelLargeHashAndPaneWorkspaceWindowIsolationInDarkAppearance() throws {
        let root = try fixtures(), app = launch("dark")
        let id = app.windows.firstMatch.identifier
        let window = app.windows.matching(identifier: id).firstMatch
        app.typeKey("o", modifierFlags: [.command, .shift]); select(root, window, app)
        let table = window.tables["fileTable"]
        XCTAssertTrue(table.staticTexts["C-Large.bin"].waitForExistence(timeout: 15))
        table.staticTexts["C-Large.bin"].click(); app.typeKey("i", modifierFlags: .command)
        let calculate = window.buttons["calculateHash"]
        XCTAssertTrue(calculate.waitForExistence(timeout: 10)); calculate.click()
        let cancel = window.buttons["cancelHash"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        screenshot(window, "Phase8-Hash-Progress-Dark")
        cancel.click()
        XCTAssertTrue(window.staticTexts["Hash cancelled."].waitForExistence(timeout: 10))
        XCTAssertFalse(window.staticTexts["hashValue"].exists)
        XCTAssertTrue(calculate.isEnabled)
        calculate.click(); XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        app.typeKey("2", modifierFlags: .command)
        window.buttons["activatePane2"].click()
        XCTAssertTrue(window.staticTexts["Select an item in the active pane to inspect it."].waitForExistence(timeout: 10))
        window.buttons["activatePane1"].click()
        XCTAssertTrue(calculate.waitForExistence(timeout: 10))
        XCTAssertFalse(cancel.exists); XCTAssertFalse(window.staticTexts["hashValue"].exists)
        calculate.click(); XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        app.typeKey("i", modifierFlags: .command)
        XCTAssertFalse(window.scrollViews["fileInspector"].exists)
        app.typeKey("i", modifierFlags: .command)
        XCTAssertTrue(calculate.waitForExistence(timeout: 10)); XCTAssertFalse(cancel.exists)
        let originalWorkspace = window.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workspace-'")).firstMatch.identifier
        calculate.click(); XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        window.buttons["newWorkspace"].click()
        let name = window.textFields["workspaceName"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.click(); name.typeKey("a", modifierFlags: .command); name.typeText("Hash QA Workspace")
        window.buttons["Save"].click()
        XCTAssertTrue(window.scrollViews["fileInspector"].exists)
        XCTAssertFalse(window.staticTexts["hashValue"].exists)
        window.buttons[originalWorkspace].click()
        XCTAssertTrue(calculate.waitForExistence(timeout: 10)); XCTAssertFalse(cancel.exists)
        XCTAssertFalse(window.staticTexts["hashValue"].exists)
        let pane = window.descendants(matching: .any).matching(identifier: "pane-1").firstMatch
        pane.tables["fileTable"].staticTexts["A-Vector.txt"].click(); calculate.click()
        expectHash("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", window)
        app.typeKey("n", modifierFlags: .command)
        let second = app.windows.matching(NSPredicate(format: "identifier != %@", id)).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCTAssertFalse(second.staticTexts["hashValue"].exists)
        XCTAssertTrue(second.scrollViews["fileInspector"].exists)
        app.menuBars.menuBarItems["Window"].click(); app.menuItems[window.title].click()
        XCTAssertTrue(window.staticTexts["hashValue"].exists)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate()
        let restored = app.windows.matching(identifier: id).firstMatch
        XCTAssertTrue(restored.waitForExistence(timeout: 15))
        XCTAssertTrue(restored.scrollViews["fileInspector"].exists)
        XCTAssertFalse(restored.staticTexts["hashValue"].exists)
    }

    private func expectHash(_ value: String, _ window: XCUIElement) {
        let field = window.staticTexts["hashValue"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "value == %@ OR label == %@", value, value), evaluatedWith: field)
        waitForExpectations(timeout: 15)
    }

    private func saveClipboard(_ board: NSPasteboard) -> [NSPasteboardItem] {
        board.pasteboardItems?.map { original in
            let copy = NSPasteboardItem()
            for type in original.types { if let data = original.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
    }

    private func fixtures() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinder-HashUI-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true); fixture = root
        try FileManager.default.createDirectory(at: root.appendingPathComponent("D-Directory"), withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: root.appendingPathComponent("A-Vector.txt"))
        try Data("other".utf8).write(to: root.appendingPathComponent("B-Other.txt"))
        let large = root.appendingPathComponent("C-Large.bin")
        try Data().write(to: large)
        let writer = try FileHandle(forWritingTo: large)
        try writer.truncate(atOffset: 128 * 1024 * 1024 * 1024); try writer.close()
        return root
    }
    private func launch(_ appearance: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10)); return app
    }
    private func select(_ url: URL, _ window: XCUIElement, _ app: XCUIApplication) {
        let panel = window.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        app.typeKey("g", modifierFlags: [.command, .shift])
        let field = app.textFields["PathTextField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.click(); field.typeKey("a", modifierFlags: .command)
        let board = NSPasteboard.general
        let saved: [NSPasteboardItem] = board.pasteboardItems?.map { original in
            let copy = NSPasteboardItem(); for type in original.types { if let data = original.data(forType: type) { copy.setData(data, forType: type) } }; return copy
        } ?? []
        board.clearContents(); board.setString(url.path + "/", forType: .string); field.typeKey("v", modifierFlags: .command)
        board.clearContents(); if !saved.isEmpty { board.writeObjects(saved) }
        field.typeKey(.return, modifierFlags: []); absent(field); panel.buttons["OKButton"].click()
    }
    private func expectValue(_ value: String, _ name: String, _ window: XCUIElement) {
        let field = window.staticTexts["inspector-\(name)"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        let predicate = NSPredicate(format: "value == %@ OR label == %@", value, value)
        expectation(for: predicate, evaluatedWith: field); waitForExpectations(timeout: 15)
    }
    private func absent(_ element: XCUIElement) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element); waitForExpectations(timeout: 15)
    }
    private func screenshot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
