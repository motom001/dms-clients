import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AblagoCore

/// Answers from a list and remembers what was asked.
actor Script: Transport {
    private var answers: [(String, Int)]
    private(set) var requests: [URLRequest] = []

    init(_ answers: [(String, Int)]) { self.answers = answers }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        guard !answers.isEmpty else { throw AblagoError.offline }
        let (body, status) = answers.removeFirst()
        return (Data(body.utf8), status)
    }
}

@Suite("Client")
struct ClientTests {
    private func client(_ script: Script, key: String? = "dms_test") throws -> AblagoClient {
        AblagoClient(address: try ServerAddress("https://example.org/dms"), key: key, transport: script)
    }

    @Test func sendsTheKeyInTheHeaderOnlyAndEscapesTheSearch() async throws {
        let script = Script([(#"{"gesamt":0,"mappen":[]}"#, 200)])
        _ = try await client(script).search("Müller & Söhne + 5")
        let request = try #require(await script.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer dms_test")
        let url = try #require(request.url?.absoluteString)
        #expect(url.hasPrefix("https://example.org/dms/api/v1/mappen?"))
        #expect(url.contains("suche=M%C3%BCller%20%26%20S%C3%B6hne%20%2B%205"))
        #expect(!url.contains("dms_test"))
    }

    @Test func pairing() async throws {
        let script = Script([
            (#"{"code":"K7PX-3MNA","abholen":"geheim","gueltigBis":"2026-12-22T20:00:00Z","intervall":3}"#, 201),
            (#"{"stand":"wartet","intervall":3}"#, 202),
            (#"{"stand":"erlaubt","schluessel":"dms_neu","name":"iPhone","recht":"schreiben"}"#, 200),
            (#"{"stand":"abgelehnt"}"#, 403),
            (#"{"fehler":"abgelaufen"}"#, 410),
        ])
        let client = try client(script, key: nil)
        let pairing = try await client.requestPairing()
        #expect(pairing.code == "K7PX-3MNA")
        #expect(try await client.collectKey(pairing) == .waiting)
        #expect(try await client.collectKey(pairing) == .allowed(key: "dms_neu"))
        #expect(try await client.collectKey(pairing) == .declined)
        #expect(try await client.collectKey(pairing) == .expired)
        #expect(await script.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
    }

    @Test func anInvitationNeedsNoCode() async throws {
        let script = Script([(#"{"code":"47","vergleich":"47","abholen":"geheim","intervall":3}"#, 201)])
        let pairing = try await client(script, key: nil).requestPairing(invitation: "einmal", device: DeviceName.model("iPhone17,1", kind: "iPhone"))
        #expect(pairing.comparison == "47")
        let body = try #require(await script.requests.first?.httpBody)
        #expect(try JSONDecoder().decode([String: String].self, from: body) == ["art": "iphone", "einladung": "einmal", "name": "iPhone 16 Pro"])
        #expect(DeviceName.model("iPad99,1", kind: "iPad") == "iPad")
    }

    @Test(arguments: [(409, AblagoError.invitationUsed), (410, .invitationExpired)])
    func anInvitationIsForOneDeviceAndTenMinutes(status: Int, expected: AblagoError) async throws {
        let client = try client(Script([(#"{"fehler":"Nein"}"#, status)]), key: nil)
        await #expect(throws: expected) { try await client.requestPairing(invitation: "einmal") }
    }

    @Test func showsWhatLinksToAFolder() async throws {
        let script = Script([
            (#"[{"id":"r","name":"Rechnung","felder":[]},{"id":"g","name":"Gutachten","felder":[]}]"#, 200),
            (#"""
            {"mappe":{"id":"m-1","typId":"f","titel":"Motorrad"},"rueckverweise":[
            {"quelleId":"2","quelleTypId":"r","feldKey":"a","titel":"Rechnung 10"},{"quelleId":"1","quelleTypId":"r","feldKey":"a","titel":"Rechnung 9"},
            {"quelleId":"1","quelleTypId":"r","feldKey":"b","titel":"Rechnung 9"},{"quelleId":"3","quelleTypId":"g","feldKey":"a","titel":"ABE"},
            {"quelleId":"4","quelleTypId":"g","feldKey":"a","titel":"Nicht sichtbar","verborgen":true}]}
            """#, 200),
        ])
        let client = try client(script)
        let types = Dictionary(uniqueKeysWithValues: try await client.types().map { ($0.id, $0) })
        let linked = try await client.folder("m-1").linked(types, language: "de")
        #expect(linked.map(\.name) == ["Gutachten", "Rechnung"])
        #expect(linked.map { $0.folders.map(\.title) } == [["ABE"], ["Rechnung 9", "Rechnung 10"]])
    }

    @Test(arguments: [
        (302, AblagoError.redirected), (401, .disconnected), (403, .forbidden(message: "Nein")), (404, .notFound),
        (413, .tooLarge), (429, .tooMany), (500, .server(status: 500, message: "Nein")),
    ])
    func errors(status: Int, expected: AblagoError) async throws {
        let client = try client(Script([(#"{"fehler":"Nein"}"#, status)]))
        await #expect(throws: expected) { try await client.me() }
    }

    @Test func anotherWebsiteIsNotAblago() async throws {
        let client = try client(Script([("<html></html>", 200)]))
        await #expect(throws: AblagoError.notAblago) { try await client.me() }
    }

    @Test func anOlderAblagoDoesNotKnowIPhones() async throws {
        let client = try client(Script([(#"{"fehler":"unbekannt"}"#, 422)]), key: nil)
        await #expect(throws: AblagoError.pairingUnknown) { try await client.requestPairing() }
    }

    @Test func idsCannotLeadElsewhere() async throws {
        let script = Script([("{}", 200)])
        let client = try client(script)
        await #expect(throws: AblagoError.notFound) { try await client.complete(task: "../../konto") }
        #expect(await script.requests.isEmpty)
    }

    @Test func aBrokenDeliveryContinuesWithTheSamePost() async throws {
        let post = #"{"id":"p-1","typId":"t","titel":"Brief","werte":{}}"#
        let script = Script([(post, 201), ("", 502), (#"{"mappe":\#(post),"dokumente":[]}"#, 200), ("{}", 201)])
        let client = try client(script)
        var delivery = Delivery(name: "Brief.pdf", mime: "application/pdf", subject: "Brief", channel: "Scan")
        let memory = Memory()
        await #expect(throws: AblagoError.server(status: 502, message: nil)) {
            try await delivery.send(Data("x".utf8), with: client) { await memory.keep($0) }
        }
        delivery = try #require(await memory.delivery)
        #expect(delivery.postId == "p-1")
        try await delivery.send(Data("x".utf8), with: client)
        #expect(await script.requests.map { $0.url?.lastPathComponent } == ["post", "dokumente", "p-1", "dokumente"])
    }

    @Test func aLetterWhoseAnswerWasLostIsNotSentTwice() async throws {
        let post = #"{"id":"p-1","typId":"t","titel":"Brief","werte":{}}"#
        let there = #"{"mappe":\#(post),"dokumente":[{"id":"d-1","name":"Brief.pdf","groesse":1}]}"#
        let script = Script([(post, 201), ("", 504), (there, 200)])
        let client = try client(script)
        var delivery = Delivery(name: "Brief.pdf", mime: "application/pdf", subject: "Brief", channel: "Scan")
        await #expect(throws: AblagoError.self) { try await delivery.send(Data("x".utf8), with: client) }
        try await delivery.send(Data("x".utf8), with: client)
        #expect(await script.requests.count == 3)
    }

    @Test func aPostWhoseAnswerWasLostIsFoundAgain() async throws {
        let types = #"[{"id":"t","name":"Post","system":"post","felder":[],"register":[]}]"#
        let page = #"{"gesamt":3,"mappen":[{"id":"p-0","typId":"t","titel":"Anderer"},{"id":"p-1","typId":"t","titel":"Brief"},{"id":"p-2","typId":"t","titel":"Brief"}]}"#
        let script = Script([
            ("", 504), (types, 200), (page, 200), (#"{"mappe":{"id":"p-2","typId":"t"},"dokumente":[]}"#, 200),
        ])
        let client = try client(script)
        var delivery = Delivery(name: "Brief.pdf", mime: "application/pdf", subject: "Brief", channel: "Scan")
        await #expect(throws: AblagoError.self) { _ = try await delivery.prepare(size: 1, with: client) }
        // p-1 belongs to another letter that is still waiting.
        #expect(try await delivery.prepare(size: 1, with: client, others: ["p-1"]) == .upload(post: "p-2"))
        #expect(await script.requests.filter { $0.httpMethod == "POST" }.count == 1)
    }

    @Test func aDeletedPostStartsOver() async throws {
        let script = Script([(#"{"id":"p-1","typId":"t"}"#, 201), ("", 404), (#"{"id":"p-2","typId":"t"}"#, 201), ("{}", 201)])
        let client = try client(script)
        var delivery = Delivery(name: "Brief.pdf", mime: "application/pdf", subject: "Brief", channel: "Scan")
        await #expect(throws: AblagoError.server(status: 503, message: nil)) { try await delivery.send(Data("x".utf8), with: client) }
        try await delivery.send(Data("x".utf8), with: client)
        #expect(delivery.postId == "p-2")
    }
}

@Suite("Handing over")
struct HandingOverTests {
    private func client(_ script: Script) throws -> AblagoClient {
        AblagoClient(address: try ServerAddress("https://ablago.example.org"), key: "k", transport: script)
    }

    @Test func peopleComeBeforeRolesAndSayWhoCannotRead() async throws {
        let script = Script([(#"{"personen":[{"id":"b","name":"Tom","liest":true,"abwesend":true},{"id":"a","name":"Jonas","liest":false}],"rollen":[{"id":"r","name":"Buchhaltung","mitglieder":2,"liest":true}]}"#, 200)])
        let all = try await client(script).recipients(ofTask: "t-1")
        #expect(all.map(\.name) == ["Jonas", "Tom", "Buchhaltung"])
        #expect(all.map(\.canRead) == [false, true, true])
        #expect(all.map(\.isRole) == [false, false, true])
        #expect(all[1].isAway)
    }

    @Test func aRoleGetsItAsARole() async throws {
        let script = Script([("{}", 200), ("{}", 200)])
        let client = try client(script)
        try await client.handOver(task: "t-1", to: Recipient(id: "r", name: "Buchhaltung", members: 2, canRead: true, isAway: false))
        try await client.handOver(task: "t-1", to: Recipient(id: "a", name: "Tom", members: nil, canRead: true, isAway: false))
        let bodies = await script.requests.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) }
        #expect(bodies == [#"{"rolle":"r"}"#, #"{"empfaengerId":"a"}"#])
    }

    @Test func anOlderAblagoIsNotAnError() async throws {
        let client = try client(Script([(#"{"fehler":"Nicht gefunden"}"#, 404), (#"{"fehler":"Nicht gefunden"}"#, 404)]))
        #expect(try await client.tasksWithOthers().isEmpty)
        await #expect(throws: AblagoError.tooOld) { _ = try await client.recipients(ofTask: "t-1") }
    }

    /// 25 December 2026 is a Friday.
    @Test(arguments: [("2026-12-25", "2026-12-26", "2026-12-26", "2026-12-28"), ("2026-12-26", "2026-12-27", "2027-01-02", "2026-12-28"), ("2026-12-28", "2026-12-29", "2027-01-02", "2027-01-04")])
    func laterIsAlwaysAhead(today: String, tomorrow: String, weekend: String, nextWeek: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let now = try Date.ISO8601FormatStyle().parse("\(today)T21:30:00Z")
        #expect(Later.tomorrow.day(from: now, in: calendar) == tomorrow)
        #expect(Later.weekend.day(from: now, in: calendar) == weekend)
        #expect(Later.nextWeek.day(from: now, in: calendar) == nextWeek)
        #expect(Urgency(date: tomorrow, now: now, calendar: calendar) == .soon)
        #expect(Urgency(date: "2026-12-01", now: now, calendar: calendar) == .overdue)
        #expect(Urgency(date: "2027-06-01", now: now, calendar: calendar) == .calm)
        #expect(Urgency(date: nil, now: now, calendar: calendar) == .calm)
    }
}

@Suite("Protected PDFs")
struct ProtectedTests {
    @Test func knowsWhatIsStillLocked() throws {
        func document(_ protection: String) throws -> Document {
            try JSONDecoder().decode(Document.self, from: Data(#"{"id":"d1","name":"a.pdf"\#(protection)}"#.utf8))
        }
        let plain = try document("")
        #expect(!plain.isLocked && !plain.hasOpenVersion)
        let locked = try document(#","pdfSchutz":{"art":"passwort","entsperrt":null}"#)
        #expect(locked.isLocked && !locked.hasOpenVersion)
        let opened = try document(#","pdfSchutz":{"art":"passwort","entsperrt":{"art":"passwort","von":"lena","am":"2026-12-25"}}"#)
        #expect(!opened.isLocked && opened.hasOpenVersion)
    }

    @Test func opensWithAPasswordAndFetchesTheOpenVersion() async throws {
        let script = Script([(#"{"pdfSchutz":{"art":"passwort","entsperrt":{}},"gemerkt":false,"hinweis":"Voll."}"#, 200), ("offen", 200)])
        let client = AblagoClient(address: DemoTransport.address, key: "dms_x", transport: script)
        let result = try await client.open(document: "d1", with: .typed("geheim", rememberedAs: "Gehalt"))
        #expect(result == OpenedDocument(isOpen: true, hint: "Voll."))
        #expect(try await client.content(of: "d1", opened: true) == Data("offen".utf8))
    }

    @Test func aFiledPayslipIsOpenedRightAway() async throws {
        let client = AblagoClient(address: DemoTransport.address, key: nil, transport: DemoTransport(german: true))
        var delivery = Delivery(name: "Gehalt.pdf", mime: "application/pdf", subject: "Gehalt", channel: "Hochgeladen")
        try await delivery.send(Data("%PDF-1.7".utf8), with: client)
        #expect(await client.open(delivery, with: .remembered)?.isOpen == false)
        #expect(await client.open(delivery, with: .typed("geheim", rememberedAs: nil))?.isOpen == true)
    }
}

@Suite("Own account")
struct ProfileTests {
    @Test func readsAndChangesTheProfile() async throws {
        let client = AblagoClient(address: DemoTransport.address, key: nil, transport: DemoTransport(german: true))
        #expect(try await client.profile()?.library == "Familie Becker")
        #expect(try await client.profile()?.picture.stamp == nil)
        try await client.rename("Lena B.")
        #expect(try await client.me().user.name == "Lena B.")
        try await client.setPicture(Data([1, 2, 3]))
        let stamp = try #require(try await client.profile()?.picture.stamp)
        #expect(try await client.picture(of: "lena", stamp: stamp) == Data([1, 2, 3]))
        try await client.setPicture(nil)
        #expect(try await client.profile()?.picture.stamp == nil)
    }

    @Test func anOlderAblagoHasNoProfile() async throws {
        let client = AblagoClient(address: DemoTransport.address, key: nil, transport: Script([(#"{"fehler":"Gibt es nicht"}"#, 404)]))
        #expect(try await client.profile() == nil)
    }
}

@Suite("Offline")
struct OfflineTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func files() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.count ?? 0 }

    @Test func favouritesAnswerWithoutAConnection() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let demo = DemoTransport(german: true)
        let online = AblagoClient(address: DemoTransport.address, key: nil, transport: demo)
        try await OfflineStore(folder: folder).update(address: DemoTransport.address, key: nil, transport: demo)

        // As after a new start: everything comes from the disk.
        let store = OfflineStore(folder: folder)
        let client = AblagoClient(address: DemoTransport.address, key: nil, transport: store)
        #expect(await store.updated != nil)
        #expect(await store.items.map(\.id) == ["waschmaschine", "versichertenkarte"])
        let favourites = try await client.favourites().folders
        #expect(favourites.count == 2)
        #expect(FolderPage.search("x000000000", in: favourites).folders.map(\.id) == ["versichertenkarte"])
        let card = try await client.folder("versichertenkarte")
        let document = try #require(card.documents.first)
        #expect(try await client.content(of: document.id) == online.content(of: document.id))
        #expect(try await client.notes(ofFolder: "versichertenkarte").isEmpty)
        // Not a favourite, and nothing can change.
        await #expect(throws: AblagoError.offline) { _ = try await client.folder("hausrat") }
        await #expect(throws: AblagoError.offline) { try await client.complete(task: "karte") }

        // Without the star it goes, and its files with it.
        let before = files()
        try await online.setFavourite(false, folder: "waschmaschine")
        try await store.update(address: DemoTransport.address, key: nil, transport: demo)
        #expect(await store.items.map(\.id) == ["versichertenkarte"])
        #expect(files() < before)
        await store.removeAll()
        #expect(files() == 0)
    }

    @Test func aBrokenRoundCostsNothing() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = OfflineStore(folder: folder)
        try await store.update(address: DemoTransport.address, key: nil, transport: DemoTransport(german: true))
        let before = files(), items = await store.items
        await #expect(throws: AblagoError.self) {
            try await store.update(address: DemoTransport.address, key: nil, transport: Script([(#"{"benutzer":{"id":"a","name":"A"}}"#, 200), ("", 503)]))
        }
        #expect(files() == before)
        #expect(await store.items == items)
    }
}

/// What the app would have written down before the line broke.
private actor Memory {
    private(set) var delivery: Delivery?
    func keep(_ delivery: Delivery) { self.delivery = delivery }
}

@Suite("Demo")
struct DemoTests {
    @Test(arguments: [true, false])
    func everyScreenHasSomethingToShow(german: Bool) async throws {
        let client = AblagoClient(address: DemoTransport.address, key: "demo", transport: DemoTransport(german: german))
        #expect(try await client.me().canWrite)
        let types = try await client.types()
        let post = try #require(types.first { $0.system == "post" })
        #expect(try await client.newPost(type: post).folders.count == 2)
        #expect(try await client.favourites().folders.count == 2)
        let found = try await client.search("wv714")
        #expect(found.folders.map(\.id) == ["waschmaschine"])
        #expect(found.hits("wv714").map(\.id) == ["waschmaschine"])
        // Only in the text of a receipt.
        let receipt = try await client.search("549,00")
        #expect(receipt.hits("549,00").isEmpty)
        #expect(receipt.documentHits.map(\.excerpt.document) == [german ? "Kassenbon.pdf" : "Receipt.pdf"])
        #expect(receipt.documentHits.first?.excerpt.parts.filter(\.isHit).map(\.text) == ["549,00"])

        let text = FieldText(locale: Locale(identifier: german ? "de_DE" : "en_GB"), yes: "Ja", no: "Nein")
        let folder = try await client.folder("waschmaschine")
        let type = try #require(types.first { $0.id == folder.folder.typeId })
        let lines = text.lines(type, folder.folder.values, folder.references)
        #expect(lines.count == 6)
        #expect(lines.last?.links.first?.id == "elektro")

        for document in folder.documents {
            #expect(try await client.content(of: document.id).starts(with: Data("%PDF-".utf8)))
        }
        #expect(try await client.tasksWithOthers().map(\.holder) == ["Tom Becker"])
        let tom = try #require(try await client.recipients(ofTask: "flusensieb").first { $0.canRead })
        try await client.handOver(task: "flusensieb", to: tom)
        #expect(try await client.tasks().map(\.id) == ["beitrag"])
        #expect(try await client.tasksWithOthers().map(\.id) == ["flusensieb", "karte"])
        try await client.addNote("Danke!", toFolder: "waschmaschine")
        #expect(try await client.notes(ofFolder: "waschmaschine").map(\.text) == ["Danke!"])
        try await client.complete(task: "beitrag")
        #expect(try await client.tasks().isEmpty)

        var delivery = Delivery(name: "Scan.pdf", mime: "application/pdf", subject: "Brief", channel: "Scan")
        try await delivery.send(DemoTransport.pdf(["Brief"]), with: client)
        #expect(try await client.counters().newPost == 3)
    }
    @Test func readsTheRecognitionAndAssignsTheLetter() async throws {
        let script = Script([
            (#"""
            {"absender":[{"mappeId":"lg","typId":"organisation","titel":"Lindgrün","stark":true,"punkte":9,"gruende":["Versicherungsnummer"]}],
             "eindeutig":"lg","angaben":{"datum":{"wert":"2026-12-20","sicherheit":"hoch"},"betrag":{"wert":{"betrag":104.9,"waehrung":"EUR"}},
             "nummern":[{"label":"Versicherungsnummer","wert":"HR-1"}],"gutschrift":false},
             "neuerAbsender":null,"ausgehend":false,
             "ziele":[{"mappeId":"hr","typId":"vertrag","titel":"Hausrat","punkte":7,"gruende":["Versicherungsnummer"]}],"dokumente":1,"zeit":3}
            """#, 200),
            (#"{"post":{},"ziel":{},"aufgeloest":false}"#, 200),
            (#"{"id":"p1"}"#, 200),
        ])
        let client = AblagoClient(address: try ServerAddress("https://example.org/dms"), key: "dms_test", transport: script)
        let seen = try await client.recognition(ofPost: "p1")
        #expect(seen.sender?.title == "Lindgrün")
        #expect(seen.amount == 104.9)
        #expect(seen.numbers.first?.value == "HR-1")
        #expect(seen.choices().map { $0.folderId } == ["hr", "lg"])
        try await client.assign(post: "p1", to: "hr")
        try await client.finish(post: "p1")
        let requests = await script.requests
        #expect(requests.map { $0.url?.path ?? "" } == ["/dms/api/v1/post/p1/erkennung", "/dms/api/v1/post/p1/zuordnen", "/dms/api/v1/mappen/p1"])
        #expect(requests.map { $0.httpMethod ?? "" } == ["GET", "POST", "PUT"])
        let body = try #require(requests[1].httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) as? [String: String] == ["ziel": "hr"])
        let done = try #require(requests[2].httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: [String: String]] })
        #expect(done == ["werte": ["stand": "Erledigt"]])
    }

    @Test func theDemoSortsItsPost() async throws {
        let client = AblagoClient(address: DemoTransport.address, key: nil, transport: DemoTransport(german: true))
        let types = try await client.types()
        let post = try #require(types.first { $0.system == "post" })
        let before = try await client.newPost(type: post).folders.map(\.id)
        #expect(before.contains("strom") && before.contains("rauchmelder"))
        let seen = try await client.recognition(ofPost: "strom")
        #expect(!seen.choices().isEmpty)
        try await client.assign(post: "strom", to: try #require(seen.choices().first).folderId)
        try await client.finish(post: "rauchmelder")
        let after = try await client.newPost(type: post).folders.map(\.id)
        #expect(!after.contains("strom") && !after.contains("rauchmelder"))
    }
}
