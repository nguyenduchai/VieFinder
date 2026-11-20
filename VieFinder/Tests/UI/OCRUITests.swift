import AppKit
import CoreGraphics
import CoreText
import ImageIO
import XCTest

@MainActor
final class OCRUITests: XCTestCase {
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
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "OCR-AX"; tree.lifetime = .keepAlways; add(tree); app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        NSPasteboard.general.clearContents(); if !clipboard.isEmpty { NSPasteboard.general.writeObjects(clipboard) }
        try await super.tearDown()
    }
    func testQueueVisionPageSnippetsPersistenceRevealAndConfirmedClearInLightMode() throws { try workflow("light") }
    func testQueueVisionPageSnippetsPersistenceRevealAndConfirmedClearInDarkMode() throws { try workflow("dark") }
    func testEvidenceOCRAndPrivateIndexKeepOriginalsAndWriteCommandsProtected() throws {
        let folder = try fixture(), app = launch("dark"), source = folder.appendingPathComponent("01-scan.pdf")
        let bytes = try Data(contentsOf: source), attrs = try attributes(source)
        open(folder, app); app.tables["fileTable"].staticTexts["01-scan.pdf"].click()
        command("File", "Mark Current Folder as Evidence Source", app)
        XCTAssertTrue(app.staticTexts["evidenceReadOnly"].waitForExistence(timeout: 10))
        openOCR(app); language(app); app.buttons["enqueueOCR"].click(); app.buttons["startOCR"].click()
        waitIndexed(1, app); edit("account", app.textFields["ocrQuery"]); app.buttons["searchOCRIndex"].click()
        XCTAssertTrue(results(app).staticTexts["01-scan.pdf"].waitForExistence(timeout: 20))
        results(app).staticTexts["01-scan.pdf"].click()
        contains("ocrSelection", "Page/Frame 2", app)
        app.buttons["closeOCR"].click(); app.menuBars.menuBarItems["File"].click()
        for title in ["Rename…", "Batch Rename…", "Move To…", "Move to Trash…"] { XCTAssertFalse(app.menuItems[title].isEnabled) }
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(try Data(contentsOf: source), bytes); XCTAssertEqual(try attributes(source), attrs)
    }
    func testSettingsIndexManagerConfirmsPrivateOCRClearAndPreservesSourceAcrossRelaunch() throws {
        let folder = try fixture(), app = launch("light"), source = folder.appendingPathComponent("01-scan.pdf")
        let original = try Data(contentsOf: source)
        open(folder, app); app.tables["fileTable"].staticTexts["01-scan.pdf"].click()
        openOCR(app); language(app); app.buttons["enqueueOCR"].click(); app.buttons["startOCR"].click(); waitIndexed(1, app)
        app.buttons["closeOCR"].click()
        app.typeKey(",", modifierFlags: .command)
        let search = app.descendants(matching: .any).matching(identifier: "settingsSection-search").firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10)); search.click(); app.buttons["manageOCRIndexes"].click()
        let summary = app.staticTexts["settingsIndexSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 15))
        XCTAssertTrue((summary.value as? String ?? summary.label).hasPrefix("Documents: 1"))
        app.buttons["settingsClearIndex"].click(); app.buttons["Cancel"].click()
        XCTAssertTrue((summary.value as? String ?? summary.label).hasPrefix("Documents: 1"))
        app.buttons["settingsClearIndex"].click(); app.buttons["Clear Index"].click()
        expectation(for: NSPredicate(format: "value BEGINSWITH 'Documents: 0' OR label BEGINSWITH 'Documents: 0'"), evaluatedWith: summary); waitForExpectations(timeout: 15)
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot()); shot.name = "Settings-OCR-Cleared"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["settingsIndexDone"].click(); app.typeKey("w", modifierFlags: .command)
        app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate(); XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "pane-1").firstMatch.waitForExistence(timeout: 15))
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(search.waitForExistence(timeout: 10)); search.click(); app.buttons["manageOCRIndexes"].click()
        XCTAssertTrue(summary.waitForExistence(timeout: 15))
        XCTAssertTrue((summary.value as? String ?? summary.label).hasPrefix("Documents: 0"))
        XCTAssertEqual(try Data(contentsOf: source), original)
        app.buttons["settingsIndexDone"].click()
    }

    private func workflow(_ appearance: String) throws {
        let folder = try fixture(), app = launch(appearance)
        let originals = ["01-scan.pdf", "02-image.png"].map { folder.appendingPathComponent($0) }
        let before = try originals.map { (try Data(contentsOf: $0), try attributes($0)) }
        open(folder, app)
        app.tables["fileTable"].staticTexts["01-scan.pdf"].click(); app.typeKey("a", modifierFlags: .command)
        openOCR(app); language(app)
        XCTAssertFalse(app.buttons["startOCR"].isEnabled)
        app.buttons["enqueueOCR"].click(); XCTAssertTrue(queue(app).staticTexts["Queued"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(queue(app).staticTexts["Indexed"].exists)
        app.buttons["startOCR"].click(); waitIndexed(2, app)
        edit("account", app.textFields["ocrQuery"])
        XCTAssertFalse(results(app).staticTexts["01-scan.pdf"].exists)
        app.buttons["searchOCRIndex"].click()
        XCTAssertTrue(results(app).staticTexts["01-scan.pdf"].waitForExistence(timeout: 20))
        let shot = XCTAttachment(screenshot: app.sheets.firstMatch.screenshot()); shot.name = "Phase15-OCR-" + appearance; shot.lifetime = .keepAlways; add(shot)
        results(app).staticTexts["01-scan.pdf"].click(); contains("ocrSelection", "Page/Frame 2", app)
        app.buttons["readOCRPage"].click()
        let text = app.descendants(matching: .any).matching(identifier: "ocrPageText").firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 15))
        XCTAssertTrue(text.staticTexts.containing(NSPredicate(format: "label CONTAINS '74391' OR value CONTAINS '74391'")).firstMatch.exists)
        app.buttons["clearFinishedOCR"].click()
        app.buttons["enqueueOCR"].click(); app.buttons["cancelAllOCR"].click()
        XCTAssertTrue(queue(app).staticTexts["Cancelled"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["closeOCR"].click()
        app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate(); XCTAssertTrue(app.tables["fileTable"].waitForExistence(timeout: 15))
        openOCR(app); contains("ocrSummary", "2 indexed", app)
        XCTAssertFalse(queue(app).staticTexts["Queued"].exists); XCTAssertFalse(queue(app).staticTexts["Indexed"].exists)
        XCTAssertFalse(results(app).staticTexts["01-scan.pdf"].exists)
        edit("account", app.textFields["ocrQuery"]); app.buttons["searchOCRIndex"].click()
        XCTAssertTrue(results(app).staticTexts["01-scan.pdf"].waitForExistence(timeout: 20))
        results(app).staticTexts["01-scan.pdf"].click(); app.buttons["revealOCRResult"].click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["closeOCR"]); waitForExpectations(timeout: 15)
        let row = app.tables["fileTable"].descendants(matching: .tableRow).containing(.staticText, identifier: "01-scan.pdf").firstMatch
        XCTAssertTrue(row.isSelected)
        // The central provider uses the same persisted Workspace index and real
        // page mapping; switching presentation never queues new OCR work.
        app.typeKey("f", modifierFlags: [.command, .control])
        XCTAssertTrue(app.buttons["closeWorkspaceSearch"].waitForExistence(timeout: 10))
        app.radioButtons["Indexed Text & OCR"].click()
        let centralQuery = app.textFields["centralOCRQuery"]
        XCTAssertTrue(centralQuery.waitForExistence(timeout: 10)); edit("account", centralQuery)
        let centralSearch = app.buttons["centralOCRSearch"]
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: centralSearch); waitForExpectations(timeout: 15)
        centralSearch.click()
        let centralResults = app.descendants(matching: .any).matching(identifier: "centralOCRResults").firstMatch
        XCTAssertTrue(centralResults.staticTexts["01-scan.pdf"].waitForExistence(timeout: 20))
        centralResults.staticTexts["01-scan.pdf"].click()
        app.buttons["centralOCRRead"].click()
        let centralText = app.descendants(matching: .any).matching(identifier: "centralOCRPageText").firstMatch
        XCTAssertTrue(centralText.waitForExistence(timeout: 15))
        XCTAssertTrue(centralText.staticTexts.containing(NSPredicate(format: "label CONTAINS '74391' OR value CONTAINS '74391'")).firstMatch.exists)
        let centralShot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        centralShot.name = "Documents-Central-OCR-" + appearance; centralShot.lifetime = .keepAlways; add(centralShot)
        app.buttons["centralOCRReveal"].click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["closeWorkspaceSearch"]); waitForExpectations(timeout: 15)
        XCTAssertTrue(row.isSelected)
        openOCR(app)
        for cancel in [true, false] {
            app.buttons["clearOCRIndex"].click()
            let confirmation = app.sheets.containing(.button, identifier: "Clear OCR Index").firstMatch
            XCTAssertTrue(confirmation.waitForExistence(timeout: 10)); confirmation.buttons[cancel ? "Cancel" : "Clear OCR Index"].click()
            if cancel { contains("ocrSummary", "2 indexed", app) }
        }
        contains("ocrSummary", "0 indexed", app)
        for (index, url) in originals.enumerated() { XCTAssertEqual(try Data(contentsOf: url), before[index].0); XCTAssertEqual(try attributes(url), before[index].1) }
    }
    private func launch(_ appearance: String) -> XCUIApplication {
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 15)); return app
    }
    private func open(_ url: URL, _ app: XCUIApplication) {
        app.typeKey("o", modifierFlags: [.command, .shift])
        let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10)); app.activate(); app.typeKey("g", modifierFlags: [.command, .shift])
        let path = app.textFields["PathTextField"]; XCTAssertTrue(path.waitForExistence(timeout: 10)); app.activate(); edit(url.path + "/", path)
        path.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: path); waitForExpectations(timeout: 10)
        app.activate(); panel.buttons["OKButton"].click()
        XCTAssertTrue(app.tables["fileTable"].staticTexts["01-scan.pdf"].waitForExistence(timeout: 10))
    }
    private func openOCR(_ app: XCUIApplication) {
        command("Tools", "OCR & Indexed Text…", app)
        XCTAssertTrue(app.buttons["closeOCR"].waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["closeOCR"]); waitForExpectations(timeout: 15)
    }
    private func command(_ menu: String, _ title: String, _ app: XCUIApplication) {
        app.activate(); app.menuBars.menuBarItems[menu].click()
        let item = app.menuItems[title]; XCTAssertTrue(item.isEnabled); item.click(); if item.isHittable { app.typeKey(.return, modifierFlags: []) }
    }
    private func language(_ app: XCUIApplication) {
        let popup = app.popUpButtons["ocrLanguage"]; popup.click(); let item = popup.menuItems["en-US"]
        if !item.waitForExistence(timeout: 2) { popup.typeKey(.space, modifierFlags: []) }
        XCTAssertTrue(item.waitForExistence(timeout: 5)); item.click(); if item.isHittable { app.typeKey(.return, modifierFlags: []) }
        XCTAssertEqual(popup.value as? String, "en-US")
    }
    private func waitIndexed(_ count: Int, _ app: XCUIApplication) {
        let indexed = queue(app).staticTexts.matching(NSPredicate(format: "label == 'Indexed' OR value == 'Indexed'"))
        expectation(for: NSPredicate(format: "count == %d", count), evaluatedWith: indexed); waitForExpectations(timeout: 60)
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["closeOCR"]); waitForExpectations(timeout: 15)
    }
    private func queue(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: "ocrQueue").firstMatch }
    private func results(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: "ocrResults").firstMatch }
    private func contains(_ id: String, _ text: String, _ app: XCUIApplication) {
        expectation(for: NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text), evaluatedWith: app.staticTexts[id]); waitForExpectations(timeout: 15)
    }
    private func edit(_ text: String, _ field: XCUIElement) {
        field.click(); field.typeKey("a", modifierFlags: .command)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); field.typeKey("v", modifierFlags: .command)
    }
    private func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("VieFinderOCRUI-\(UUID())"); self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var box = CGRect(x: 0, y: 0, width: 1_200, height: 700)
        let pdf = try XCTUnwrap(CGContext(root.appendingPathComponent("01-scan.pdf") as CFURL, mediaBox: &box, nil))
        for lines in [["CASE ALPHA RECORD"], ["PHASE FIFTEEN ACCOUNT 74391"]] {
            pdf.beginPDFPage(nil); pdf.draw(try raster(lines), in: box); pdf.endPDFPage()
        }
        pdf.closePDF()
        let png = try XCTUnwrap(CGImageDestinationCreateWithURL(root.appendingPathComponent("02-image.png") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(png, try raster(["PICTURE TOKEN 826"]), nil); XCTAssertTrue(CGImageDestinationFinalize(png))
        return root
    }
    private func raster(_ lines: [String]) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1_200, height: 700, bitsPerComponent: 8, bytesPerRow: 4_800, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 700))
        let font = CTFontCreateWithName("Helvetica" as CFString, 56, nil)
        for (index, text) in lines.enumerated() {
            let string = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)])
            context.textPosition = CGPoint(x: 60, y: 580 - index * 100); CTLineDraw(CTLineCreateWithAttributedString(string), context)
        }
        return try XCTUnwrap(context.makeImage())
    }
    private func attributes(_ url: URL) throws -> String {
        let v = try FileManager.default.attributesOfItem(atPath: url.path)
        return "\(v[.size] ?? "")|\(v[.modificationDate] ?? "")|\(v[.creationDate] ?? "")|\(v[.systemFileNumber] ?? "")|\(v[.posixPermissions] ?? "")"
    }
}
