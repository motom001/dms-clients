import XCTest

/// Goes through the app with the sample data, as a person would, and keeps a picture of every screen (light and dark,
/// German and English). The pictures are attached to the CI run and end up in the README and the App Store.
final class ScreensTests: XCTestCase {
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

    @MainActor func testGermanLight() { walk(language: "de", dark: false) }
    @MainActor func testEnglishDark() { walk(language: "en", dark: true) }

    /// The first screen refuses an address where the key would travel readable, without asking the network.
    @MainActor func testRefusesPlainHTTPOnTheInternet() {
        let app = launch(language: "de", arguments: [])
        let byAddress = app.buttons["withAddress"], address = app.textFields["address"]
        XCTAssertTrue(byAddress.waitForExistence(timeout: 20))
        byAddress.tap()
        XCTAssertTrue(address.waitForExistence(timeout: 20))
        address.tap()
        address.typeText("http://ablago.example.org")
        app.buttons["Verbinden"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Heimnetz'")).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor func testPhotographsALetterInGerman() { photograph(language: "de", dark: false) }
    @MainActor func testPhotographsALetterInEnglish() { photograph(language: "en", dark: true) }

    /// Two pages of a made-up letter, because the simulator has no camera: the first gets a sharp picture out of the
    /// burst, the second is shaken throughout and has to be asked about.
    @MainActor private func photograph(language: String, dark: Bool) {
        let german = language == "de"
        let app = launch(language: language, arguments: ["-demo", "-sample-letter"] + (dark ? ["-dark"] : []))
        let scan = app.buttons[german ? "Post fotografieren" : "Photograph post"]
        XCTAssertTrue(scan.waitForExistence(timeout: 20))
        scan.tap()

        let shoot = app.buttons["shoot"], pages = app.buttons["pages"], keepAnyway = app.buttons[german ? "Trotzdem nehmen" : "Keep it anyway"]
        XCTAssertTrue(shoot.waitForExistence(timeout: 10))
        // The tip on folded letters, before the first page only.
        let foldTip = app.buttons["foldTip"]
        XCTAssertTrue(foldTip.waitForExistence(timeout: 10))
        keep("\(language)-9-falz", app)
        shoot.tap()
        XCTAssertTrue(pages.waitForExistence(timeout: 60))
        XCTAssertFalse(keepAnyway.exists)
        XCTAssertTrue(foldTip.waitForNonExistence(timeout: 10))
        keep("\(language)-9-kamera", app)

        shoot.tap()
        XCTAssertTrue(keepAnyway.waitForExistence(timeout: 120))
        keep("\(language)-10-unscharf", app)
        keepAnyway.tap()

        app.buttons["finish"].tap()
        let first = app.buttons["tile1"], send = app.buttons["send"]
        XCTAssertTrue(first.waitForExistence(timeout: 30))
        keep("\(language)-11-seiten", app)
        first.tap()
        XCTAssertTrue(app.switches[german ? "Licht ausgleichen" : "Even out the light"].waitForExistence(timeout: 60))
        keep("\(language)-11-seite-1", app)
        // Upright like the letter: the page was found and cut out properly.
        let page = app.images["page"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(page.frame.height, page.frame.width * 1.2)
        XCTAssertTrue(app.buttons[german ? "Drehen" : "Rotate"].exists)
        app.navigationBars.buttons[german ? "Fertig" : "Done"].firstMatch.tap()

        XCTAssertTrue(send.waitForExistence(timeout: 10))
        send.tap()
        XCTAssertTrue(app.staticTexts[german ? "Liegt in Neue Post" : "It is in New post"].waitForExistence(timeout: 90))
        keep("\(language)-12-angekommen", app)
        // Straight on to the letter, with what Ablago has read in it.
        let assignNow = app.buttons["assignNow"]
        XCTAssertTrue(assignNow.exists)
        assignNow.tap()
        XCTAssertTrue(app.buttons["assign"].firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Lindgrün Versicherung AG"].firstMatch.waitForExistence(timeout: 30))
    }

    @MainActor private func launch(language: String, arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-fresh", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "de" ? "de_DE" : "en_GB"]
        app.launch()
        return app
    }

    @MainActor private func walk(language: String, dark: Bool) {
        let german = language == "de"
        let app = launch(language: language, arguments: dark ? ["-dark"] : [])

        let demo = app.buttons["demo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 20))
        keep("\(language)-1-willkommen", app)
        demo.tap()

        XCTAssertTrue(app.staticTexts[german ? "Ahornstrom – Abschlag 2027" : "Ahornstrom – instalments 2027"].waitForExistence(timeout: 20))
        keep("\(language)-2-start", app)

        // The field on the start screen leads to the search, ready to type.
        app.buttons["searchOnStart"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        if !app.keyboards.firstMatch.waitForExistence(timeout: 10) { search.tap() }
        search.typeText("WV714")
        let machine = app.staticTexts[german ? "Waschmaschine Wavia WM 714" : "Washing machine Wavia WM 714"]
        XCTAssertTrue(machine.waitForExistence(timeout: 30))
        keep("\(language)-3-suche", app)
        machine.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'WV714-2107-55931'")).firstMatch.waitForExistence(timeout: 30))
        keep("\(language)-4-mappe", app)

        let receipt = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", german ? "Kassenbon" : "Receipt")).firstMatch
        for _ in 0..<4 where !receipt.isHittable { app.swipeUp() }
        receipt.tap()
        let close = app.buttons[german ? "Schließen" : "Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 30))
        keep("\(language)-5-dokument", app)
        app.buttons[german ? "Angaben" : "Details"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[german ? "Mappe" : "Folder"].firstMatch.waitForExistence(timeout: 10))
        app.buttons[german ? "Fertig" : "Done"].firstMatch.tap()
        app.buttons[german ? "Vorzeigen" : "Show"].firstMatch.tap()
        let back = app.buttons[german ? "Fertig" : "Done"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        keep("\(language)-24-vorzeigen", app)
        back.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()

        // From the washing machine to its invoice.
        let invoice = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", german ? "Rechnung Waschmaschine" : "Invoice washing machine")).firstMatch
        for _ in 0..<4 where !invoice.isHittable { app.swipeUp() }
        keep("\(language)-19-verknuepft", app)
        invoice.tap()
        XCTAssertTrue(app.navigationBars[german ? "Rechnung Waschmaschine" : "Invoice washing machine"].waitForExistence(timeout: 30))

        tab(app, 2).tap()
        let task = app.staticTexts[german ? "Beitrag 2027 zahlen" : "Pay the premium for 2027"].firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 30))
        keep("\(language)-6-zu-erledigen", app)
        task.tap()
        let done = app.buttons[german ? "Erledigt" : "Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 30))
        keep("\(language)-7-aufgabe", app)
        done.tap()
        // No question before it: "Undo" for a few seconds instead, and the task comes back.
        let undo = app.buttons["undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 30))
        keep("\(language)-8-rueckgaengig", app)
        undo.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 30))
        // Ticked off for good once the time for "Undo" is over.
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 30))
        XCTAssertTrue(undo.waitForExistence(timeout: 30))
        XCTAssertTrue(undo.waitForNonExistence(timeout: 30))
    }

    /// A payslip with a password: checked on the iPhone, remembered, and filed.
    @MainActor func testFilesAProtectedPDF() {
        let app = launch(language: "de", arguments: ["-demo", "-sample-protected"])
        let choose = app.buttons["Datei auswählen"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 20))
        choose.tap()
        let password = app.secureTextFields["pdfPassword"].firstMatch, send = app.buttons["sendProtected"].firstMatch
        XCTAssertTrue(password.waitForExistence(timeout: 10))
        password.tap()
        password.typeText("Lena-2026")
        XCTAssertFalse(send.isEnabled)
        password.typeText("!")
        XCTAssertTrue(app.staticTexts["Passwort stimmt"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(send.isEnabled)
        keep("de-38-pdf-passwort", app)
        for _ in 0..<3 where !send.isHittable { app.swipeUp() }
        send.tap()
        XCTAssertTrue(app.staticTexts["Ablago kann das PDF jetzt lesen."].firstMatch.waitForExistence(timeout: 30))
        keep("de-39-pdf-abgelegt", app)
    }

    /// Everything behind the own picture: account, this iPhone, what others may read, and the tour.
    @MainActor func testAccountAndSettings() {
        let app = launch(language: "de", arguments: ["-demo"])
        let menu = app.buttons["userMenu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        menu.tap()
        let account = app.buttons["myAccount"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        keep("de-32-benutzermenue", app)
        account.tap()
        let name = app.buttons["changeName"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["changePicture"].firstMatch.exists)
        keep("de-33-mein-konto", app)
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["thisIPhone"].firstMatch.tap()
        let titles = app.buttons["withTitles"].firstMatch
        XCTAssertTrue(titles.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["hintsOnly"].firstMatch.isSelected)
        titles.tap()
        XCTAssertTrue(titles.isSelected)
        keep("de-34-auf-diesem-iphone", app)
        app.buttons["notifications"].firstMatch.tap()
        XCTAssertTrue(app.switches["badge"].firstMatch.waitForExistence(timeout: 10))
        keep("de-35-mitteilungen", app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(titles.waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["discover"].firstMatch.tap()
        let tour = app.buttons["tour"].firstMatch
        XCTAssertTrue(tour.waitForExistence(timeout: 10))
        keep("de-36-entdecken", app)
        tour.tap()
        let next = app.buttons["tourNext"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        keep("de-37-rundgang", app)
        for _ in 0..<4 { next.tap() }
        XCTAssertTrue(next.waitForNonExistence(timeout: 10))
    }

    /// The favourites come along, and without a connection they are still there to read and to show.
    @MainActor func testFavouritesWithoutAConnection() {
        let app = launch(language: "de", arguments: ["-demo", "-loses-connection"])
        XCTAssertTrue(app.staticTexts["Ahornstrom – Abschlag 2027"].waitForExistence(timeout: 20))
        tab(app, 3).tap()
        let toggle = app.switches["offlineSwitch"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        // The label takes most of the width; only the knob on the right switches.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Deine Favoriten liegen auf diesem iPhone'")).firstMatch.waitForExistence(timeout: 10))
        keep("de-28-offline-schalter", app)

        tab(app, 0).tap()
        app.buttons["userMenu"].firstMatch.tap()
        let mine = app.buttons["thisIPhone"].firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 10))
        mine.tap()
        let page = app.staticTexts["Offline dabei"].firstMatch
        for _ in 0..<3 where !page.isHittable { app.swipeUp() }
        page.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Zuletzt abgeglichen'")).firstMatch.waitForExistence(timeout: 20))
        keep("de-29-offline-einstellungen", app)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Fertig"].firstMatch.tap()

        XCUIDevice.shared.press(.home)
        for _ in 0..<30 where app.state == .runningForeground { Thread.sleep(forTimeInterval: 1) }
        app.activate()
        tab(app, 3).tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Offline · Stand'")).firstMatch.waitForExistence(timeout: 20))
        keep("de-30-offline-favoriten", app)
        app.staticTexts["Versichertenkarte Lena"].firstMatch.tap()
        let show = app.buttons["show"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20))
        keep("de-31-offline-mappe", app)
        show.tap()
        XCTAssertTrue(app.staticTexts["Hell, Bildschirm bleibt an"].firstMatch.waitForExistence(timeout: 20))
    }

    /// A type plate leads to its folder, and a word from a receipt to the receipt.
    @MainActor func testFindsByCodeAndByAWordInADocument() {
        let app = launch(language: "de", arguments: ["-demo", "-sample-number", "WV714-2107-55931"])
        XCTAssertTrue(app.staticTexts["Ahornstrom – Abschlag 2027"].waitForExistence(timeout: 20))
        app.buttons["Code scannen"].firstMatch.tap()
        let open = app.buttons["openFound"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        keep("de-25-code", app)
        open.tap()
        let machine = app.navigationBars["Waschmaschine Wavia WM 714"]
        XCTAssertTrue(machine.waitForExistence(timeout: 20))

        tab(app, 1).tap()
        XCTAssertTrue(app.staticTexts["Zuletzt angesehen"].waitForExistence(timeout: 10))
        keep("de-26-zuletzt", app)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("549,00")
        let receipt = app.staticTexts["Kassenbon.pdf"].firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 20))
        keep("de-27-suche-dokument", app)
        receipt.tap()
        // The receipt itself opens, not only its folder.
        XCTAssertTrue(app.buttons["Schließen"].firstMatch.waitForExistence(timeout: 20))
    }

    /// Later, a note, and the task goes to Tom: the list and the folder say where it is.
    @MainActor func testAssignsNewPost() {
        let app = launch(language: "de", arguments: ["-demo"])
        let letter = app.staticTexts["Ahornstrom – Abschlag 2027"].firstMatch
        XCTAssertTrue(letter.waitForExistence(timeout: 20))
        letter.tap()
        let assign = app.buttons["assign"].firstMatch
        XCTAssertTrue(assign.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Das hat Ablago erkannt"].firstMatch.waitForExistence(timeout: 30))
        keep("de-25-neue-post", app)
        assign.tap()
        // Ablago's suggestion is chosen already, with its reason.
        let put = app.buttons["put"].firstMatch
        XCTAssertTrue(put.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Ähnliche Post'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["justDone"].exists)
        keep("de-26-zuordnen", app)
        put.tap()
        // First the sentence, because it goes again by itself.
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Liegt jetzt in'")).firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(put.waitForNonExistence(timeout: 10))
        XCTAssertTrue(letter.waitForNonExistence(timeout: 30))

        // In "To do" too, and done without a folder.
        tab(app, 2).tap()
        let other = app.staticTexts["Wohnbau Ahornfeld – Rauchmelder"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 30))
        other.tap()
        XCTAssertTrue(assign.waitForExistence(timeout: 30))
        assign.tap()
        let justDone = app.buttons["justDone"].firstMatch
        XCTAssertTrue(justDone.waitForExistence(timeout: 10))
        justDone.tap()
        XCTAssertTrue(other.waitForNonExistence(timeout: 30))
    }

    @MainActor func testHandsATaskOver() {
        let app = launch(language: "de", arguments: ["-demo"])
        XCTAssertTrue(app.staticTexts["Ahornstrom – Abschlag 2027"].waitForExistence(timeout: 20))
        tab(app, 2).tap()
        XCTAssertTrue(app.staticTexts["Bei Tom Becker"].waitForExistence(timeout: 30))
        app.staticTexts["Beitrag 2027 zahlen"].firstMatch.tap()

        let handOver = app.buttons["handOver"].firstMatch
        XCTAssertTrue(handOver.waitForExistence(timeout: 30))
        app.buttons["later"].firstMatch.tap()
        let tomorrow = app.buttons["Morgen"].firstMatch
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 10))
        keep("de-20-spaeter", app)
        tomorrow.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Ablago erinnert dich'")).firstMatch.waitForExistence(timeout: 10))

        app.buttons["addNote"].firstMatch.tap()
        let note = app.descendants(matching: .any)["note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        note.typeText("Betrag geprüft")
        app.buttons["Speichern"].firstMatch.tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 10))

        handOver.tap()
        let sentence = app.descendants(matching: .any)["sentence"].firstMatch
        XCTAssertTrue(sentence.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Sieht diese Mappe nicht"].waitForExistence(timeout: 10))
        // Tom is the only one who can read the folder and is chosen already.
        let send = app.buttons["sendHandOver"].firstMatch
        XCTAssertTrue(send.isEnabled)
        keep("de-21-weitergeben", app)
        sentence.tap()
        sentence.typeText("Machst du das bis Freitag?")
        for _ in 0..<3 where !send.isHittable { app.swipeUp() }
        send.tap()
        XCTAssertTrue(sentence.waitForNonExistence(timeout: 30))
        let others = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Tom Becker kümmert sich darum'")).firstMatch
        XCTAssertTrue(others.waitForExistence(timeout: 10))
        XCTAssertFalse(handOver.exists)
        keep("de-22-bei-tom", app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Bei Tom Becker"].waitForExistence(timeout: 10))
        keep("de-23-zu-erledigen-bei-tom", app)
    }

    @MainActor private func tab(_ app: XCUIApplication, _ index: Int) -> XCUIElement { app.tabBars.buttons.element(boundBy: index) }

    @MainActor private func keep(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
