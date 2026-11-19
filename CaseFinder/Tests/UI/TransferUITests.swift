import AppKit
import XCTest

@MainActor
final class TransferUITests: XCTestCase {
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
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "Transfer-AX"; tree.lifetime = .keepAlways; add(tree)
            app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        NSPasteboard.general.clearContents(); if !clipboard.isEmpty { NSPasteboard.general.writeObjects(clipboard) }
        try await super.tearDown()
    }

    func testLargeConcurrentCopiesKeepWindowResponsiveAndCompleteWithActualBytes() throws {
        let (app, window, source, destination) = try launch(appearance: "light", count: 3, bytes: 8 * 1024 * 1024 * 1024)
        open(source, window, app)
        window.tables["fileTable"].click(); app.typeKey("a", modifierFlags: .command)
        command("Copy To…", app); choose(destination, window, app)
        let statuses = window.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'transferStatus-'"))
        let running = statuses.matching(NSPredicate(format: "value == 'Running' OR label == 'Running'"))
        expectation(for: NSPredicate { _, _ in running.count == 2 }, evaluatedWith: window)
        waitForExpectations(timeout: 20)
        let bytes = window.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'transferBytes-'"))
        XCTAssertTrue(bytes.firstMatch.waitForExistence(timeout: 10))
        // A native toolbar action must complete while streams remain active.
        window.buttons["toggleInspector"].click()
        XCTAssertTrue(window.staticTexts["Inspector"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(running.count, 0)
        screenshot(window, "Phase10-Concurrent-Light")
        expectation(for: NSPredicate { _, _ in
            statuses.matching(NSPredicate(format: "value == 'Completed' OR label == 'Completed'")).count == 3
        }, evaluatedWith: window)
        waitForExpectations(timeout: 180)
        for name in ["A.bin", "B.bin", "C.bin"] {
            let copied = destination.appendingPathComponent(name)
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: copied.path)[.size] as? Int64, 8 * 1024 * 1024 * 1024)
            let reader = try FileHandle(forReadingFrom: copied); defer { try? reader.close() }
            XCTAssertEqual(try reader.read(upToCount: 3), Data("abc".utf8))
            try reader.seek(toOffset: 8 * 1024 * 1024 * 1024 - 3)
            XCTAssertEqual(try reader.read(upToCount: 3), Data("end".utf8))
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.appendingPathComponent(name).path))
        }
        XCTAssertTrue(window.staticTexts["3 completed, 0 skipped."].waitForExistence(timeout: 10))
        window.buttons["clearCompletedTransfers"].click()
        XCTAssertEqual(statuses.count, 0)
        window.buttons["hideTransferQueue"].click()
        app.menuBars.menuBarItems["View"].click(); app.menuItems["Show Transfer Queue"].click()
        XCTAssertTrue(window.buttons["clearCompletedTransfers"].waitForExistence(timeout: 5))
        let windowID = window.identifier
        app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch(); app.activate()
        let restored = app.windows.matching(identifier: windowID).firstMatch
        // An empty restored queue opens as the collapsed drawer strip; Details shows the queue.
        XCTAssertTrue(restored.buttons["hideTransferQueue"].waitForExistence(timeout: 15))
        XCTAssertFalse(restored.buttons["clearCompletedTransfers"].exists)
        restored.buttons["toggleDrawerDetails"].click()
        XCTAssertTrue(restored.buttons["clearCompletedTransfers"].waitForExistence(timeout: 5))
        XCTAssertFalse(restored.buttons["clearCompletedTransfers"].isEnabled)
        XCTAssertEqual(restored.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'transferStatus-'")).count, 0)
    }

    func testCancelRunningCopyThenRetryAndConflictKeepsBothInDarkAppearance() throws {
        let (app, window, source, destination) = try launch(appearance: "dark", count: 1, bytes: 8 * 1024 * 1024 * 1024)
        open(source, window, app)
        window.tables["fileTable"].staticTexts["A.bin"].click()
        command("Copy To…", app); choose(destination, window, app)
        let cancel = window.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cancelTransfer-'")).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10)); cancel.click()
        let retry = window.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'retryTransfer-'")).firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("A.bin").path))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
        // Retry must resolve a newly-created conflict afresh.
        try Data("existing".utf8).write(to: destination.appendingPathComponent("A.bin"))
        retry.click()
        XCTAssertTrue(window.buttons["Keep Both"].waitForExistence(timeout: 10)); window.buttons["Keep Both"].click()
        let complete = window.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'transferStatus-' AND (value == 'Completed' OR label == 'Completed')"))
        XCTAssertTrue(complete.firstMatch.waitForExistence(timeout: 120))
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("A.bin")), Data("existing".utf8))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: destination.appendingPathComponent("A copy.bin").path)[.size] as? Int64, 8 * 1024 * 1024 * 1024)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.appendingPathComponent("A.bin").path))
        screenshot(window, "Phase10-Retry-Dark")
    }

    private func launch(appearance: String, count: Int, bytes: UInt64) throws -> (XCUIApplication, XCUIElement, URL, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CaseFinderTransferUI-\(UUID().uuidString)"); self.root = root
        let source = root.appendingPathComponent("Source"), destination = root.appendingPathComponent("Destination")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for name in ["A.bin", "B.bin", "C.bin"].prefix(count) {
            let url = source.appendingPathComponent(name); try Data("abc".utf8).write(to: url)
            let writer = try FileHandle(forWritingTo: url)
            try writer.truncate(atOffset: bytes); try writer.seek(toOffset: bytes - 3); try writer.write(contentsOf: Data("end".utf8)); try writer.close()
        }
        let app = XCUIApplication(); self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launch(); app.activate(); app.prepareLegacyBrowserLayout(); XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        return (app, app.windows.matching(identifier: app.windows.firstMatch.identifier).firstMatch, source, destination)
    }
    private func open(_ url: URL, _ window: XCUIElement, _ app: XCUIApplication) {
        app.activate(); app.typeKey("o", modifierFlags: [.command, .shift]); choose(url, window, app)
        XCTAssertTrue(window.tables["fileTable"].staticTexts["A.bin"].waitForExistence(timeout: 15))
    }
    private func command(_ title: String, _ app: XCUIApplication) {
        app.activate(); app.menuBars.menuBarItems["File"].click()
        let item = app.menuItems[title]; XCTAssertTrue(item.isEnabled); item.click()
        if item.isHittable { app.typeKey(.return, modifierFlags: []) }
    }
    private func choose(_ url: URL, _ window: XCUIElement, _ app: XCUIApplication) {
        let panel = window.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15)); app.typeKey("g", modifierFlags: [.command, .shift])
        let field = app.textFields["PathTextField"]; XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.click(); field.typeKey("a", modifierFlags: .command)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.path + "/", forType: .string)
        field.typeKey("v", modifierFlags: .command); field.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: field); waitForExpectations(timeout: 15)
        panel.buttons["OKButton"].click()
    }
    private func screenshot(_ window: XCUIElement, _ name: String) {
        let item = XCTAttachment(screenshot: window.screenshot()); item.name = name; item.lifetime = .keepAlways; add(item)
    }
}
