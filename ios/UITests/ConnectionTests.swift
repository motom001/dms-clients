import XCTest

/// Delivers letters over a bad line, to the pretended Ablago of scripts/walk.sh.
final class ConnectionTests: XCTestCase {
    private let server = URL(string: "http://localhost:18099")!

    override func setUp() { continueAfterFailure = false }

    /// Where a failed test got stuck.
    @MainActor override func tearDown() async throws {
        guard (testRun?.failureCount ?? 0) > 0 else { return }
        let app = XCUIApplication(), picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "de-stuck-\(name.filter(\.isLetter))"
        picture.lifetime = .keepAlways
        add(picture)
        print("STUCK \(name)", app.state.rawValue, app.state == .runningForeground ? app.debugDescription : "")
    }

    @MainActor func testLettersArriveByThemselves() async throws {
        guard (try? await tell("up")) != nil else { throw XCTSkip("scripts/pretend-ablago.py is not running") }
        let app = XCUIApplication()
        app.launchArguments = ["-fresh", "-connect", server.absoluteString, "-sample-letter", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        XCTAssertTrue(app.buttons["Post fotografieren"].waitForExistence(timeout: 60), app.debugDescription)

        // Ablago does not answer: the letter waits and goes out by itself, without a touch.
        _ = try await tell("down")
        photograph(app, isOffline: true)
        // The sheet; the list behind it says the same earlier and shorter.
        let done = app.buttons["Fertig"].firstMatch
        XCTAssertTrue(text(app, "Der Brief ist auf diesem iPhone sicher").waitForExistence(timeout: 120), app.debugDescription)
        keep("de-13-wartet", app)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 30), app.debugDescription)
        _ = try await tell("up")
        try await expect(posts: 1, files: 1)
        XCTAssertTrue(app.staticTexts["Neue Post"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)

        // A slow line: the app is left while the letter is on its way, and iOS carries on. The list says it first.
        _ = try await tell("slow")
        photograph(app)
        XCTAssertTrue(text(app, "Du kannst die App verlassen").waitForExistence(timeout: 120), app.debugDescription)
        keep("de-14-wird-gesendet", app)
        XCUIDevice.shared.press(.home)
        for _ in 0..<30 where app.state == .runningForeground { try await Task.sleep(for: .seconds(1)) }
        XCTAssertNotEqual(app.state, .runningForeground)
        let left = try await tell("up")
        XCTAssertEqual(left.files, 1, "The letter had arrived before the app was left")
        try await expect(posts: 2, files: 2)

        app.activate()
        XCTAssertTrue(done.waitForExistence(timeout: 30), app.debugDescription)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Wird gesendet"].firstMatch.waitForNonExistence(timeout: 30), app.debugDescription)
        try await expect(posts: 2, files: 2)
    }

    /// From the QR code to the first screen with the own post. The browser is played by the pretended Ablago.
    @MainActor func testConnectsWithTheQRCode() async throws {
        let app = try await scan("ablago://verbinden?adresse=http%3A%2F%2Flocalhost%3A18099&einladung=once")
        // No further touch and nothing to type: after the scan comes the number to compare.
        XCTAssertTrue(app.staticTexts["comparison"].waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertEqual(app.staticTexts["comparison"].label, "47")
        keep("de-15-vergleich", app)
        try await allow(app)
    }

    /// An Ablago that does not invite yet: the QR code holds the address only, and the app shows a code.
    @MainActor func testConnectsWithTheQRCodeOfAnOlderAblago() async throws {
        let app = try await scan("ablago://verbinden?adresse=http%3A%2F%2Flocalhost%3A18099")
        XCTAssertTrue(app.staticTexts["Gib diesen Code in Ablago ein"].waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertTrue(text(app, "Tipp im Browser unter dem QR-Code").exists, app.debugDescription)
        keep("de-16-code", app)
        try await allow(app)
    }

    /// Two libraries in one app: connect the second, notice that something came in it, and switch.
    @MainActor func testWorksInTwoLibraries() async throws {
        guard (try? await tell("up")) != nil else { throw XCTSkip("scripts/pretend-ablago.py is not running") }
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .camera)
        app.launchArguments = [
            "-fresh", "-connect", server.absoluteString, "-sample-code",
            "ablago://verbinden?adresse=http%3A%2F%2Flocalhost%3A18099%2Fmama&einladung=once", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
        ]
        app.launch()
        let menu = app.buttons["userMenu"].firstMatch, name = app.staticTexts["libraryName"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertFalse(name.exists)
        menu.tap()
        let add = app.buttons["addLibrary"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20), app.debugDescription)
        add.tap()
        let scan = app.buttons["scan"]
        XCTAssertTrue(scan.waitForExistence(timeout: 20), app.debugDescription)
        keep("de-40-weitere-ablage", app)
        scan.tap()
        XCTAssertTrue(app.staticTexts["comparison"].waitForExistence(timeout: 60), app.debugDescription)
        try await allow(app)
        try await expect("Mama", name, app)

        // Back to the first one. Meanwhile somebody files a letter in the other.
        menu.tap()
        let home = app.buttons["library-Zuhause"].firstMatch, mama = app.buttons["library-Mama"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(mama.isSelected)
        home.tap()
        try await expect("Zuhause", name, app)
        _ = try await tell("letter")
        XCUIDevice.shared.press(.home)
        for _ in 0..<30 where app.state == .runningForeground { try await Task.sleep(for: .seconds(1)) }
        app.activate()
        let hasNews = expectation(for: NSPredicate(format: "value CONTAINS '1'"), evaluatedWith: menu)
        await fulfillment(of: [hasNews], timeout: 60)
        keep("de-41-zahl-am-bild", app)
        menu.tap()
        XCTAssertTrue(mama.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(app.staticTexts["1 neue Post"].firstMatch.exists, app.debugDescription)
        keep("de-42-ablage-wechseln", app)
        mama.tap()
        try await expect("Mama", name, app)
        XCTAssertTrue(text(app, "Darum stand die Zahl an deinem Bild").waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Pflegekasse Beispiel"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        keep("de-43-gewechselt", app)
    }

    @MainActor private func expect(_ library: String, _ name: XCUIElement, _ app: XCUIApplication) async throws {
        let isOpen = expectation(for: NSPredicate(format: "exists == true AND label == %@", library), evaluatedWith: name)
        await fulfillment(of: [isOpen], timeout: 60)
    }

    @MainActor private func scan(_ code: String) async throws -> XCUIApplication {
        guard (try? await tell("up")) != nil else { throw XCTSkip("scripts/pretend-ablago.py is not running") }
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .camera)
        app.launchArguments = ["-fresh", "-sample-code", code, "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        let scan = app.buttons["scan"]
        XCTAssertTrue(scan.waitForExistence(timeout: 60), app.debugDescription)
        scan.tap()
        return app
    }

    /// The person says yes in the browser, does without the lock and answers iOS about the camera.
    @MainActor private func allow(_ app: XCUIApplication) async throws {
        _ = try await tell("allow")
        XCTAssertTrue(app.staticTexts["Verbunden"].waitForExistence(timeout: 60), app.debugDescription)
        keep("de-17-einrichten", app)
        // What was answered by an earlier test, or needs a code this simulator does not have, is not asked.
        let withoutLock = app.buttons["withoutLock"], next = app.buttons["next"], withoutOffline = app.buttons["withoutOffline"]
        if withoutLock.exists { withoutLock.tap() }
        if next.waitForExistence(timeout: 5) {
            keep("de-18-kamera", app)
            next.tap()
            let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if question.waitForExistence(timeout: 20) { question.buttons.element(boundBy: 1).tap() }
        }
        if withoutOffline.waitForExistence(timeout: 5) {
            keep("de-18-offline", app)
            withoutOffline.tap()
        }
        XCTAssertTrue(app.buttons["Post fotografieren"].waitForExistence(timeout: 60), app.debugDescription)
        _ = try await tell("up")
    }

    @MainActor private func photograph(_ app: XCUIApplication, isOffline: Bool = false) {
        app.buttons["Post fotografieren"].tap()
        let shoot = app.buttons["shoot"]
        XCTAssertTrue(shoot.waitForExistence(timeout: 20), app.debugDescription)
        let offline = text(app, "Ohne Verbindung: Der Brief bleibt sicher")
        if isOffline {
            XCTAssertTrue(offline.waitForExistence(timeout: 30), app.debugDescription)
            keep("de-12-kamera-ohne-verbindung", app)
        } else {
            XCTAssertTrue(offline.waitForNonExistence(timeout: 30), app.debugDescription)
        }
        shoot.tap()
        XCTAssertTrue(app.buttons["pages"].waitForExistence(timeout: 60), app.debugDescription)
        app.buttons["finish"].tap()
        let send = app.buttons["send"]
        XCTAssertTrue(send.waitForExistence(timeout: 30), app.debugDescription)
        send.tap()
    }

    @MainActor private func text(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private struct State: Decodable { let posts: Int, files: Int }

    private func tell(_ word: String) async throws -> State {
        var request = URLRequest(url: server.appending(path: "test/\(word)"))
        request.httpMethod = word == "state" ? "GET" : "POST"
        return try JSONDecoder().decode(State.self, from: await URLSession.shared.data(for: request).0)
    }

    private func expect(posts: Int, files: Int) async throws {
        var state = try await tell("state")
        for _ in 0..<90 where state.files < files {
            try await Task.sleep(for: .seconds(1))
            state = try await tell("state")
        }
        XCTAssertEqual(state.posts, posts)
        XCTAssertEqual(state.files, files)
    }

    @MainActor private func keep(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
