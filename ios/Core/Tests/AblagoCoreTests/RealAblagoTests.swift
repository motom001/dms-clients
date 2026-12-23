import Foundation
import Testing
@testable import AblagoCore

/// The whole way against a real Ablago (CI: `.github/scripts/ablago-starten.sh`), so a change of the API is noticed here
/// and not on someone's phone. Skipped without `ABLAGO_URL`.
@Suite("Real Ablago", .enabled(if: ProcessInfo.processInfo.environment["ABLAGO_SCHLUESSEL_SCHREIBEN"] != nil), .serialized)
struct RealAblagoTests {
    private func client() throws -> AblagoClient {
        let environment = ProcessInfo.processInfo.environment
        return AblagoClient(
            address: try ServerAddress(environment["ABLAGO_URL"] ?? ""), key: environment["ABLAGO_SCHLUESSEL_SCHREIBEN"])
    }

    @Test func deliversFindsAndOpensALetter() async throws {
        let client = try client()
        #expect(try await client.me().canWrite)
        let types = try await client.types()
        let post = try #require(types.first { $0.system == "post" })
        let before = try await client.counters().newPost

        let file = DemoTransport.pdf(["Ahornstrom GmbH", "Abschlagsplan"])
        var delivery = Delivery(name: "Abschlag & Plan.pdf", mime: "application/pdf", subject: "Ahornstrom", channel: "Scan")
        let id = try await delivery.send(file, with: client)
        #expect(try await client.counters().newPost == before + 1)
        #expect(try await client.newPost(type: post).folders.contains { $0.id == id })
        #expect(try await client.search("Ahornstrom").folders.contains { $0.id == id })

        let folder = try await client.folder(id)
        #expect(folder.documents.map(\.name) == ["Abschlag & Plan.pdf"])
        #expect(try await client.content(of: folder.documents[0].id) == file)

        try await client.setFavourite(true, folder: id)
        #expect(try await client.favourites().folders.map(\.id) == [id])
        try await client.setFavourite(false, folder: id)
        #expect(try await client.favourites().folders.isEmpty)
        _ = try await client.tasks()

        try await client.discardPost(id)
        #expect(try await client.counters().newPost == before)
    }

    @Test func aWrongKeyIsDisconnected() async throws {
        let wrong = AblagoClient(address: try client().address, key: "dms_falsch")
        await #expect(throws: AblagoError.disconnected) { try await wrong.me() }
    }
}
