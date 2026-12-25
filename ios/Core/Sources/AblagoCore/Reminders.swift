import Foundation

/// When the iPhone reminds of a deadline: a few days before, in the morning, and only for what still lies ahead.
/// The app hands the plan to iOS; nothing leaves the iPhone for it.
public enum Reminders {
    /// What the person said when the app asked once.
    public enum Choice: String, Sendable {
        /// Not asked yet: the app asks when it sees the first deadline.
        case open
        case yes
        case no
    }

    public struct Reminder: Equatable, Sendable {
        /// The name iOS keeps it under, so that a later plan can take it back.
        public let id: String
        public let taskId: String
        public let at: Date
    }

    /// Days before the deadline.
    public static let daysBefore = 3
    /// At nine in the morning, the person's own time.
    public static let hour = 9
    /// iOS keeps at most 64 planned reminders of one app; the nearest come first.
    public static let most = 60
    public static let prefix = "frist-"

    /// The name of a reminder says which library it belongs to, so that planning one leaves the others alone. The library
    /// connected before the app could hold several has no name of its own.
    public static func id(of taskId: String, in library: String) -> String {
        prefix + (library.isEmpty ? "" : library + "/") + taskId
    }

    public static func belongs(_ id: String, to library: String) -> Bool {
        guard id.hasPrefix(prefix) else { return false }
        let parts = id.dropFirst(prefix.count).split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        return (parts.count == 2 ? String(parts[0]) : "") == library
    }

    /// The task to name in the question, or nil: asked only once, and only when there is a deadline to remind of.
    public static func question(_ choice: Choice, _ tasks: [AblagoTask]) -> AblagoTask? {
        guard choice == .open else { return nil }
        return tasks.first { $0.done == nil && $0.date.flatMap(day) != nil }
    }

    /// One reminder for each open deadline: three days before; when that has passed, on the day itself.
    public static func plan(
        _ tasks: [AblagoTask], in library: String = "", most: Int = most, now: Date = .now, calendar: Calendar = .current
    ) -> [Reminder] {
        let reminders = tasks.compactMap { task -> Reminder? in
            guard task.done == nil, let date = task.date, var parts = day(date) else { return nil }
            parts.hour = hour
            guard let deadline = calendar.date(from: parts) else { return nil }
            let early = calendar.date(byAdding: .day, value: -daysBefore, to: deadline)
            guard let at = [early, deadline].compactMap({ $0 }).first(where: { $0 > now }) else { return nil }
            return Reminder(id: id(of: task.id, in: library), taskId: task.id, at: at)
        }
        return Array(reminders.sorted { ($0.at, $0.id) < ($1.at, $1.id) }.prefix(most))
    }

    /// `2027-01-15` as a day in the person's own calendar, not in UTC.
    private static func day(_ iso: String) -> DateComponents? {
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard iso.count >= 10, parts.count == 3 else { return nil }
        return DateComponents(year: parts[0], month: parts[1], day: parts[2])
    }
}
