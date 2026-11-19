import AppKit
import XCTest

@MainActor
final class StorageUITests: XCTestCase {
    private var app: XCUIApplication?
    private var fixture: URL?

    override func tearDown() async throws {
        if let app {
            if app.state != .notRunning {
                let tree = XCTAttachment(string: app.debugDescription)
                tree.name = "Storage-accessibility"; tree.lifetime = .keepAlways; add(tree)
                app.terminate()
            }
        }
        if let fixture { try? FileManager.default.removeItem(at: fixture) }
        app = nil; fixture = nil
        try await super.tearDown()
    }

    func testStorageRefreshPreservesLocalPathSelectionAndFileBytes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinder-StorageUI-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        fixture = root
        let file = root.appendingPathComponent("Untouched.txt")
        let bytes = Data("synthetic storage test".utf8)
        try bytes.write(to: file)
        let before = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let app = launch("light")
        let window = app.windows.firstMatch
        app.typeKey("o", modifierFlags: [.command, .shift])
        try select(root, window, app)
        let row = window.staticTexts["Untouched.txt"]
        XCTAssertTrue(row.waitForExistence(timeout: 15)); row.click()
        let path = window.textFields["folderPath"].value as? String
        let table = window.tables["fileTable"]
        XCTAssertEqual(table.descendants(matching: .tableRow).matching(NSPredicate(format: "selected == true")).count, 1)
        let refresh = window.buttons["refreshStorage"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 10)); refresh.click()
        XCTAssertEqual(window.textFields["folderPath"].value as? String, path)
        XCTAssertEqual(table.descendants(matching: .tableRow).matching(NSPredicate(format: "selected == true")).count, 1)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertEqual(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, before)
        screenshot(window, "Phase6-Storage-Light")
    }

    func testICloudSourceCancelKeepsWorkspaceAndNativeMenuInDarkAppearance() {
        let app = launch("dark")
        let window = app.windows.firstMatch
        XCTAssertTrue(window.buttons["storage-iCloudDrive"].waitForExistence(timeout: 10))
        let before = window.textFields["folderPath"].value as? String
        app.menuBars.menuBarItems["Go"].click()
        app.menuItems["iCloud Drive"].click()
        let panel = window.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        panel.buttons["CancelButton"].click()
        absent(panel)
        XCTAssertEqual(window.textFields["folderPath"].value as? String, before)
        app.menuBars.menuBarItems["File"].click()
        XCTAssertFalse(app.menuItems["Download from iCloud"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        screenshot(window, "Phase6-Storage-Dark")
    }

    private func launch(_ appearance: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        return app
    }
    private func select(_ url: URL, _ window: XCUIElement, _ app: XCUIApplication) throws {
        let panel = window.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        app.typeKey("g", modifierFlags: [.command, .shift])
        let field = app.textFields["PathTextField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        replace(url.path + "/", field)
        field.typeKey(.return, modifierFlags: []); absent(field)
        panel.buttons["OKButton"].click()
    }
    private func replace(_ text: String, _ field: XCUIElement) {
        field.click(); field.typeKey("a", modifierFlags: .command)
        let board = NSPasteboard.general
        let saved: [NSPasteboardItem] = board.pasteboardItems?.map { original in
            let copy = NSPasteboardItem()
            for type in original.types { if let data = original.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
        defer { board.clearContents(); if !saved.isEmpty { board.writeObjects(saved) } }
        board.clearContents(); board.setString(text, forType: .string); field.typeKey("v", modifierFlags: .command)
    }
    private func absent(_ element: XCUIElement) {
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)], timeout: 15), .completed)
    }
    private func screenshot(_ element: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot()); attachment.name = name
        attachment.lifetime = .keepAlways; add(attachment)
    }
}
