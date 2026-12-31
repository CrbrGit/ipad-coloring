import XCTest

/// Drives the real app. Screenshots are kept for review by eye.
@MainActor
final class ColoringUITests: XCTestCase {
    /// The sample with the fewest areas.
    private static let fox = "p-357ffa9d8f9e551c"

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    private var samples: String { Bundle(for: Self.self).path(forResource: "library", ofType: nil)! }

    private func launch(_ extra: [String] = [], language: String = "en", environment: [String: String] = [:], hasLibrary: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(\(language))", "-AppleLocale", language, "-sounds", "NO"] + extra
        app.launchEnvironment = environment
        if hasLibrary { app.launchEnvironment["COLORING_SAMPLES"] = samples }
        app.launch()
        return app
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ element: XCUIElement, within seconds: TimeInterval = 15) {
        XCTAssert(element.waitForExistence(timeout: seconds), "missing: \(element)")
        element.tap()
    }

    private func wait(_ text: String, within seconds: TimeInterval = 15, until condition: @escaping () -> Bool) {
        let end = Date.now.addingTimeInterval(seconds)
        while !condition(), Date.now < end { usleep(150_000) }
        XCTAssert(condition(), text)
    }

    /// Opens the smallest of the sample pictures, or the one with this id.
    private func open(_ app: XCUIApplication, _ picture: String = fox, start: Bool = true, shot: String? = nil) {
        let card = app.buttons["picture-\(picture)"]
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 30))
        for _ in 0..<6 where !card.isHittable { app.swipeUp() }
        tap(card)
        let button = app.buttons[start ? "start" : "continue"]
        XCTAssert(button.waitForExistence(timeout: 15))
        wait("the drawing is there") { button.isEnabled }
        if let shot { sleep(1); keep(shot) }
        button.tap()
        XCTAssert(app.buttons["back"].waitForExistence(timeout: 20))
    }

    private func percent(_ app: XCUIApplication) -> String { app.staticTexts["progress"].value as? String ?? "" }

    /// The areas left to colour, as VoiceOver reads them.
    private func areas(_ app: XCUIApplication) -> XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'area-'")) }

    /// Fills areas by touching their middle until the drawing is complete. The page brings each into view itself.
    private func finish(_ app: XCUIApplication, areas count: Int) {
        for _ in 0..<count {
            tap(app.buttons["hint"])
            usleep(700_000)
            tap(areas(app).firstMatch)
            usleep(400_000)
        }
    }

    // MARK: Tests

    func testByNumbersToTheEnd() {
        let app = launch(["-nearly-done", "-celebration", "confetti", "-showTimer", "YES"])
        open(app, shot: "setup")
        keep("page-nearly-done")
        finish(app, areas: 3)
        sleep(2)
        keep("replay")
        XCTAssert(app.buttons["done"].waitForExistence(timeout: 30))
        sleep(1)
        keep("message-confetti")
        app.buttons["done"].tap()
        openTab(app, "Finished")
        keep("gallery")
        tap(app.buttons["finished-\(Self.fox)"])
        wait("the picture can be shared") { app.buttons["share"].isEnabled }
        keep("finished-details")
        app.buttons["watch"].tap()
        sleep(3)
        keep("watch-again")
        tap(app.buttons["again"])
        XCTAssert(app.buttons["start"].waitForExistence(timeout: 10))
    }

    func testNumbersZoomHintAndOtherColours() {
        let app = launch()
        open(app)
        sleep(1)
        keep("page")
        XCTAssertEqual(percent(app), "0%")
        let before = areas(app).count
        areas(app).element(boundBy: before - 1).tap()
        wait("one area less") { self.areas(app).count == before - 1 }
        app.buttons["pot-1"].tap()
        wait("the other colour is chosen") { app.buttons["pot-1"].isSelected }
        app.buttons["hint"].tap()
        sleep(1)
        keep("hint")
        sleep(3)
        keep("zoomed")
        app.pinch(withScale: 2, velocity: 2)
        sleep(1)
        app.swipeLeft()
        sleep(1)
        keep("moved")
        app.buttons["fit"].tap()
        app.buttons["show-picture"].tap()
        XCTAssert(app.images["Finished picture"].waitForExistence(timeout: 10))
        keep("reference")
        app.buttons["Hide Picture"].tap()
        app.buttons["options"].tap()
        XCTAssert(app.switches["show-timer"].waitForExistence(timeout: 10))
        app.buttons["table-navy"].tap()
        sleep(1)
        keep("options")
    }

    func testFreeColoursWithUndo() {
        let app = launch(["-mode", "free"])
        open(app)
        XCTAssertFalse(app.buttons["undo"].isEnabled)
        app.buttons["area-0"].tap()
        wait("something to undo") { app.buttons["undo"].isEnabled }
        app.buttons["colour-ffffff"].tap()
        app.buttons["area-1"].tap()
        app.buttons["undo"].tap()
        app.buttons["undo"].tap()
        wait("nothing left to undo") { !app.buttons["undo"].isEnabled && app.buttons["redo"].isEnabled }
        XCTAssertFalse(app.buttons["finish"].isEnabled)
        app.buttons["redo"].tap()
        sleep(1)
        keep("free")
        app.buttons["finish"].tap()
        XCTAssert(app.buttons["done"].waitForExistence(timeout: 30))
        sleep(1)
        keep("free-finished")
    }

    func testContinuesAfterRestart() {
        let store = ["COLORING_STORE": UUID().uuidString]
        let app = launch(["-keeps-data"], environment: store)
        open(app)
        for _ in 0..<3 {
            let left = areas(app).count
            areas(app).element(boundBy: left - 1).tap()
            usleep(800_000)
        }
        let reached = percent(app)
        XCTAssertNotEqual(reached, "0%")
        // As if the system had ended the app: nothing says goodbye.
        app.terminate()
        let again = launch(["-keeps-data"], environment: store)
        tap(again.buttons["continue-\(Self.fox)"], within: 30)
        XCTAssert(again.buttons["back"].waitForExistence(timeout: 20))
        XCTAssertEqual(percent(again), reached)
        again.buttons["back"].tap()
        XCTAssert(again.buttons["continue-\(Self.fox)"].waitForExistence(timeout: 15))
        sleep(1)
        keep("drawings-continue")
    }

    func testOwnPicture() {
        let app = launch(environment: ["COLORING_OWN_PHOTO": samples + "/thumbs/p-b09076dcb03dbea6.jpg"])
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 30))
        openTab(app, "My Photos")
        XCTAssert(app.buttons["Use Picture"].waitForExistence(timeout: 20))
        sleep(1)
        keep("crop")
        app.buttons["Use Picture"].tap()
        XCTAssert(app.buttons["start"].waitForExistence(timeout: 60))
        wait("the drawing is there") { app.buttons["start"].isEnabled }
        sleep(1)
        keep("own-setup")
        app.buttons["start"].tap()
        XCTAssert(app.buttons["back"].waitForExistence(timeout: 20))
        sleep(1)
        keep("own-page")
        app.buttons["back"].tap()
        XCTAssert(app.buttons["my-picture"].waitForExistence(timeout: 15))
        keep("own-pictures")
        app.buttons["delete-picture"].tap()
        tap(app.buttons["Delete Picture"].firstMatch)
        XCTAssert(app.buttons["my-picture"].waitForNonExistence(timeout: 10))
    }

    /// A page as from a colouring book: recognised, always free, with its ink.
    func testLineDrawing() throws {
        let page = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 700)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 900, height: 700))
            UIColor.black.setStroke()
            let lines = UIBezierPath(rect: CGRect(x: 200, y: 300, width: 400, height: 300))
            lines.move(to: CGPoint(x: 170, y: 300))
            for point in [CGPoint(x: 400, y: 120), CGPoint(x: 630, y: 300)] { lines.addLine(to: point) }
            lines.close()
            lines.append(UIBezierPath(rect: CGRect(x: 350, y: 430, width: 100, height: 170)))
            for x in [240.0, 490.0] { lines.append(UIBezierPath(rect: CGRect(x: x, y: 360, width: 70, height: 70))) }
            lines.append(UIBezierPath(ovalIn: CGRect(x: 700, y: 60, width: 130, height: 130)))
            lines.append(UIBezierPath(ovalIn: CGRect(x: 660, y: 330, width: 180, height: 200)))
            lines.append(UIBezierPath(rect: CGRect(x: 730, y: 530, width: 40, height: 70)))
            lines.lineWidth = 7
            lines.stroke()
        }
        let file = URL.temporaryDirectory.appending(path: "page.png")
        try XCTUnwrap(page.pngData()).write(to: file)
        let app = launch(environment: ["COLORING_OWN_PHOTO": file.path])
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 30))
        openTab(app, "My Photos")
        tap(app.buttons["Use Picture"], within: 20)
        XCTAssert(app.buttons["start"].waitForExistence(timeout: 60))
        wait("the drawing is there") { app.buttons["start"].isEnabled }
        XCTAssert(app.staticTexts["amount"].label.contains("Line drawing"), app.staticTexts["amount"].label)
        XCTAssertFalse(app.buttons["By numbers"].exists)
        sleep(1)
        keep("lines-setup")
        app.buttons["start"].tap()
        XCTAssert(app.buttons["finish"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["show-picture"].exists)
        for i in 0..<4 { app.buttons["area-\(i)"].tap() }
        wait("something to undo") { app.buttons["undo"].isEnabled }
        sleep(1)
        keep("lines-page")
    }

    func testWithoutPictures() {
        let app = launch(hasLibrary: false)
        XCTAssert(app.staticTexts["Turn your own pictures into drawings"].waitForExistence(timeout: 20))
        keep("no-library")
    }

    func testBalloons() { celebrate("balloons") }
    func testFireworks() { celebrate("fireworks") }
    func testStars() { celebrate("stars") }

    private func celebrate(_ show: String) {
        let app = launch(["-nearly-done", "-mode", "free", "-celebration", show])
        open(app)
        app.buttons["finish"].tap()
        // First the finished picture and the show alone, then the message.
        sleep(6)
        keep("show-\(show)")
        XCTAssert(app.buttons["done"].waitForExistence(timeout: 30))
        sleep(1)
        keep("message-\(show)")
        app.buttons["done"].tap()
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 15))
    }

    func testFrenchUpright() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch(["-showTimer", "YES"], language: "fr")
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 30))
        XCTAssert(app.buttons["daily"].label.contains("Dessin du jour"))
        sleep(2)
        keep("fr-upright-drawings")
        for name in ["Mes photos", "Terminés", "Réglages"] {
            openTab(app, name)
            sleep(1)
            keep("fr-upright-\(name)")
        }
        openTab(app, "Dessins")
        open(app, shot: "fr-upright-setup")
        sleep(1)
        keep("fr-upright-page")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        keep("fr-turned-page")
    }

    func testUprightToTheEnd() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch(["-nearly-done", "-celebration", "stars"])
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 30))
        sleep(2)
        keep("upright-drawings")
        open(app)
        finish(app, areas: 3)
        XCTAssert(app.buttons["done"].waitForExistence(timeout: 30))
        sleep(1)
        keep("upright-message")
    }

    func testUnknownLanguageFallsBackToEnglish() {
        let app = launch(language: "de")
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 30))
        XCTAssert(app.buttons["daily"].label.contains("Drawing of the Day"))
        sleep(2)
        keep("drawings")
        openTab(app, "Settings")
        keep("settings")
    }

    private func openTab(_ app: XCUIApplication, _ name: String) {
        // A tab is a cell in the sidebar and a button in the bar.
        let bar = app.buttons[name].firstMatch
        let sidebar = app.cells.matching(NSPredicate(format: "label == %@", name)).firstMatch
        wait("tab \(name)") { bar.exists || sidebar.exists }
        (sidebar.exists ? sidebar : bar).tap()
    }
}
