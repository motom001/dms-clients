import Foundation
import Testing
@testable import AblagoCore

@Suite("Address")
struct AddressTests {
    @Test(arguments: [
        ("ablago.example.org", "https://ablago.example.org"),
        ("  https://Ablago.Example.org/  ", "https://ablago.example.org"),
        ("https://example.org/dms/ablage/start?x=1#y", "https://example.org/dms"),
        ("http://nas.home.arpa:8080/profil/meine-geraete", "http://nas.home.arpa:8080"),
        ("http://192.168.1.20:8080", "http://192.168.1.20:8080"),
        ("http://nas:8080", "http://nas:8080"),
    ])
    func reads(input: String, expected: String) throws {
        #expect(try ServerAddress(input).url.absoluteString == expected)
    }

    @Test(arguments: ["http://ablago.example.org", "http://8.8.8.8", "http://172.32.0.1", "http://home.arpa.example.org", "http://3232235777"])
    func refusesPlainHTTPOnTheInternet(input: String) {
        #expect(throws: ServerAddress.Problem.insecure) { try ServerAddress(input) }
    }

    @Test func refusesOtherInput() {
        #expect(throws: ServerAddress.Problem.credentials) { try ServerAddress("https://lena:geheim@example.org") }
        #expect(throws: ServerAddress.Problem.unreadable) { try ServerAddress("ftp://example.org") }
        #expect(throws: ServerAddress.Problem.unreadable) { try ServerAddress("   ") }
    }

    @Test func triesHTTPOnlyAtHomeAndOnlyWithoutAScheme() throws {
        #expect(try ServerAddress.candidates(for: "nas.local:8080").map(\.url.absoluteString)
            == ["https://nas.local:8080", "http://nas.local:8080"])
        #expect(try ServerAddress.candidates(for: "ablago.example.org").count == 1)
        #expect(try ServerAddress.candidates(for: "https://nas.local").count == 1)
    }

    @Test func storesOnlyValidAddresses() throws {
        let address = try ServerAddress("https://example.org/dms")
        #expect(try JSONDecoder().decode(ServerAddress.self, from: JSONEncoder().encode(address)) == address)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(ServerAddress.self, from: Data(#""http://example.org""#.utf8)) }
    }

    @Test func readsTheQRCode() throws {
        let link = try #require(URL(string: "ablago://verbinden?adresse=https%3A%2F%2Fablago.example.org&einladung=a-b_c"))
        #expect(ConnectLink(link)?.address == "https://ablago.example.org")
        #expect(ConnectLink(link)?.invitation == "a-b_c")
        // From an older Ablago: only the address.
        let older = ConnectLink(try #require(URL(string: "ablago://verbinden?adresse=https%3A%2F%2Fablago.example.org")))
        #expect(older?.address == "https://ablago.example.org")
        #expect(older?.invitation == nil)
        #expect(ConnectLink(try #require(URL(string: "https://example.org?adresse=x"))) == nil)
        #expect(ConnectLink(try #require(URL(string: "ablago://loeschen?adresse=x"))) == nil)
    }
}
