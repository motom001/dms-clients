import Foundation
import Testing
@testable import AblagoCore

@Suite("Reminders")
struct RemindersTests {
    private let berlin: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private func task(_ id: String, date: String?, done: String? = nil) -> AblagoTask {
        AblagoTask(id: id, folderId: "m1", recipientId: "u1", kind: "frist", text: "Beitrag zahlen", date: date, done: done, folderTitle: nil)
    }

    private func time(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        berlin.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func asksOnlyOnceAndOnlyForADeadline() {
        let undated = task("a1", date: nil)
        let dated = task("a2", date: "2027-01-15")
        #expect(Reminders.question(.open, [undated]) == nil)
        #expect(Reminders.question(.open, [undated, dated])?.id == "a2")
        #expect(Reminders.question(.open, [task("a3", date: "2027-01-15", done: "2026-12-20")]) == nil)
        #expect(Reminders.question(.yes, [dated]) == nil)
        #expect(Reminders.question(.no, [dated]) == nil)
    }

    @Test func threeDaysBeforeAtNineInTheMorning() {
        let plan = Reminders.plan([task("a1", date: "2027-01-15")], now: time(2026, 12, 25), calendar: berlin)
        #expect(plan == [Reminders.Reminder(id: "frist-a1", taskId: "a1", at: time(2027, 1, 12, 9))])
    }

    @Test func everyLibraryHasItsOwn() {
        let plan = Reminders.plan([task("a1", date: "2027-01-15")], in: "L2", now: time(2026, 12, 25), calendar: berlin)
        #expect(plan.map(\.id) == [Reminders.id(of: "a1", in: "L2")])
        #expect(Reminders.belongs(plan[0].id, to: "L2"))
        #expect(!Reminders.belongs(plan[0].id, to: ""))
        #expect(!Reminders.belongs(plan[0].id, to: "L"))
        #expect(Reminders.belongs("frist-a1", to: ""))
        #expect(!Reminders.belongs("something", to: ""))
        let many = (1...9).map { task("a\($0)", date: "2027-01-15") }
        #expect(Reminders.plan(many, most: 4, now: time(2026, 12, 25), calendar: berlin).count == 4)
    }

    @Test func onTheDayWhenThreeDaysBeforeHavePassed() {
        let now = time(2027, 1, 14)
        #expect(Reminders.plan([task("a1", date: "2027-01-15")], now: now, calendar: berlin).map(\.at) == [time(2027, 1, 15, 9)])
        // The morning of the day has passed too: nothing left to remind of.
        #expect(Reminders.plan([task("a1", date: "2027-01-15")], now: time(2027, 1, 15), calendar: berlin).isEmpty)
    }

    @Test func leavesOutWhatIsDoneOrUndated() {
        let tasks = [task("a1", date: nil), task("a2", date: "2027-02-01", done: "2026-12-24"), task("a3", date: "unklar")]
        #expect(Reminders.plan(tasks, now: time(2026, 12, 25), calendar: berlin).isEmpty)
    }

    @Test func theNearestFirstAndNoMoreThanIOSKeeps() {
        let start = time(2026, 12, 25)
        let tasks = (0..<80).map { index in
            let day = berlin.date(byAdding: .day, value: 80 - index, to: start)!
            let parts = berlin.dateComponents([.year, .month, .day], from: day)
            return task("a\(index)", date: String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!))
        }
        let plan = Reminders.plan(tasks, now: start, calendar: berlin)
        #expect(plan.count == Reminders.most)
        // Tomorrow's deadline is reminded of on its day, the one in four days three days before: both tomorrow morning.
        #expect(plan.first?.at == time(2026, 12, 26, 9))
        #expect(plan.contains { $0.taskId == "a79" })
        #expect(!plan.contains { $0.taskId == "a0" })
        #expect(plan.map(\.at) == plan.map(\.at).sorted())
    }
}
