import XCTest

/// Drives the app against `FakePlex`, one screenshot per main screen.
final class SpectraUITests: XCTestCase {
    private let server = FakePlex()
    private var app: XCUIApplication!

    /// `TEST_RUNNER_SPECTRA_LANG=en` runs the same tour in English.
    private var french: Bool { ProcessInfo.processInfo.environment["SPECTRA_LANG"] != "en" }
    private func t(_ en: String, _ fr: String) -> String { french ? fr : en }

    override func setUpWithError() throws {
        continueAfterFailure = true
        try server.start()
        app = XCUIApplication()
    }

    override func tearDown() {
        app.terminate()
        server.stop()
    }

    private func launch(reset: Bool = true, signedIn: Bool = true) {
        app.launchArguments = ["-AppleLanguages", french ? "(fr)" : "(en)", "-AppleLocale", french ? "fr_BE" : "en_GB"]
        app.launchEnvironment = ["SPECTRA_TEST_PLEX_TV": FakePlex.base, "SPECTRA_TEST_NOLOCK": "1",
                                 "SPECTRA_TEST_RESET": reset ? "1" : "0"]
        if signedIn { app.launchEnvironment["SPECTRA_TEST_TOKEN"] = "test-token" }
        app.launch()
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    @discardableResult
    private func wait(_ element: XCUIElement, _ timeout: TimeInterval = 20,
                      file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "missing \(element)", file: file, line: line)
        return element
    }

    private func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }
    private func any(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
    private func tab(_ en: String, _ fr: String) { app.openTab(t(en, fr)) }
    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    private var elapsed: Int {
        let parts = wait(app.staticTexts["elapsed"]).label.split(separator: ":").compactMap { Int($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    /// Waits for the position to move: the start depends on the machine's load.
    private func advances(past seconds: Int, within timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if elapsed > seconds { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    func testSignInWithTheLinkFlow() {
        launch(signedIn: false)
        wait(app.buttons["signIn"])
        shot("01-login")
        app.buttons["signIn"].tap()
        wait(app.buttons[t("Library", "Bibliothèque")].firstMatch, 40)
        wait(any("album.Glass Rooms"), 30)
    }

    func testTour() {
        launch()
        wait(any("album.Glass Rooms"), 30)
        shot("02-library")

        // Albums, one album, play it.
        button("Albums").tap()
        wait(any("album.Marées"))
        shot("03-albums")
        any("album.Glass Rooms").tap()
        wait(app.buttons["playAll"])
        shot("04-album")
        app.buttons["playAll"].tap()
        wait(app.buttons["miniPlayer"])
        shot("05-mini-player")

        // Full player: it really advances.
        tapWhenStill(app.buttons["miniPlayer"])
        wait(app.staticTexts["playerTitle"])
        XCTAssertEqual(app.staticTexts["playerTitle"].label, "First Light")
        XCTAssertTrue(advances(past: 1), "playback does not advance")
        app.buttons["love"].tap()
        app.buttons["repeat"].tap()
        app.buttons["shuffle"].tap()
        app.buttons["shuffle"].tap()
        shot("06-player")
        app.buttons["next"].tap()
        XCTAssertEqual(app.staticTexts["playerTitle"].label, "Corridor")
        app.buttons["playPause"].tap()
        let paused = elapsed
        Thread.sleep(forTimeInterval: 3)
        XCTAssertLessThanOrEqual(abs(elapsed - paused), 1, "pause does not hold")
        app.buttons["playPause"].tap()

        // Queue: remove the next song.
        app.buttons["queue"].tap()
        let following = wait(any("next.1103"))
        shot("07-queue")
        following.swipeLeft()
        button(t("Delete", "Supprimer")).tap()
        XCTAssertTrue(following.waitForNonExistence(timeout: 5))
        app.buttons["closeQueue"].tap()
        XCTAssertTrue(app.buttons["closeQueue"].waitForNonExistence(timeout: 5))

        // Background: the song goes on while the app is away.
        let before = elapsed
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 8)
        app.activate()
        wait(app.staticTexts["elapsed"])
        XCTAssertGreaterThanOrEqual(elapsed - before, 6, "playback stopped in the background")
        app.buttons["closePlayer"].tap()

        // Download the album and see it listed with its size.
        let download = app.buttons["downloadAlbum"]
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: download)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 10), .completed)
        download.tap()
        tab("Downloads", "Téléchargements")
        wait(app.staticTexts["downloadTotal"], 40)
        wait(app.staticTexts.matching(NSPredicate(format: "identifier == 'downloadTotal' AND label CONTAINS '4'")).firstMatch, 40)
        shot("08-downloads")
        app.buttons["removeAll"].tap()
        shot("09-remove-confirmation")
        // Beside the confirmation bubble, which sits at the top right.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.7)).tap()

        tab("Library", "Bibliothèque")
        back(); back()
        button(t("Artists", "Artistes")).tap()
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lumen Quartet'")).firstMatch)
        shot("10-artists")
        app.staticTexts["The Paper Harbours"].firstMatch.tap()
        wait(app.buttons["playAll"])
        shot("11-artist")
        back(); back()
        button(t("Songs", "Morceaux")).tap()
        wait(any("track.1101"))
        shot("12-songs")
        back()
        button("Genres").tap()
        wait(app.staticTexts["Folk"])
        shot("13-genres")
        back()

        tab("Playlists", "Listes")
        app.buttons["newPlaylist"].tap()
        let field = wait(app.alerts.textFields.firstMatch)
        field.typeText("Road")
        app.alerts.buttons[t("Create", "Créer")].tap()
        wait(app.staticTexts["Road"])
        shot("14-playlists")
        app.staticTexts["Sunday morning"].tap()
        wait(any("track.1101"))
        shot("15-server-playlist")
        back()
        app.staticTexts[t("Favourite Songs", "Morceaux favoris")].tap()
        wait(any("track.1101"))
        shot("16-favourites")
        back()

        tab("Settings", "Réglages")
        wait(app.staticTexts["Test server"])
        shot("17-settings")
        button("Last.fm").tap()
        shot("18-lastfm")
        back()
        button("Radio ♥").tap()
        shot("19-radio")
        back()
        app.swipeUp()
        button(t("Help", "Aide")).tap()
        shot("20-help")
        back()

        if app.tabBars.buttons.count > 0 { app.tabBars.buttons.element(boundBy: app.tabBars.buttons.count - 1).tap() }
        else { app.openTab(t("Search", "Recherche")) }
        let search = wait(app.searchFields.firstMatch)
        search.tap()
        search.typeText("harbour")
        wait(app.staticTexts["Harbour Town"])
        shot("21-search")
    }

    /// Touches the screen where the element is drawn, as a finger would. While a song plays,
    /// the simulator reports an infinite frame for the mini player now and then, and
    /// `element.tap()` fails on it. The test still fails if the touch opens nothing.
    private func tapWhenStill(_ element: XCUIElement) {
        wait(element)
        var last = CGRect.null
        for _ in 0..<40 {
            let frame = element.frame
            if frame.midX.isFinite, frame.midY.isFinite, frame.width > 0 {
                if frame == last { break }
                last = frame
            }
            usleep(250_000)
        }
        XCTAssertFalse(last.isNull, "the element never settled on screen")
        guard !last.isNull else { return }
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: last.midX, dy: last.midY)).tap()
    }

    /// Downloaded songs play with the server gone.
    func testOfflinePlayback() {
        launch()
        wait(any("album.Glass Rooms"), 30)
        button("Albums").tap()
        any("album.Marées").tap()
        wait(app.buttons["downloadAlbum"]).tap()
        wait(app.buttons["removeAlbum"], 40)
        app.terminate()
        server.stop()

        launch(reset: false)
        tab("Downloads", "Téléchargements")
        wait(app.staticTexts["Le quai"]).tap()
        tapWhenStill(app.buttons["miniPlayer"])
        XCTAssertTrue(advances(past: 1), "offline playback does not advance")
        shot("22-offline-player")
        app.buttons["closePlayer"].tap()
        tab("Library", "Bibliothèque")
        wait(any("album.Glass Rooms"))
        shot("23-offline-library")
    }
}
