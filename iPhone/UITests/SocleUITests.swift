import XCTest

/// Settings, About and Help in several languages, light and dark, on iPhone and iPad.
final class SocleUITests: XCTestCase {
    private let server = FakePlex()
    private var app: XCUIApplication!

    private struct Words {
        let settings, signOut, cancel, help, about, export, language, search: String
    }

    private static let words = [
        "fr": Words(settings: "Réglages", signOut: "Se déconnecter", cancel: "Annuler", help: "Aide", about: "À propos",
                    export: "Exporter le journal…", language: "Langue", search: "journal"),
        "de": Words(settings: "Einstellungen", signOut: "Abmelden", cancel: "Abbrechen", help: "Hilfe", about: "Über",
                    export: "Protokoll exportieren …", language: "Sprache", search: "Protokoll"),
        "nl": Words(settings: "Instellingen", signOut: "Log uit", cancel: "Annuleer", help: "Help", about: "Over",
                    export: "Logboek exporteren…", language: "Taal", search: "logboek"),
        "es": Words(settings: "Ajustes", signOut: "Cerrar sesión", cancel: "Cancelar", help: "Ayuda", about: "Acerca de",
                    export: "Exportar registro…", language: "Idioma", search: "registro"),
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
        try server.start()
        // iPad in landscape: every tab fits in the top bar.
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        app = XCUIApplication()
    }

    override func tearDown() {
        app.terminate()
        server.stop()
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func wait(_ element: XCUIElement, _ timeout: TimeInterval = 20,
                      file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        if !element.waitForExistence(timeout: timeout) { shot("failure") }
        XCTAssertTrue(element.exists, "missing \(element)", file: file, line: line)
        return element
    }

    /// Lazy lists only hold what is near the screen: scroll until the element can be touched.
    private func reach(_ element: XCUIElement) -> XCUIElement {
        for _ in 0..<6 where !(element.exists && element.isHittable) { app.swipeUp() }
        return wait(element)
    }

    private func row(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    private func tour(_ language: String, _ theme: String) {
        let w = Self.words[language]!
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-theme.appearance", theme]
        app.launchEnvironment = ["SPECTRA_TEST_PLEX_TV": FakePlex.base, "SPECTRA_TEST_NOLOCK": "1",
                                 "SPECTRA_TEST_RESET": "1", "SPECTRA_TEST_TOKEN": "test-token"]
        app.launch()
        let name = "socle-\(language)-\(theme)"

        _ = wait(row("album.Glass Rooms"), 30)
        shot("\(name)-1-library")
        app.openTab(w.settings)
        _ = wait(app.staticTexts["Test server"])
        shot("\(name)-2-settings")

        app.buttons[w.signOut].firstMatch.tap()
        _ = wait(app.alerts.firstMatch)
        shot("\(name)-3-sign-out")
        app.alerts.buttons[w.cancel].tap()

        let help = reach(row("help"))
        XCTAssertTrue(row("language").exists || app.buttons[w.language].exists, "no language row")
        shot("\(name)-4-settings-end")
        help.tap()
        _ = wait(app.searchFields.firstMatch)
        shot("\(name)-5-help")
        for page in 2...4 { app.swipeUp(); shot("\(name)-5-help-\(page)") }
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText(w.search)
        _ = wait(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", w.search)).firstMatch)
        shot("\(name)-6-help-search")
        app.terminate()

        app.launchEnvironment["SPECTRA_TEST_RESET"] = "0"
        app.launch()
        _ = wait(row("album.Glass Rooms"), 30)
        app.openTab(w.settings)
        reach(row("about")).tap()
        _ = wait(app.buttons[w.export])
        shot("\(name)-7-about")
        back()
    }

    func testFrench() { tour("fr", "light"); tour("fr", "dark") }
    func testGerman() { tour("de", "light"); tour("de", "dark") }
    func testDutchAndSpanish() { tour("nl", "light"); tour("es", "dark") }
}

extension XCUIApplication {
    /// iPhone: the tab bar. iPad: the tabs sit at the top, and those that do not fit are in the sidebar.
    func openTab(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let bar = tabBars.buttons[label].firstMatch
        if bar.waitForExistence(timeout: 5) { return bar.tap() }
        let top = buttons[label].firstMatch
        if top.exists, top.isHittable { return top.tap() }
        let toggle = buttons["ToggleSideBar"].firstMatch
        if toggle.exists, toggle.isHittable { toggle.tap() }
        let row = cells.containing(.staticText, identifier: label).firstMatch
        if row.waitForExistence(timeout: 5) { return row.tap() }
        XCTAssertTrue(top.waitForExistence(timeout: 5), "missing tab \(label)", file: file, line: line)
        top.tap()
    }
}
