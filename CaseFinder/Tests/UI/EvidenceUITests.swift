import AppKit
import XCTest

@MainActor
final class EvidenceUITests: XCTestCase {
    private var app: XCUIApplication?
    private var root: URL?
    private var clipboard: [NSPasteboardItem] = []

    override func setUp() async throws {
        try await super.setUp(); continueAfterFailure = false
        clipboard = NSPasteboard.general.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
    }
    override func tearDown() async throws {
        if let app, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "Evidence-AX"; tree.lifetime = .keepAlways; add(tree)
            app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        NSPasteboard.general.clearContents(); if !clipboard.isEmpty { NSPasteboard.general.writeObjects(clipboard) }
        try await super.tearDown()
    }

    func testReadOnlyCommandsCopyVerificationAndTxtCsvReportsInLightAppearance() throws {
        let (app, source, destination) = try launch("light")
        let windowID = app.windows.firstMatch.identifier
        let window = app.windows.matching(identifier: windowID).firstMatch
        open(source, window, app)
        fileCommand("Mark Current Folder as Evidence Source", app)
        XCTAssertTrue(window.staticTexts["evidenceReadOnly"].waitForExistence(timeout: 10))
        window.tables["fileTable"].staticTexts["Vector.txt"].click()
        app.menuBars.menuBarItems["File"].click()
        for name in ["Rename…", "Duplicate", "Move To…", "Move to Trash…", "New Folder…"] { XCTAssertFalse(app.menuItems[name].isEnabled) }
        XCTAssertTrue(app.menuItems["Copy To…"].isEnabled && app.menuItems["Copy as Evidence…"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("c", modifierFlags: .command)
        expectation(for: NSPredicate { _, _ in
            let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            return urls == [source.appendingPathComponent("Vector.txt")]
        }, evaluatedWith: NSPasteboard.general)
        waitForExpectations(timeout: 5)
        let beforeCut = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        XCTAssertEqual(beforeCut, [source.appendingPathComponent("Vector.txt")])
        app.typeKey("x", modifierFlags: .command)
        let afterCut = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        XCTAssertEqual(afterCut, beforeCut)
        app.menuBars.menuBarItems["Edit"].click()
        XCTAssertFalse(app.menuItems["Cut"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("v", modifierFlags: .command)
        XCTAssertFalse(window.buttons["Keep Both"].exists)
        fileCommand("Copy as Evidence…", app); chooseFolder(destination, window, app)
        let result = window.staticTexts["verificationResult"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        expectText(result, contains: "VERIFIED")
        XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent("Vector.txt")), Data("abc".utf8))
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("Vector.txt")), Data("abc".utf8))
        for format in ["TXT", "CSV"] {
            window.buttons["exportVerification" + format].click()
            let panel = window.descendants(matching: .any).matching(identifier: "save-panel").firstMatch
            XCTAssertTrue(panel.waitForExistence(timeout: 10))
            let reportFolder = source.deletingLastPathComponent().appendingPathComponent("Reports" + format)
            goTo(reportFolder, app)
            panel.buttons["OKButton"].click()
            let url = reportFolder.appendingPathComponent("Verification Report." + format.lowercased())
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: url.path) }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
            let report = try String(contentsOf: url, encoding: .utf8)
            XCTAssertTrue(report.contains("VERIFIED") && report.contains("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"))
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
        }
        screenshot(window, "Phase9-Evidence-Light")
    }

    func testProtectedDragCopiesAndProtectionRestoresAcrossWindowsInDarkAppearance() throws {
        let (app, source, destination) = try launch("dark")
        let firstID = app.windows.firstMatch.identifier
        let window = app.windows.matching(identifier: firstID).firstMatch
        open(source, window, app); fileCommand("Mark Current Folder as Evidence Source", app)
        XCTAssertTrue(window.staticTexts["evidenceReadOnly"].waitForExistence(timeout: 10))
        app.typeKey("2", modifierFlags: .command)
        window.buttons["activatePane2"].click(); open(destination, window, app)
        let firstPane = window.descendants(matching: .any).matching(identifier: "pane-1").firstMatch
        let secondPane = window.descendants(matching: .any).matching(identifier: "pane-2").firstMatch
        let file = firstPane.tables["fileTable"].staticTexts["Vector.txt"]
        file.click(); Thread.sleep(forTimeInterval: NSEvent.doubleClickInterval + 0.1)
        file.click(forDuration: 0.3, thenDragTo: secondPane.tables["fileTable"], withVelocity: .slow, thenHoldForDuration: 1.5)
        XCTAssertTrue(secondPane.staticTexts["Vector.txt"].waitForExistence(timeout: 15))
        XCTAssertEqual(try Data(contentsOf: source.appendingPathComponent("Vector.txt")), Data("abc".utf8))
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("Vector.txt")), Data("abc".utf8))
        app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate()
        XCTAssertTrue(app.windows.matching(identifier: firstID).firstMatch.staticTexts["evidenceReadOnly"].waitForExistence(timeout: 15))
        app.typeKey("n", modifierFlags: .command)
        let second = app.windows.matching(NSPredicate(format: "identifier != %@", firstID)).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10)); open(source, second, app)
        XCTAssertTrue(second.staticTexts["evidenceReadOnly"].waitForExistence(timeout: 10))
        second.tables["fileTable"].staticTexts["Vector.txt"].click()
        app.menuBars.menuBarItems["File"].click(); XCTAssertFalse(app.menuItems["Rename…"].isEnabled)
        app.menuItems["Evidence Sources"].hover()
        selectEvidenceRemoval(source, app)
        XCTAssertTrue(second.buttons["Remove Protection"].waitForExistence(timeout: 10))
        second.buttons["Cancel"].click()
        XCTAssertTrue(second.staticTexts["evidenceReadOnly"].exists)
        app.menuBars.menuBarItems["File"].click(); app.menuItems["Evidence Sources"].hover()
        selectEvidenceRemoval(source, app); second.buttons["Remove Protection"].click()
        absent(second.staticTexts["evidenceReadOnly"])
        app.menuBars.menuBarItems["Window"].click(); app.menuItems[window.title].click()
        XCTAssertFalse(window.staticTexts["evidenceReadOnly"].exists)
        screenshot(window, "Phase9-Evidence-Dark-MultiplePanes")
    }

    func testCancellationDoesNotClaimVerifiedOrCreateDestination() throws {
        let (app, source, destination) = try launch("dark", large: true)
        let windowID = app.windows.firstMatch.identifier
        let window = app.windows.matching(identifier: windowID).firstMatch
        open(source, window, app)
        window.tables["fileTable"].staticTexts["Large.bin"].click()
        fileCommand("Copy as Evidence…", app); chooseFolder(destination, window, app)
        let cancel = window.buttons["cancelVerification"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10)); cancel.click()
        let result = window.staticTexts["verificationResult"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15)); expectText(result, contains: "CANCELLED")
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("Large.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.appendingPathComponent("Large.bin").path))
    }

    private func launch(_ appearance: String, large: Bool = false) throws -> (XCUIApplication, URL, URL) {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("CaseFinder-EvidenceUI-\(UUID())")
        self.root = root
        let source = root.appendingPathComponent("Source"), destination = root.appendingPathComponent("Destination")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for format in ["TXT", "CSV"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent("Reports" + format), withIntermediateDirectories: true)
        }
        try Data("abc".utf8).write(to: source.appendingPathComponent("Vector.txt"))
        if large {
            let url = source.appendingPathComponent("Large.bin"); try Data().write(to: url)
            let writer = try FileHandle(forWritingTo: url); try writer.truncate(atOffset: 128 * 1024 * 1024 * 1024); try writer.close()
        }
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        return (app, source, destination)
    }
    private func selectEvidenceRemoval(_ source: URL, _ app: XCUIApplication) {
        let item = app.menuItems.matching(NSPredicate(format: "title == %@", "Remove Protection: " + source.path)).firstMatch
        XCTAssertTrue(item.isEnabled)
        item.click()
        // Native XCTest can end a submenu click after hover. Commit only while
        // that exact enabled item is still visible; keep all dialog assertions.
        if item.isHittable { app.typeKey(.return, modifierFlags: []) }
    }

    private func fileCommand(_ title: String, _ app: XCUIApplication) {
        app.activate(); app.menuBars.menuBarItems["File"].click()
        let item = app.menuItems[title]
        XCTAssertTrue(item.isEnabled)
        item.click()
        // XCTest may stop after hovering a native menu item when another app
        // interrupts event delivery. Commit only if that same menu stays open.
        if item.isHittable { app.typeKey(.return, modifierFlags: []) }
    }
    private func open(_ url: URL, _ window: XCUIElement, _ app: XCUIApplication) {
        app.typeKey("o", modifierFlags: [.command, .shift]); chooseFolder(url, window, app)
        let fields = window.textFields.matching(identifier: "folderPath")
        let predicate = NSPredicate { _, _ in fields.allElementsBoundByIndex.contains { ($0.value as? String) == url.path } }
        expectation(for: predicate, evaluatedWith: window); waitForExpectations(timeout: 15)
    }
    private func chooseFolder(_ url: URL, _ window: XCUIElement, _ app: XCUIApplication) {
        let panel = window.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15)); goTo(url, app); panel.buttons["OKButton"].click()
    }
    private func goTo(_ url: URL, _ app: XCUIApplication) {
        app.activate(); app.typeKey("g", modifierFlags: [.command, .shift])
        let field = app.textFields["PathTextField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.click(); field.typeKey("a", modifierFlags: .command)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.path + "/", forType: .string)
        field.typeKey("v", modifierFlags: .command); field.typeKey(.return, modifierFlags: []); absent(field)
    }
    private func absent(_ element: XCUIElement) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element); waitForExpectations(timeout: 15)
    }
    private func expectText(_ element: XCUIElement, contains value: String) {
        expectation(for: NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", value, value), evaluatedWith: element); waitForExpectations(timeout: 15)
    }
    private func screenshot(_ window: XCUIElement, _ name: String) {
        let item = XCTAttachment(screenshot: window.screenshot()); item.name = name; item.lifetime = .keepAlways; add(item)
    }
}
