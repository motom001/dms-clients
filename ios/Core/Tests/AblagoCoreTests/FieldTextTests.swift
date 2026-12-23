import Foundation
import Testing
@testable import AblagoCore

@Suite("Field text")
struct FieldTextTests {
    private let german = FieldText(locale: Locale(identifier: "de_DE"), yes: "Ja", no: "Nein")
    private let english = FieldText(locale: Locale(identifier: "en_GB"), yes: "Yes", no: "No")

    private func field(_ kind: String, _ more: String = "") throws -> Field {
        try JSONDecoder().decode(Field.self, from: Data(#"{"key":"f","label":"Feld","typ":"\#(kind)"\#(more)}"#.utf8))
    }

    private func value(_ json: String) throws -> JSONValue {
        try JSONDecoder().decode([JSONValue].self, from: Data("[\(json)]".utf8))[0]
    }

    /// Foundation separates numbers and signs with different kinds of spaces, depending on the system.
    private func plain(_ text: String?) -> String? {
        text.map { String($0.map { $0.isWhitespace ? " " : $0 }) }
    }

    @Test func amountsNumbersAndDates() throws {
        #expect(plain(german.text(try field("betrag"), try value(#"{"betrag":1104.9,"waehrung":"EUR"}"#))) == "1.104,90 €")
        #expect(plain(english.text(try field("betrag"), try value(#"{"betrag":49.9,"waehrung":"EUR"}"#))) == "€49.90")
        #expect(plain(german.text(try field("prozent"), try value("19"))) == "19 %")
        #expect(german.text(try field("datum"), try value(#""2027-01-05""#)) == "05.01.2027")
        #expect(german.text(try field("datum", #","genauigkeit":"jahr""#), try value(#""2031-12-31""#)) == "2031")
        #expect(plain(german.text(try field("zeitraum"), try value(#"{"anzahl":1,"einheit":"monate"}"#))) == "1 Monat")
        #expect(plain(english.text(try field("zeitraum"), try value(#"{"anzahl":3,"einheit":"monate"}"#))) == "3 months")
        #expect(german.text(try field("janein"), try value("false")) == "Nein")
    }

    @Test func choicesInTheLanguageOfThePerson() throws {
        let choice = try field("auswahl", #","beschriftungen":{"en":{"label":"Field","optionen":{"Neu":"New"}}}"#)
        #expect(english.text(choice, try value(#"["Neu","Alt"]"#)) == "New, Alt")
        #expect(german.text(choice, try value(#""Neu""#)) == "Neu")
        #expect(english.line(choice, try value(#""Neu""#), [:])?.label == "Field")
    }

    @Test func ibanInGroups() throws {
        let iban = try field("text", #","format":"iban""#)
        #expect(german.text(iban, try value(#""DE02120300000000202051""#)) == "DE02 1203 0000 0000 2020 51")
    }

    @Test func passwordsAndUnknownKindsStayAway() throws {
        #expect(german.line(try field("passwort"), try value(#"{"gesetzt":true,"lesbar":true}"#), [:]) == nil)
        #expect(german.line(try field("hologramm"), try value(#""x""#), [:]) == nil)
    }

    @Test func linksWithoutPermissionDoNotShowTheirId() throws {
        let link = try field("referenz")
        let known = try JSONDecoder().decode([String: Reference].self, from: Data(#"{"a":{"titel":"Wavia","typId":"t"},"b":{}}"#.utf8))
        #expect(german.line(link, try value(#"["a","b","c"]"#), known)?.links.map(\.id) == ["a"])
        #expect(german.line(link, try value(#""b""#), known) == nil)
    }

    @Test func daysUntil() throws {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let evening = try #require(ISO8601DateFormatter().date(from: "2026-12-22T22:59:00Z"))
        #expect(FieldText.days(until: "2026-12-22", from: evening, in: berlin) == 0)
        #expect(FieldText.days(until: "2027-01-01", from: evening, in: berlin) == 10)
        #expect(FieldText.days(until: "2026-12-21", from: evening, in: berlin) == -1)
        #expect(FieldText.days(until: "irgendwann") == nil)
    }
}
