import AppKit
import XCTest

@MainActor
final class WorkspaceUITests: XCTestCase {
    private var app: XCUIApplication?
    private var root: URL?

    override func tearDown() async throws {
        if let app, app.state != .notRunning {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Workspace-accessibility"; tree.lifetime = .keepAlways; add(tree)
            attach(app, name: "Workspace-final")
            app.terminate()
        }
        if let root { try? FileManager.default.removeItem(at: root) }
        app = nil; root = nil
        try await super.tearDown()
    }

    func testCreateRenameSwitchPolicyAndDeleteKeepsDocuments() throws {
        let (app, root) = try launch(appearance: "light")
        try open(root, app)
        app.typeKey("4", modifierFlags: .command)
        XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
        enter(root.appendingPathComponent("D"), number: 4, app)
        command("New Workspace…", app)
        name("Hồ sơ B", app)
        XCTAssertTrue(workspace("Hồ sơ B", app).waitForExistence(timeout: 10))
        XCTAssertTrue(pane(2, app).exists)
        XCTAssertTrue(app.scrollViews["fileInspector"].exists && app.buttons["hideShelf"].exists)
        XCTAssertTrue(app.staticTexts["Local Only"].firstMatch.exists)
        command("Rename Workspace…", app)
        name("B renamed", app)
        XCTAssertTrue(workspace("B renamed", app).waitForExistence(timeout: 5))
        app.menuBars.menuBarItems["Workspace"].click()
        app.menuItems["Storage Policy"].hover()
        XCTAssertTrue(app.menuItems["Unrestricted"].waitForExistence(timeout: 5))
        app.menuItems["Unrestricted"].click()
        XCTAssertTrue(app.staticTexts["Unrestricted"].firstMatch.waitForExistence(timeout: 5))
        workspace("Workspace", app).click()
        XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
        XCTAssertEqual(pane(4, app).textFields["folderPath"].value as? String, root.appendingPathComponent("D").path)
        XCTAssertTrue(app.staticTexts["Local Only"].firstMatch.exists)
        workspace("B renamed", app).click()
        command("Delete Workspace…", app)
        app.windows.buttons["Cancel"].click()
        XCTAssertTrue(workspace("B renamed", app).exists)
        command("Delete Workspace…", app)
        app.windows.buttons["Delete Workspace"].click()
        absent(workspace("B renamed", app))
        XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("D/D.txt"), encoding: .utf8), "payload-D")
        attach(app, name: "Phase4-Workspace-Light")
    }

    func testQuitAndRelaunchRestoresFourPathsActivePaneAndDividerProportions() throws {
        let (app, root) = try launch(appearance: "dark")
        try open(root, app)
        app.typeKey("4", modifierFlags: .command)
        XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
        for (index, directory) in ["A", "B", "C", "D"].enumerated() {
            enter(root.appendingPathComponent(directory), number: index + 1, app)
        }
        let dividers = app.descendants(matching: .splitter).allElementsBoundByIndex
        let initialColumns = ratio(app)
        let initialRows = rowRatio(app)
        let top = try XCTUnwrap(dividers.last { $0.frame.width <= 3 && $0.frame.height > 100 && $0.frame.midY < pane(3, app).textFields["folderPath"].frame.minY })
        drag(top, dx: 60, dy: 0, app)
        let row = try XCTUnwrap(app.descendants(matching: .splitter).allElementsBoundByIndex.last { $0.frame.height <= 3 && $0.frame.width > 250 })
        drag(row, dx: 0, dy: 25, app)
        let before = ratio(app)
        let rowsBefore = rowRatio(app)
        XCTAssertGreaterThan(before, initialColumns + 0.02)
        XCTAssertGreaterThan(rowsBefore, initialRows + 0.01)
        pane(4, app).buttons["activatePane4"].click()
        attach(app, name: "Phase4-Before-Quit-Dark")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        app.launch()
        XCTAssertTrue(pane(4, app).waitForExistence(timeout: 15))
        for (index, directory) in ["A", "B", "C", "D"].enumerated() {
            XCTAssertTrue(pane(index + 1, app).staticTexts["\(directory).txt"].waitForExistence(timeout: 10))
            XCTAssertEqual(pane(index + 1, app).textFields["folderPath"].value as? String, root.appendingPathComponent(directory).path)
        }
        XCTAssertTrue(pane(4, app).buttons["activatePane4"].label.contains("Active"))
        XCTAssertEqual(ratio(app), before, accuracy: 0.025)
        XCTAssertEqual(rowRatio(app), rowsBefore, accuracy: 0.025)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch.exists)
        attach(app, name: "Phase4-After-Relaunch-Dark")
    }

    func testUnavailableSavedFolderRemainsVisibleAndCanChooseFolderAgain() throws {
        let (app, root) = try launch(appearance: "light")
        try open(root, app)
        enter(root.appendingPathComponent("A"), number: 1, app)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        try FileManager.default.removeItem(at: root.appendingPathComponent("A"))
        app.launch()
        XCTAssertTrue(app.staticTexts["Unable to open A"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertEqual(pane(1, app).textFields["folderPath"].value as? String, root.appendingPathComponent("A").path)
        try open(root, app)
        XCTAssertTrue(pane(1, app).staticTexts["B"].waitForExistence(timeout: 10))
    }

    private func launch(appearance: String) throws -> (XCUIApplication, URL) {
        continueAfterFailure = false
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("CaseFinderWorkspaces-\(UUID().uuidString)")
        self.root = root
        for directory in ["A", "B", "C", "D"] {
            let url = root.appendingPathComponent(directory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("payload-\(directory)".utf8).write(to: url.appendingPathComponent("\(directory).txt"))
        }
        let app = XCUIApplication()
        self.app = app
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        app.launch(); app.prepareLegacyBrowserLayout()
        XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 10))
        app.activate()
        return (app, root)
    }

    private func workspace(_ name: String, _ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workspace-' AND label == %@", name)).firstMatch
    }
    private func pane(_ number: Int, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "pane-\(number)").firstMatch
    }
    private func command(_ title: String, _ app: XCUIApplication) {
        app.menuBars.menuBarItems["Workspace"].click()
        app.menuItems[title].click()
    }
    private func name(_ value: String, _ app: XCUIApplication) {
        let field = app.textFields["workspaceName"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click(); field.typeKey("a", modifierFlags: .command)
        paste(value, field)
        app.windows.buttons["Save"].click()
        absent(field)
    }
    private func enter(_ url: URL, number: Int, _ app: XCUIApplication) {
        let field = pane(number, app).textFields["folderPath"]
        field.click(); field.typeKey("a", modifierFlags: .command)
        paste(url.path, field); field.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(pane(number, app).staticTexts["\(url.lastPathComponent).txt"].waitForExistence(timeout: 10))
    }
    private func open(_ url: URL, _ app: XCUIApplication) throws {
        app.activate(); app.typeKey("o", modifierFlags: [.command, .shift])
        let panel = app.descendants(matching: .any).matching(identifier: "open-panel").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        app.typeKey("g", modifierFlags: [.command, .shift])
        let field = app.textFields["PathTextField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click(); field.typeKey("a", modifierFlags: .command)
        paste(url.path + "/", field); field.typeKey(.return, modifierFlags: [])
        absent(field)
        panel.buttons["OKButton"].click()
        XCTAssertTrue(pane(1, app).staticTexts["B"].waitForExistence(timeout: 10))
    }
    private func ratio(_ app: XCUIApplication) -> Double {
        let left = pane(1, app).textFields["folderPath"].frame
        let right = pane(2, app).textFields["folderPath"].frame
        return left.width / (right.maxX - left.minX)
    }
    private func rowRatio(_ app: XCUIApplication) -> Double {
        let row = app.descendants(matching: .splitter).allElementsBoundByIndex.last { $0.frame.height <= 3 && $0.frame.width > 250 }
        let top = pane(1, app).frame.minY
        let bottom = pane(3, app).frame.maxY
        return ((row?.frame.midY ?? top) - top) / (bottom - top)
    }
    private func drag(_ divider: XCUIElement, dx: CGFloat, dy: CGFloat, _ app: XCUIApplication) {
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: divider.frame.midX - window.frame.minX, dy: divider.frame.midY - window.frame.minY))
        start.click(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }
    private func absent(_ element: XCUIElement) {
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)], timeout: 10), .completed)
    }
    private func attach(_ app: XCUIApplication, name: String) {
        guard app.windows.firstMatch.exists else { return }
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func paste(_ value: String, _ field: XCUIElement) {
        let board = NSPasteboard.general
        let saved: [NSPasteboardItem] = board.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
        defer { board.clearContents(); if !saved.isEmpty { board.writeObjects(saved) } }
        board.clearContents(); board.setString(value, forType: .string)
        field.typeKey("v", modifierFlags: .command)
    }
}
