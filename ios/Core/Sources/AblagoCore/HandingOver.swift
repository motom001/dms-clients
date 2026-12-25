import Foundation

/// Somebody a task can go to: a person, or a role whose members all see it.
public struct Recipient: Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    /// nil for a person.
    public let members: Int?
    /// May read the folder of the task. Without that the task would be of no use there.
    public let canRead: Bool
    public let isAway: Bool

    public var isRole: Bool { members != nil }
}

/// Who can get one task, people first.
struct Recipients: Decodable {
    struct Entry: Decodable {
        let id: String
        let name: String
        let liest: Bool?
        let abwesend: Bool?
        let mitglieder: Int?
    }

    let personen: [Entry]
    let rollen: [Entry]?

    var all: [Recipient] {
        func recipients(_ entries: [Entry], isRole: Bool) -> [Recipient] {
            entries.map {
                Recipient(id: $0.id, name: $0.name, members: isRole ? $0.mitglieder ?? 0 : nil, canRead: $0.liest ?? true, isAway: $0.abwesend ?? false)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return recipients(personen, isRole: false) + recipients(rollen ?? [], isRole: true)
    }
}

public struct Note: Decodable, Sendable, Identifiable {
    public let id: String
    /// Markdown.
    public let text: String
    public let created: String?

    enum CodingKeys: String, CodingKey { case id, text, created = "erstellt" }
}

/// "Later": the day on which Ablago reminds again.
public enum Later: String, CaseIterable, Sendable {
    case tomorrow
    case weekend
    case nextWeek

    /// `2027-01-15`: tomorrow, the next Saturday or the next Monday after today, in the person's own calendar.
    public func day(from now: Date = .now, in calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let day: Date? = switch self {
        case .tomorrow: gregorian.date(byAdding: .day, value: 1, to: now)
        case .weekend: gregorian.nextDate(after: now, matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)
        case .nextWeek: gregorian.nextDate(after: now, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)
        }
        let parts = gregorian.dateComponents([.year, .month, .day], from: day ?? now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// How urgent a task is, for the dot in front of it.
public enum Urgency: Sendable {
    case overdue
    case soon
    case calm

    /// Days that count as soon.
    public static let soonDays = 21

    public init(date: String?, now: Date = .now, calendar: Calendar = .current) {
        guard let date, let days = FieldText.days(until: date, from: now, in: calendar) else {
            self = .calm
            return
        }
        self = days < 0 ? .overdue : days <= Self.soonDays ? .soon : .calm
    }
}
