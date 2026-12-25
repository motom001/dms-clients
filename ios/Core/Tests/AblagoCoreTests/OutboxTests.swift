import Foundation
import Testing
@testable import AblagoCore

@Suite("Outbox")
struct OutboxTests {
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private func letter(_ name: String, _ created: TimeInterval) -> Delivery {
        Delivery(name: name, mime: "application/pdf", subject: name, channel: "Scan", created: Date(timeIntervalSince1970: created))
    }

    @Test func keepsLettersUntilTheyAreGone() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let store = OutboxStore(folder: base)
        let (first, second) = (letter("A.pdf", 1), letter("B.pdf", 2))
        try store.keep(Data("bb".utf8), second)
        try store.keep(Data("a".utf8), first)
        // Another process, like the share extension, sees the same.
        #expect(OutboxStore(folder: base).all() == [first, second])
        #expect(store.size(second.id) == 2)

        store.remove(first.id)
        #expect(store.size(first.id) == nil)
        // An answer that comes after deleting does not bring the letter back.
        try store.update(first)
        #expect(store.all() == [second])
        store.removeAll()
        #expect(store.all().isEmpty)
    }

    @Test func takesOverWhatTheOldVersionLeft() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let old = base.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let id = UUID()
        let note = #"{"id":"\#(id.uuidString)","name":"Scan.pdf","mime":"application/pdf","channel":"Scan","created":1,"postId":"p-1"}"#
        try Data(note.utf8).write(to: old.appendingPathComponent("\(id.uuidString).json"))
        try Data("abc".utf8).write(to: old.appendingPathComponent("\(id.uuidString).data"))

        let store = OutboxStore(folder: base.appendingPathComponent("new"), movingFrom: old)
        #expect(store.all().map(\.postId) == ["p-1"])
        #expect(store.size(id) == 3)
        #expect(try FileManager.default.contentsOfDirectory(atPath: old.path).isEmpty)
    }

    @Test func triesLessAndLessOften() {
        var plan = RetryPlan()
        #expect((0..<8).map { _ in plan.next() } == [5, 10, 20, 40, 80, 160, 300, 300].map { .seconds($0) })
        plan.reset()
        #expect(plan.next() == .seconds(5))
    }
}
