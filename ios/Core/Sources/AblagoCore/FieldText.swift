import Foundation

/// Writes the values of a folder the way a person reads them, in the language and the formats of the device.
public struct FieldText: Sendable {
    /// One line on the folder's page. `links` leads to other folders.
    public struct Line: Sendable, Identifiable {
        public struct Link: Sendable, Hashable {
            public let id: String
            public let title: String
        }

        public let id: String
        public let label: String
        public let text: String
        public let links: [Link]
    }

    public let locale: Locale
    public let yes: String
    public let no: String

    public init(locale: Locale, yes: String, no: String) {
        self.locale = locale
        self.yes = yes
        self.no = no
    }

    public var language: String { locale.language.languageCode?.identifier ?? "en" }

    /// All filled fields in the order of the registers; hidden registers, tables and passwords stay in the browser.
    public func lines(_ type: FolderType, _ values: [String: JSONValue], _ references: [String: Reference]) -> [Line] {
        let byKey = Dictionary(type.fields.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let registers = (type.registers ?? []).filter { $0.kind == "felder" }
        var order = registers.filter { $0.hidden != true }.flatMap { $0.fields ?? [] }
        if registers.isEmpty { order = type.fields.map(\.key) }
        var seen = Set<String>()
        return order.compactMap { key in
            guard seen.insert(key).inserted, let field = byKey[key], let value = values[key] else { return nil }
            return line(field, value, references)
        }
    }

    func line(_ field: Field, _ value: JSONValue, _ references: [String: Reference]) -> Line? {
        let label = field.label(in: language)
        if field.kind == "referenz" {
            let links = value.strings.compactMap { id in
                references[id]?.title.nonEmpty.map { Line.Link(id: id, title: $0) }
            }
            return links.isEmpty
                ? nil : Line(id: field.key, label: label, text: links.map(\.title).joined(separator: ", "), links: links)
        }
        guard let text = text(field, value), !text.isEmpty else { return nil }
        return Line(id: field.key, label: label, text: text, links: [])
    }

    func text(_ field: Field, _ value: JSONValue) -> String? {
        switch field.kind {
        case "betrag":
            guard let amount = value["betrag"]?.number else { return nil }
            return amount.formatted(.currency(code: value["waehrung"]?.string ?? "EUR").locale(locale))
        case "zahl":
            return value.number.map(number) ?? value.string
        case "prozent":
            return value.number.map { number($0) + "\u{A0}%" } ?? value.string
        case "datum":
            return value.string.map { date($0, precision: field.precision) }
        case "zeitraum":
            return period(value)
        case "janein":
            return value.bool.map { $0 ? yes : no }
        case "auswahl":
            return value.strings.map { field.option($0, in: language) }.joined(separator: ", ")
        case "text":
            guard let text = value.string else { return nil }
            return field.format == "iban" ? Self.groupedIBAN(text) : text
        case "langtext", "formatiert":
            return value.string
        // Passwords, tables, combined fields and kinds of a later Ablago: the browser shows them.
        default:
            return nil
        }
    }

    /// `2027-01-15` as a date of the device; with less precision only month and year.
    public func date(_ iso: String, precision: String? = nil) -> String {
        guard let day = Self.day(iso) else { return iso }
        var style = Date.FormatStyle(locale: locale, calendar: Self.calendar, timeZone: .gmt)
        switch precision {
        case "jahr": style = style.year()
        case "monat": style = style.month(.twoDigits).year()
        default: style = style.day(.twoDigits).month(.twoDigits).year()
        }
        return day.formatted(style)
    }

    /// Whole days from today to a date: 0 today, negative when it is over.
    public static func days(until iso: String, from now: Date = .now, in calendar: Calendar = .current) -> Int? {
        guard let target = day(iso) else { return nil }
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        guard let start = Self.calendar.date(from: today) else { return nil }
        return Self.calendar.dateComponents([.day], from: start, to: target).day
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func day(_ iso: String) -> Date? {
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard iso.count >= 10, parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...10)).locale(locale))
    }

    private func period(_ value: JSONValue) -> String? {
        guard let count = value["anzahl"]?.number, let unit = value["einheit"]?.string else { return nil }
        let units: [String: (de: (String, String), en: (String, String))] = [
            "tage": (("Tag", "Tage"), ("day", "days")),
            "wochen": (("Woche", "Wochen"), ("week", "weeks")),
            "monate": (("Monat", "Monate"), ("month", "months")),
            "jahre": (("Jahr", "Jahre"), ("year", "years")),
        ]
        guard let names = units[unit] else { return nil }
        let words = language == "de" ? names.de : names.en
        return "\(number(count)) \(count == 1 ? words.0 : words.1)"
    }

    static func groupedIBAN(_ text: String) -> String {
        let plain = text.filter { !$0.isWhitespace }
        guard plain.count >= 15, plain.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return text }
        return stride(from: 0, to: plain.count, by: 4)
            .map { String(plain.dropFirst($0).prefix(4)) }
            .joined(separator: " ")
    }
}
