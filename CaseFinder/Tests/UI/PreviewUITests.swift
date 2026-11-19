import AppKit
import ImageIO
import XCTest

@MainActor
final class PreviewUITests: XCTestCase {
    private var app: XCUIApplication?
    private var fixture: URL?

    override func tearDown() async throws {
        if let app, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "Preview-accessibility"; tree.lifetime = .keepAlways; add(tree)
            app.terminate()
        }
        if let fixture { try? FileManager.default.removeItem(at: fixture) }
        try await super.tearDown()
    }

    func testSpaceQuickLookInspectorImagePdfAndSelectionInLightAppearance() throws {
        let root = try fixtures(), app = launch("light")
        let windowID = app.windows.firstMatch.identifier
        let window = app.windows.matching(identifier: windowID).firstMatch
        app.typeKey("o", modifierFlags: [.command, .shift]); select(root, window, app)
        let image = window.tables["fileTable"].staticTexts["A-Image.png"]
        XCTAssertTrue(image.waitForExistence(timeout: 15)); image.click()
        app.typeKey("i", modifierFlags: .command)
        XCTAssertTrue(window.scrollViews["fileInspector"].waitForExistence(timeout: 10))
        expectValue("32", "Width (pixels)", window)
        expectValue("16", "Height (pixels)", window)
        expectValue("A-Image.png", "Filename", window)
        screenshot(window, "Phase7-Inspector-Image-Light")
        image.click(); app.typeKey(.space, modifierFlags: [])
        let preview = app.windows["quickLookPanel"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertTrue(preview.staticTexts["A-Image.png"].waitForExistence(timeout: 10))
        screenshot(preview, "Phase7-QuickLook-Image")
        app.typeKey(.downArrow, modifierFlags: [])
        expectValue("B-Document.pdf", "Filename", window)
        XCTAssertTrue(preview.staticTexts["B-Document.pdf"].waitForExistence(timeout: 10))
        app.typeKey(.escape, modifierFlags: []); absent(preview)
        window.tables["fileTable"].staticTexts["B-Document.pdf"].click()
        expectValue("2", "Page count", window)
        expectValue("B-Document.pdf", "Filename", window)
        app.menuBars.menuBarItems["File"].click(); app.menuItems["Quick Look"].click()
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertTrue(preview.staticTexts["B-Document.pdf"].waitForExistence(timeout: 10))
        screenshot(preview, "Phase7-QuickLook-PDF")
        app.typeKey(.space, modifierFlags: []); absent(preview)
        // A path editor keeps its normal Space behavior rather than opening Quick Look.
        let path = window.textFields["folderPath"]
        path.click(); path.typeKey(.space, modifierFlags: [])
        XCTAssertFalse(preview.exists)
        XCTAssertTrue((path.value as? String)?.contains(" ") == true)
        window.tables["fileTable"].staticTexts["C-Text.txt"].click(); expectValue("C-Text.txt", "Filename", window)
        XCTAssertFalse(window.staticTexts["inspector-Page count"].exists)
        app.typeKey("i", modifierFlags: .command)
        XCTAssertFalse(window.scrollViews["fileInspector"].exists)
    }

    func testInspectorFollowsActivePaneAndRestoresVisibilityInDarkAppearance() throws {
        let root = try fixtures(), app = launch("dark")
        let firstID = app.windows.firstMatch.identifier
        let first = app.windows.matching(identifier: firstID).firstMatch
        app.typeKey("o", modifierFlags: [.command, .shift]); select(root, first, app)
        XCTAssertTrue(first.staticTexts["A-Image.png"].waitForExistence(timeout: 15))
        first.staticTexts["A-Image.png"].click(); app.typeKey("i", modifierFlags: .command)
        expectValue("32", "Width (pixels)", first)
        app.typeKey("2", modifierFlags: .command)
        first.buttons["activatePane2"].click()
        XCTAssertTrue(first.staticTexts["Select an item in the active pane to inspect it."].waitForExistence(timeout: 10))
        app.typeKey("o", modifierFlags: [.command, .shift]); select(root, first, app)
        let secondPane = first.descendants(matching: .any).matching(identifier: "pane-2").firstMatch
        XCTAssertTrue(secondPane.staticTexts["B-Document.pdf"].waitForExistence(timeout: 15)); secondPane.staticTexts["B-Document.pdf"].click()
        expectValue("2", "Page count", first)
        first.buttons["activatePane1"].click(); expectValue("A-Image.png", "Filename", first)
        screenshot(first, "Phase7-Inspector-Panes-Dark")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.windows.element(boundBy: 1).waitForExistence(timeout: 10))
        // New Workspaces use the approved Documents default; the legacy preview scenario then chooses one pane.
        let second = app.windows.matching(NSPredicate(format: "identifier != %@", firstID)).firstMatch
        XCTAssertTrue(second.scrollViews["fileInspector"].exists)
        app.prepareLegacyBrowserLayout()
        app.typeKey("o", modifierFlags: [.command, .shift]); select(root, second, app)
        let text = second.tables["fileTable"].staticTexts["C-Text.txt"]
        XCTAssertTrue(text.waitForExistence(timeout: 15)); text.click()
        app.typeKey(.space, modifierFlags: [])
        let preview = app.windows["quickLookPanel"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertTrue(preview.staticTexts["C-Text.txt"].waitForExistence(timeout: 10))
        screenshot(preview, "Phase7-QuickLook-Second-Window")
        app.typeKey(.escape, modifierFlags: []); absent(preview)
        // Normal Quit awaits the same archive writer used in production.
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate()
        XCTAssertTrue(app.windows.matching(identifier: firstID).firstMatch.waitForExistence(timeout: 15))
        let restored = app.windows.matching(identifier: firstID).firstMatch
        XCTAssertTrue(restored.scrollViews["fileInspector"].exists)
        // Selections are deliberately session-only; no stale previous metadata.
        XCTAssertTrue(restored.staticTexts["Select an item in the active pane to inspect it."].exists)
    }

    private func fixtures() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinder-PreviewUI-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true); fixture = root
        let context = try XCTUnwrap(CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(gray: 0.5, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 32, height: 16))
        let output = try XCTUnwrap(CGImageDestinationCreateWithURL(root.appendingPathComponent("A-Image.png") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, try XCTUnwrap(context.makeImage()), nil); XCTAssertTrue(CGImageDestinationFinalize(output))
        var box = CGRect(x: 0, y: 0, width: 300, height: 400)
        let pdf = try XCTUnwrap(CGContext(root.appendingPathComponent("B-Document.pdf") as CFURL, mediaBox: &box, nil))
        for _ in 0..<2 { pdf.beginPDFPage(nil); pdf.setFillColor(CGColor(gray: 0.7, alpha: 1)); pdf.fill(CGRect(x: 30, y: 30, width: 100, height: 100)); pdf.endPDFPage() }
        pdf.closePDF()
        try Data("Synthetic Quick Look and Inspector test".utf8).write(to: root.appendingPathComponent("C-Text.txt"))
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
