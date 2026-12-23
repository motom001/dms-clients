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
        let script = Script([(post, 201), ("", 502), ("{}", 201)])
        let client = try client(script)
        var delivery = Delivery(name: "Brief.pdf", mime: "application/pdf", subject: "Brief", channel: "Scan")
        let memory = Memory()
        await #expect(throws: AblagoError.server(status: 502, message: nil)) {
            _ = try await delivery.send(Data("x".utf8), with: client) { await memory.keep($0) }
        }
        delivery = try #require(await memory.delivery)
        #expect(delivery.postId == "p-1")
        #expect(try await delivery.send(Data("x".utf8), with: client) == "p-1")
        #expect(await script.requests.map { $0.url?.lastPathComponent } == ["post", "dokumente", "dokumente"])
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
        #expect(try await client.search("wv714").folders.map(\.id) == ["waschmaschine"])

        let text = FieldText(locale: Locale(identifier: german ? "de_DE" : "en_GB"), yes: "Ja", no: "Nein")
        let folder = try await client.folder("waschmaschine")
        let type = try #require(types.first { $0.id == folder.folder.typeId })
        let lines = text.lines(type, folder.folder.values, folder.references)
        #expect(lines.count == 6)
        #expect(lines.last?.links.first?.id == "elektro")

        for document in folder.documents {
            #expect(try await client.content(of: document.id).starts(with: Data("%PDF-".utf8)))
        }
        try await client.complete(task: "beitrag")
        #expect(try await client.tasks().map(\.id) == ["flusensieb"])

        var delivery = Delivery(name: "Scan.pdf", mime: "application/pdf", subject: "Brief", channel: "Scan")
        _ = try await delivery.send(DemoTransport.pdf(["Brief"]), with: client)
        #expect(try await client.counters().newPost == 3)
    }
}
