import AppKit
import XCTest

@MainActor
final class DuplicateFinderUITests: XCTestCase {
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
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "Duplicates-AX"; tree.lifetime = .keepAlways; add(tree); app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        NSPasteboard.general.clearContents(); if !clipboard.isEmpty { NSPasteboard.general.writeObjects(clipboard) }
        try await super.tearDown()
    }
    func testCandidateAndExactReviewAreExplicitAndReadOnlyInLightMode() throws { try workflow("light") }
    func testCandidateAndExactReviewAreExplicitAndReadOnlyInDarkMode() throws { try workflow("dark") }

    private func workflow(_ appearance: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderDuplicatesUI-\(UUID().uuidString)"); self.root = root
        var originals: [URL] = []
        for (name, value) in [("A/same.txt","abc"),("B/same.txt","xyz"),("C/renamed.txt","abc")] {
            let url = root.appendingPathComponent(name); try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(value.utf8).write(to: url); originals.append(url)
        }
        let before = try originals.map { (try Data(contentsOf: $0), try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date) }
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        app.menuBars.menuBarItems["Tools"].click(); app.menuItems["Duplicate Finder…"].click()
        let done = app.buttons["closeDuplicateFinder"]; XCTAssertTrue(done.waitForExistence(timeout: 10))
        app.buttons["chooseDuplicateRoot"].click()
        let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10)); app.typeKey("g", modifierFlags: [.command, .shift])
        let path = app.textFields["PathTextField"]; XCTAssertTrue(path.waitForExistence(timeout: 10)); path.click(); path.typeKey("a", modifierFlags: .command)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(root.path+"/", forType: .string)
        path.typeKey("v", modifierFlags: .command); path.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: path); waitForExpectations(timeout: 10)
        panel.buttons["OKButton"].click()
        XCTAssertFalse(app.staticTexts["duplicateCounts"].exists)
        app.buttons["findDuplicates"].click()
        let table = app.descendants(matching: .any).matching(identifier: "duplicateTable").firstMatch
        XCTAssertTrue(table.staticTexts["A/same.txt"].waitForExistence(timeout: 10)); XCTAssertTrue(table.staticTexts["B/same.txt"].exists)
        XCTAssertFalse(table.staticTexts["C/renamed.txt"].exists)
        expect(app.staticTexts["duplicateCounts"], contains: "Files hashed: 0")
        XCTAssertFalse(app.staticTexts["duplicateSelection"].exists)
        table.staticTexts["A/same.txt"].click()
        XCTAssertTrue(app.staticTexts["duplicateCandidateNotice"].waitForExistence(timeout: 5)); XCTAssertFalse(app.staticTexts["duplicateDigest"].exists)
        app.buttons["chooseDuplicateRoot"].click(); XCTAssertTrue(panel.waitForExistence(timeout: 10)); panel.buttons["CancelButton"].click()
        expect(app.staticTexts["duplicateCounts"], contains: "Files hashed: 0")
        app.popUpButtons["duplicateMode"].click(); app.menuItems["Exact: SHA-256"].click()
        XCTAssertFalse(app.staticTexts["duplicateCounts"].exists); XCTAssertFalse(app.staticTexts["duplicateDigest"].exists)
        app.buttons["findDuplicates"].click()
        XCTAssertTrue(table.staticTexts["C/renamed.txt"].waitForExistence(timeout: 10)); XCTAssertTrue(table.staticTexts["A/same.txt"].exists)
        XCTAssertFalse(table.staticTexts["B/same.txt"].exists)
        expect(app.staticTexts["duplicateCounts"], contains: "Files hashed: 3")
        XCTAssertFalse(app.staticTexts["duplicateSelection"].exists)
        table.staticTexts["A/same.txt"].click()
        let digest = app.staticTexts["duplicateDigest"]; XCTAssertTrue(digest.waitForExistence(timeout: 10))
        expect(digest, contains: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertTrue(app.staticTexts["duplicateSemantics"].isHittable)
        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot()); screenshot.name = "Phase12-Duplicates-"+appearance; screenshot.lifetime = .keepAlways; add(screenshot)
        done.click(); XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 10))
        for (index, url) in originals.enumerated() {
            XCTAssertEqual(try Data(contentsOf: url), before[index].0)
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date, before[index].1)
        }
    }
    private func expect(_ element: XCUIElement, contains text: String) {
        expectation(for: NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text), evaluatedWith: element); waitForExpectations(timeout: 15)
    }
}
