import XCTest

@MainActor
final class FoundationUITests: XCTestCase {
    func testLaunchInLightAppearance() {
        assertLaunch(appearance: "Light")
    }

    func testLaunchInDarkAppearance() {
        assertLaunch(appearance: "Dark")
    }

    func testSettingsMenuAndLoggingPreference() {
        assertSettings(appearance: "Light")
    }

    func testSettingsInDarkAppearance() {
        assertSettings(appearance: "Dark")
    }

    private func assertSettings(appearance: String) {
        withApplication { app in
            app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance.lowercased()
            app.launch()
            app.activate()
            XCTAssertTrue(app.windows["CaseFinder"].waitForExistence(timeout: 10))
            app.typeKey(",", modifierFlags: .command)

            let diagnostics = app.descendants(matching: .any).matching(identifier: "settingsSection-diagnostics").firstMatch
            XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
            diagnostics.click()

            let picker = app.popUpButtons["loggingLevelPicker"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            let original = picker.value as? String ?? "Info"
            defer {
                if picker.exists {
                    picker.click()
                    app.menuItems[original].click()
                }
            }
            let replacement = original == "Error" ? "Debug" : "Error"
            app.activate()
            picker.click()
            XCTAssertTrue(app.menuItems[replacement].waitForExistence(timeout: 5))
            app.menuItems[replacement].click()
            XCTAssertEqual(picker.value as? String, replacement)
            let settingsWindow = app.windows.containing(.popUpButton, identifier: "loggingLevelPicker").firstMatch
            attachScreenshot(element: settingsWindow, name: "Settings-\(appearance)")
        }
    }

    func testMainWindowCommandAndNativeCloseLifecycle() {
        withApplication { app in
            app.launch()
            let window = app.windows["CaseFinder"]
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            app.menuBars.menuBarItems["File"].click()
            app.menuItems["Show Main Window"].click()
            XCTAssertTrue(window.waitForExistence(timeout: 5))
            XCTAssertEqual(app.windows.matching(identifier: "CaseFinder").count, 1)

            // A primary singleton Window quits its app when its last window closes.
            app.typeKey("w", modifierFlags: .command)
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
            app.launch()
            XCTAssertTrue(window.waitForExistence(timeout: 10))
        }
    }

    private func assertLaunch(appearance: String) {
        withApplication { app in
            app.launchEnvironment["CASEFINDER_UI_TEST_APPEARANCE"] = appearance.lowercased()
            app.launch()
            XCTAssertTrue(app.windows["CaseFinder"].waitForExistence(timeout: 10))
            XCTAssertEqual(app.buttons.matching(identifier: "openFolderButton").count, 2)
            XCTAssertTrue(app.scrollViews["fileInspector"].exists)
            XCTAssertTrue(app.buttons["hideShelf"].exists)
            XCTAssertTrue(app.menuBars.menuBarItems["File"].exists)
            XCTAssertTrue(app.menuBars.menuBarItems["Edit"].exists)
            XCTAssertTrue(app.menuBars.menuBarItems["Window"].exists)
            attachScreenshot(element: app.windows["CaseFinder"], name: "MainWindow-\(appearance)")
        }
    }

    private func withApplication(_ body: (XCUIApplication) -> Void) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        defer { app.terminate() }
        body(app)
    }

    private func attachScreenshot(element: XCUIElement, name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
final class SettingsUITests: XCTestCase {
    func testGroupedNavigationNativeMenusAndLightDarkAppearance() {
        withApplication { app in
            openSettings(app)
            XCTAssertTrue(app.popUpButtons["defaultWorkspaceLayout"].exists)
            attach(app, "Settings-General-Light")
            for section in ["appearance", "operations", "storage", "search", "shortcuts", "diagnostics", "general"] {
                select(section, app)
                XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "settingsSection-" + section).firstMatch.exists)
            }
            select("appearance", app)
            let dark = app.radioButtons["Tối"]
            XCTAssertTrue(dark.waitForExistence(timeout: 5)); dark.click()
            assertChecked(dark, true)
            select("operations", app)
            XCTAssertTrue(app.checkBoxes["verifyRegularCopies"].exists)
            XCTAssertTrue(app.staticTexts["Luôn xác nhận"].exists)
            attach(app, "Settings-Operations-Dark")
            app.menuBars.menuBarItems["File"].click()
            XCTAssertFalse(app.menuItems["New Folder…"].isEnabled)
            app.typeKey(.escape, modifierFlags: [])
            select("appearance", app); app.radioButtons["Hệ thống"].click()
        }
    }

    func testDefaultsPersistAndOnlyNewWorkspacesAdoptThem() {
        withApplication { app in
            openSettings(app)
            choose("defaultWorkspaceLayout", "Đối chiếu · 4 pane", app)
            app.checkBoxes["defaultInspectorVisible"].click(); app.checkBoxes["defaultShelfVisible"].click()
            select("appearance", app)
            choose("defaultBrowserViewMode", "Biểu tượng", app)
            app.checkBoxes["defaultShowHiddenFiles"].click()
            select("storage", app); choose("defaultStoragePolicy", "Unrestricted", app)
            select("search", app); choose("defaultSearchMode", "Văn bản & OCR đã lập chỉ mục", app)
            app.typeKey("w", modifierFlags: .command)
            XCTAssertTrue(pane(2, app).exists && !pane(3, app).exists)
            XCTAssertTrue(app.scrollViews["fileInspector"].exists && app.buttons["hideShelf"].exists)
            app.menuBars.menuBarItems["Workspace"].click(); app.menuItems["New Workspace…"].click()
            let name = app.textFields["workspaceName"]
            XCTAssertTrue(name.waitForExistence(timeout: 5)); name.click(); name.typeKey("a", modifierFlags: .command); name.typeText("Settings Fixture")
            app.buttons["Save"].click()
            XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
            XCTAssertFalse(app.scrollViews["fileInspector"].exists || app.buttons["hideShelf"].exists)
            XCTAssertTrue(app.staticTexts["Unrestricted"].firstMatch.exists)
            app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
            app.launch(); app.activate(); XCTAssertTrue(pane(4, app).waitForExistence(timeout: 15))
            openSettings(app)
            XCTAssertEqual(app.popUpButtons["defaultWorkspaceLayout"].value as? String, "Đối chiếu · 4 pane")
            assertChecked(app.checkBoxes["defaultInspectorVisible"], false)
            select("appearance", app)
            XCTAssertEqual(app.popUpButtons["defaultBrowserViewMode"].value as? String, "Biểu tượng")
            assertChecked(app.checkBoxes["defaultShowHiddenFiles"], true)
            app.typeKey("w", modifierFlags: .command)
            let old = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workspace-' AND label == 'Workspace'")).firstMatch
            XCTAssertTrue(old.exists); old.click()
            XCTAssertTrue(pane(2, app).waitForExistence(timeout: 10) && !pane(3, app).exists)
            XCTAssertTrue(app.scrollViews["fileInspector"].exists && app.buttons["hideShelf"].exists)
            app.typeKey("f", modifierFlags: [.command, .control])
            XCTAssertTrue(app.radioButtons["Indexed Text & OCR"].waitForExistence(timeout: 10))
            assertChecked(app.radioButtons["Indexed Text & OCR"], true)
            app.buttons["closeWorkspaceSearch"].click()
        }
    }

    func testDisablingRestoreOpensAnEmptyWorkspaceAndKeepsSavedWorkspaces() {
        withApplication { app in
            app.typeKey("4", modifierFlags: .command)
            XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
            openSettings(app); app.checkBoxes["restorePreviousSession"].click()
            app.typeKey("w", modifierFlags: .command)
            app.typeKey("q", modifierFlags: .command); XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
            app.launch(); app.activate()
            XCTAssertTrue(pane(2, app).waitForExistence(timeout: 15) && !pane(3, app).exists)
            let old = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workspace-' AND label == 'Workspace'")).firstMatch
            XCTAssertTrue(old.exists); old.click()
            XCTAssertTrue(pane(4, app).waitForExistence(timeout: 10))
        }
    }

    private func withApplication(_ body: (XCUIApplication) -> Void) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launchEnvironment["CASEFINDER_UI_TEST_WORKSPACE_ID"] = UUID().uuidString
        defer { app.terminate() }
        app.launch(); app.activate()
        XCTAssertTrue(pane(2, app).waitForExistence(timeout: 15))
        body(app)
    }
    private func openSettings(_ app: XCUIApplication) {
        app.activate(); app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "settingsSection-general").firstMatch.waitForExistence(timeout: 10))
    }
    private func select(_ section: String, _ app: XCUIApplication) {
        let row = app.descendants(matching: .any).matching(identifier: "settingsSection-" + section).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5)); row.click()
    }
    private func choose(_ id: String, _ value: String, _ app: XCUIApplication) {
        let picker = app.popUpButtons[id]
        XCTAssertTrue(picker.waitForExistence(timeout: 5)); picker.click()
        let item = picker.menuItems[value]
        XCTAssertTrue(item.waitForExistence(timeout: 5)); item.click()
    }
    private func assertChecked(_ element: XCUIElement, _ expected: Bool) {
        if let number = element.value as? NSNumber { XCTAssertEqual(number.boolValue, expected) }
        else if let text = element.value as? String { XCTAssertEqual(text, expected ? "1" : "0") }
        else { XCTFail("Expected a native Boolean control value; received \(String(describing: element.value))") }
    }
    private func pane(_ number: Int, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "pane-\(number)").firstMatch
    }
    private func attach(_ app: XCUIApplication, _ name: String) {
        let settings = app.windows.containing(.any, identifier: "settingsSection-general").firstMatch
        let shot = XCTAttachment(screenshot: settings.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
}
