import Foundation
import Testing
@testable import AblagoCore

@Suite("Several libraries")
struct AccountsTests {
    private let home = try! ServerAddress("https://ablago.example.org")
    private let office = try! ServerAddress("https://office.example.org")

    @Test func readsTheOneAccountOfOlderVersions() throws {
        let old = Data(#"{"address":"https://ablago.example.org","key":"dms_old"}"#.utf8)
        let accounts = try JSONDecoder().decode(Accounts.self, from: old)
        #expect(accounts.all.count == 1)
        #expect(accounts.active?.id == "")
        #expect(accounts.active?.address == home)
        #expect(accounts.active?.key == "dms_old")
        #expect(try JSONDecoder().decode(Accounts.self, from: JSONEncoder().encode(accounts)) == accounts)
    }

    @Test func theOneConnectedLastIsActive() throws {
        var accounts = Accounts()
        #expect(accounts.active == nil)
        let first = accounts.connect(home, key: "a", user: "petra")
        let second = accounts.connect(office, key: "b", user: "petra")
        #expect(accounts.active == second)
        #expect(first.id != second.id)
        accounts.activate(first.id)
        #expect(accounts.active == first)
        accounts.activate("unknown")
        #expect(accounts.active == first)
        #expect(try JSONDecoder().decode(Accounts.self, from: JSONEncoder().encode(accounts)) == accounts)
        accounts.remove(first.id)
        #expect(accounts.active == second)
        accounts.remove(second.id)
        #expect(accounts.active == nil)
    }

    @Test func connectingAgainOnlyChangesTheKey() {
        var accounts = Accounts()
        let first = accounts.connect(home, key: "a", user: nil)
        accounts.note(user: "petra", name: "Zuhause", of: first.id)
        accounts.note(user: "petra", name: "", of: first.id)
        accounts.connect(office, key: "b", user: "petra")
        let again = accounts.connect(home, key: "c", user: "petra")
        #expect(accounts.all.count == 2)
        #expect(again.id == first.id)
        #expect(again.key == "c")
        #expect(again.name == "Zuhause")
        #expect(accounts.active == again)
        // Somebody else in the same Ablago sees other folders.
        accounts.connect(home, key: "d", user: "jan")
        #expect(accounts.all.count == 3)
    }

    @Test func onlyWhatCameMeanwhileIsNew() {
        var news = News(seen: nil)
        news.update(["a"], isOpen: false)
        #expect(news.new.isEmpty)
        news.update(["a", "b"], isOpen: true)
        #expect(news.new.isEmpty)
        news.update(["b", "c"], isOpen: false)
        news.update(["b", "c"], isOpen: false)
        #expect(news.new == ["c"])
        #expect(news.open() == ["c"])
        #expect(news.new.isEmpty)
        news.update(["b", "c"], isOpen: false)
        #expect(news.new.isEmpty)
        // Settled by somebody else.
        news.update(["b", "c", "d"], isOpen: false)
        news.update(["b"], isOpen: false)
        #expect(news.new.isEmpty)
    }
}
