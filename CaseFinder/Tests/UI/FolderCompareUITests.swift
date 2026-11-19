import AppKit
import XCTest

@MainActor
final class FolderCompareUITests: XCTestCase {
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
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "Compare-AX"; tree.lifetime = .keepAlways; add(tree); app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        NSPasteboard.general.clearContents(); if !clipboard.isEmpty { NSPasteboard.general.writeObjects(clipboard) }
        try await super.tearDown()
    }
    func testMetadataCategoriesAndExplicitSHA256PreserveSourcesInLightMode() throws { try workflow("light") }
    func testMetadataCategoriesAndExplicitSHA256PreserveSourcesInDarkMode() throws { try workflow("dark") }

    private func workflow(_ appearance: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderCompareUI-\(UUID().uuidString)"); self.root = root
        let left = root.appendingPathComponent("Left"), right = root.appendingPathComponent("Right")
        for folder in [left, right] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        for (folder, name, bytes) in [(left,"same.txt","abc"),(right,"same.txt","abc"),(left,"different.txt","abc"),(right,"different.txt","xyz"),(left,"only-left.txt","left"),(right,"only-right.txt","right")] {
            let url = folder.appendingPathComponent(name); try Data(bytes.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: name == "different.txt" && folder == right ? 1_600_000_000 : 1_700_000_000)], ofItemAtPath: url.path)
        }
        let originals = try [left, right].flatMap { try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }
        let before = try originals.map { (try Data(contentsOf: $0), try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date) }
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        app.menuBars.menuBarItems["Tools"].click(); app.menuItems["Compare Folders…"].click()
        let done = app.buttons["closeFolderCompare"]; XCTAssertTrue(done.waitForExistence(timeout: 10))
        for (button, folder) in [("chooseCompareLeft", left),("chooseCompareRight", right)] {
            app.buttons[button].click()
            let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
            XCTAssertTrue(panel.waitForExistence(timeout: 10))
            app.typeKey("g", modifierFlags: [.command, .shift])
            let field = app.textFields["PathTextField"]; XCTAssertTrue(field.waitForExistence(timeout: 10)); field.click(); field.typeKey("a", modifierFlags: .command)
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(folder.path+"/", forType: .string)
            field.typeKey("v", modifierFlags: .command); field.typeKey(.return, modifierFlags: [])
            expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: field); waitForExpectations(timeout: 10)
            panel.buttons["OKButton"].click()
        }
        app.buttons["compareMetadata"].click()
        let table = app.descendants(matching: .any).matching(identifier: "comparisonTable").firstMatch
        XCTAssertTrue(table.staticTexts["same.txt"].waitForExistence(timeout: 10))
        for name in ["different.txt","only-left.txt","only-right.txt"] { XCTAssertTrue(table.staticTexts[name].exists) }
        expect(app.staticTexts["compareCounts"], contains: "Same: 1")
        expect(app.staticTexts["compareCounts"], contains: "Different: 1")
        expect(app.staticTexts["compareCounts"], contains: "Only Left: 1")
        expect(app.staticTexts["compareCounts"], contains: "Only Right: 1")
        table.staticTexts["different.txt"].click()
        XCTAssertFalse(app.staticTexts["compareDigests"].exists)
        app.buttons["hashCompareDifferences"].click()
        let digests = app.staticTexts["compareDigests"]
        XCTAssertTrue(digests.waitForExistence(timeout: 15))
        expect(digests, contains: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        expect(app.staticTexts["compareDetail"], contains: "SHA-256 content differs")
        XCTAssertTrue(app.staticTexts["compareSemantics"].isHittable)
        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot()); screenshot.name = "Phase11-Compare-"+appearance; screenshot.lifetime = .keepAlways; add(screenshot)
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
