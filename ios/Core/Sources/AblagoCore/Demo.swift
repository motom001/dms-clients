import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An Ablago that lives only in memory: "Look around with sample data" on the first screen, the pictures in the README and
/// the review by Apple, who have no Ablago of their own. Everyone and everything in it is made up.
public actor DemoTransport: Transport {
    public static let address = try! ServerAddress("https://demo.example.org")

    private let german: Bool
    private var name = "Lena Becker"
    private var picture: Data?
    private var done = Set<String>()
    /// Task to person.
    private var handedOver = ["karte": "tom"]
    private var notes: [String: [String]] = [:]
    private var favourites: Set<String> = ["waschmaschine", "versichertenkarte"]
    private var scanned: [(id: String, title: String, file: Data?, name: String)] = []
    /// Post that was assigned or marked done: it leaves "New post".
    private var sorted = Set<String>()

    public init(german: Bool) { self.german = german }

    public func send(_ request: URLRequest) async throws -> (Data, Int) {
        guard let url = request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return (Data(), 404) }
        let path = parts.path.replacingOccurrences(of: "/api/v1/", with: "").split(separator: "/").map(String.init)
        let query = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        let method = request.httpMethod ?? "GET"
        switch (method, path.first, path.count) {
        case ("GET", "ich", 1):
            return json(["benutzer": ["id": "lena", "name": name], "schluessel": ["name": "iPhone", "recht": "schreiben"]])
        case ("GET", "konto", 2):
            let own: [String: Any] = ["an": true, "selbst": true, "bild": picture.map { "\($0.count)" as Any } ?? NSNull()]
            let profile: [String: Any] = [
                "id": "lena", "name": name, "email": "lena@example.org", "ablage": t("Familie Becker", "Becker family"), "profilbild": own,
            ]
            return json(profile)
        case ("PUT", "konto", 2):
            if path[1] == "profil" { name = body(request)["name"] ?? name } else { picture = request.httpBody }
            return json([String: Any]())
        case ("DELETE", "konto", 2):
            picture = nil
            return json([String: Any]())
        case ("GET", "profilbild", 2): return picture.map { ($0, 200) } ?? (Data(), 404)
        case ("GET", "ich", 2):
            return json(["neuePost": post.count, "zuErledigen": openTasks.count, "ueberfaellig": 0])
        case ("GET", "typen", _): return json(types)
        case ("GET", "aufgaben", 1): return json(openTasks)
        case ("GET", "aufgaben", 2): return json(tasks.filter { handedOver[$0["id"] as? String ?? ""] != nil })
        case ("GET", "aufgaben", 3):
            return json(["personen": people.map { ["id": $0.id, "name": $0.name, "liest": $0.canRead] }, "rollen": [Any]()])
        case ("POST", "aufgaben", 3):
            if path[2] == "delegieren" { handedOver[path[1]] = body(request)["empfaengerId"] } else { done.insert(path[1]) }
            return json([String: Any]())
        case ("GET", "mappen", 3):
            return json((notes[path[1]] ?? []).enumerated().map { ["id": "\(path[1])-\($0.offset)", "text": $0.element] })
        case ("POST", "mappen", 3) where path[2] == "notizen":
            notes[path[1], default: []].append(body(request)["text"] ?? "")
            return json([String: Any](), status: 201)
        case ("POST", "mappen", 3) where path[2] == "erinnerungen": return json([String: Any](), status: 201)
        case ("GET", "mappen", 1): return json(page(query))
        case ("GET", "mappen", 2): return details(path[1])
        case ("PUT", "mappen", 3):
            favourites.insert(path[1])
            return json([String: Any]())
        case ("DELETE", "mappen", 3):
            favourites.remove(path[1])
            return json([String: Any]())
        case ("DELETE", "mappen", 2):
            scanned.removeAll { $0.id == path[1] }
            return json([String: Any]())
        case ("POST", "post", 1):
            let values = body(request)
            let item = (id: "scan-\(scanned.count + 1)", title: values["betreff"] ?? t("Neue Post", "New post"), file: Data?.none, name: "")
            scanned.insert(item, at: 0)
            return json(folder(item.id, "post", item.title, ["stand": "Neu"]), status: 201)
        case ("POST", "mappen", 3):
            guard let index = scanned.firstIndex(where: { $0.id == path[1] }) else { return (Data(), 404) }
            scanned[index].file = request.httpBody
            scanned[index].name = query["name"] ?? "Scan.pdf"
            return json([String: Any](), status: 201)
        case ("GET", "post", 3) where path[2] == "erkennung": return json(recognition(path[1]))
        case ("POST", "post", 3) where path[2] == "zuordnen":
            guard post.contains(where: { $0["id"] as? String == path[1] }) else { return (Data(), 404) }
            sorted.insert(path[1])
            return json([String: Any]())
        case ("PUT", "mappen", 2):
            sorted.insert(path[1])
            return json(folder(path[1], "post", "", ["stand": "Erledigt"]))
        case ("GET", "dokumente", 3): return path[2] == "fassung" ? (Self.pdf(lines(path[1])), 200) : document(path[1])
        case ("POST", "dokumente", 3):
            struct Question: Decodable { let passwort: String? }
            let typed = request.httpBody.flatMap { try? JSONDecoder().decode(Question.self, from: $0) }?.passwort
            let protection: [String: Any] = ["art": "passwort", "entsperrt": typed == nil ? NSNull() as Any : [String: String]() as Any]
            return json(["pdfSchutz": protection])
        default: return json(["fehler": t("Das gibt es in den Beispieldaten nicht.", "The sample data does not have this.")], status: 404)
        }
    }

    private func body(_ request: URLRequest) -> [String: String] {
        request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: String] ?? [:]
    }

    // MARK: Contents

    private var people: [(id: String, name: String, canRead: Bool)] { [("tom", "Tom Becker", true), ("jonas", "Jonas Becker", false)] }

    private func t(_ de: String, _ en: String) -> String { german ? de : en }

    /// A date some days from now, so the deadlines of the demo are never over.
    private func inDays(_ days: Int) -> String {
        let day = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2027, parts.month ?? 1, parts.day ?? 1)
    }

    private var types: [[String: Any]] {
        func type(_ id: String, _ name: String, system: String? = nil, _ fields: [(String, String, String)]) -> [String: Any] {
            var value: [String: Any] = [
                "id": id, "name": name, "schluessel": id,
                "felder": fields.map { ["key": $0.0, "label": $0.1, "typ": $0.2] },
                "register": [["key": "allgemein", "name": t("Allgemein", "General"), "art": "felder", "felder": fields.map(\.0)]],
            ]
            if let system { value["system"] = system }
            return value
        }
        return [
            type("post", t("Post", "Post"), system: "post", [
                ("von", t("Von", "From"), "text"), ("datum", t("Datum", "Date"), "datum"),
            ]),
            type("geraet", t("Gerät", "Device"), [
                ("hersteller", t("Hersteller", "Manufacturer"), "text"), ("modell", t("Modell", "Model"), "text"),
                ("seriennummer", t("Seriennummer", "Serial number"), "text"), ("kaufpreis", t("Kaufpreis", "Price"), "betrag"),
                ("garantie_bis", t("Garantie bis", "Warranty until"), "datum"), ("haendler", t("Händler", "Shop"), "referenz"),
            ]),
            type("vertrag", t("Vertrag", "Contract"), [
                ("versicherer", t("Versicherer", "Insurer"), "referenz"),
                ("nummer", t("Versicherungsnummer", "Policy number"), "text"), ("jaehrlich", t("Jährlich", "Per year"), "betrag"),
                ("naechste_zahlung", t("Nächste Zahlung", "Next payment"), "datum"),
            ]),
            type("rechnung", t("Rechnung", "Invoice"), [
                ("betrag", t("Betrag", "Amount"), "betrag"), ("datum", t("Datum", "Date"), "datum"),
                ("geraet", t("Gerät", "Device"), "referenz"), ("haendler", t("Händler", "Shop"), "referenz"),
            ]),
            type("organisation", t("Organisation", "Organisation"), [
                ("ort", t("Ort", "Town"), "text"), ("telefon", t("Telefon", "Phone"), "text"),
            ]),
            type("ausweis", t("Ausweis", "Identity card"), [
                ("nummer", t("Nummer", "Number"), "text"), ("gueltig_bis", t("Gültig bis", "Valid until"), "datum"),
            ]),
        ]
    }

    private func folder(_ id: String, _ type: String, _ title: String, _ values: [String: Any]) -> [String: Any] {
        ["id": id, "typId": type, "titel": title, "werte": values]
    }

    private var folders: [[String: Any]] {
        [
            folder("waschmaschine", "geraet", t("Waschmaschine Wavia WM 714", "Washing machine Wavia WM 714"), [
                "hersteller": "Wavia", "modell": "WM 714", "seriennummer": "WV714-2107-55931",
                "kaufpreis": ["betrag": 549.0, "waehrung": "EUR"], "garantie_bis": inDays(210), "haendler": "elektro",
            ]),
            folder("hausrat", "vertrag", t("Hausratversicherung", "Home contents insurance"), [
                "versicherer": "lindgruen", "nummer": "HR-3381-2207",
                "jaehrlich": ["betrag": 104.9, "waehrung": "EUR"], "naechste_zahlung": inDays(15),
            ]),
            folder("versichertenkarte", "ausweis", t("Versichertenkarte Lena", "Health insurance card Lena"), [
                "nummer": "X000000000", "gueltig_bis": inDays(800),
            ]),
            folder("kaufrechnung", "rechnung", t("Rechnung Waschmaschine", "Invoice washing machine"), [
                "betrag": ["betrag": 549.0, "waehrung": "EUR"], "datum": inDays(-520), "geraet": "waschmaschine", "haendler": "elektro",
            ]),
            folder("lindgruen", "organisation", "Lindgrün Versicherung AG", ["ort": "Ahornfeld", "telefon": "0123 456789"]),
            folder("elektro", "organisation", "Elektro Beispiel", ["ort": "Ahornfeld"]),
        ]
    }

    private var post: [[String: Any]] { allPost.filter { !sorted.contains($0["id"] as? String ?? "") } }

    private var allPost: [[String: Any]] {
        scanned.map { folder($0.id, "post", $0.title, ["stand": "Neu", "datum": inDays(0)]) } + [
            folder("strom", "post", t("Ahornstrom – Abschlag 2027", "Ahornstrom – instalments 2027"), [
                "stand": "Neu", "von": "Ahornstrom GmbH", "datum": inDays(-1),
            ]),
            folder("rauchmelder", "post", t("Wohnbau Ahornfeld – Rauchmelder", "Wohnbau Ahornfeld – smoke detectors"), [
                "stand": "Neu", "von": "Wohnbau Ahornfeld", "datum": inDays(-2),
            ]),
        ]
    }

    /// What Ablago would have read in the sample letters; a fresh scan is still being read.
    private func recognition(_ id: String) -> [String: Any] {
        func target(_ folder: String, _ title: String, _ reason: String) -> [String: Any] {
            ["mappeId": folder, "titel": title, "gruende": [reason]]
        }
        switch id {
        case "strom":
            return [
                "dokumente": 1, "absender": [Any](), "eindeutig": NSNull(),
                "angaben": ["datum": ["wert": inDays(-1)], "betrag": ["wert": ["betrag": 58.0, "waehrung": "EUR"]],
                            "nummern": [["label": t("Kundennummer", "Customer number"), "wert": "100-4711"]]],
                "ziele": [target("hausrat", t("Hausratversicherung", "Home contents insurance"), t("Ähnliche Post", "Similar post"))],
            ]
        case "rauchmelder":
            return [
                "dokumente": 1, "absender": [Any](), "eindeutig": NSNull(),
                "angaben": ["datum": ["wert": inDays(-2)], "nummern": [Any]()],
                "ziele": [target("waschmaschine", t("Waschmaschine Wavia WM 714", "Washing machine Wavia WM 714"), t("Wort im Brief", "Word in the letter"))],
            ]
        default:
            return [
                "dokumente": 1,
                "absender": [["mappeId": "lindgruen", "titel": "Lindgrün Versicherung AG", "stark": true,
                              "gruende": [t("Versicherungsnummer HR-3381-2207", "Policy number HR-3381-2207")]]],
                "eindeutig": "lindgruen",
                "angaben": ["datum": ["wert": inDays(0)], "betrag": ["wert": ["betrag": 104.9, "waehrung": "EUR"]],
                            "nummern": [["label": t("Versicherungsnummer", "Policy number"), "wert": "HR-3381-2207"]]],
                "ziele": [target("hausrat", t("Hausratversicherung", "Home contents insurance"), t("Versicherungsnummer HR-3381-2207", "Policy number HR-3381-2207"))],
            ]
        }
    }

    /// Still to be done by the person who looks around.
    private var openTasks: [[String: Any]] { tasks.filter { handedOver[$0["id"] as? String ?? ""] == nil } }

    private var tasks: [[String: Any]] {
        let all: [[String: Any]] = [
            [
                "id": "beitrag", "mappeId": "hausrat", "empfaengerId": "lena", "art": "frist", "datum": inDays(15),
                "text": t("Beitrag 2027 zahlen", "Pay the premium for 2027"),
                "mappeTitel": t("Hausratversicherung", "Home contents insurance"),
            ],
            [
                "id": "flusensieb", "mappeId": "waschmaschine", "empfaengerId": "lena", "art": "erinnerung", "datum": inDays(28),
                "text": t("Flusensieb reinigen", "Clean the lint filter"),
                "mappeTitel": t("Waschmaschine Wavia WM 714", "Washing machine Wavia WM 714"),
            ],
            [
                "id": "karte", "mappeId": "versichertenkarte", "empfaengerId": "lena", "art": "manuell",
                "text": t("Neues Foto für die Karte schicken", "Send a new photo for the card"),
                "mappeTitel": t("Versichertenkarte Lena", "Health insurance card Lena"),
            ],
        ]
        return all.filter { !done.contains($0["id"] as? String ?? "") }.map { task in
            guard let holder = people.first(where: { $0.id == handedOver[task["id"] as? String ?? ""] }) else { return task }
            return task.merging(["empfaengerId": holder.id, "empfaengerName": holder.name]) { _, new in new }
        }
    }

    private func page(_ query: [String: String]) -> [String: Any] {
        var found: [[String: Any]]
        var excerpts: [String: Any] = [:]
        switch query["sicht"] {
        case "favoriten": found = folders.filter { favourites.contains($0["id"] as? String ?? "") }
        case "link": found = post
        default:
            let words = (query["suche"] ?? "").lowercased().split(separator: " ")
            found = (folders + allPost).filter { folder in
                let text = "\(folder["titel"] ?? "") \(folder["werte"] ?? "")".lowercased()
                return words.allSatisfy { text.contains($0) }
            }
            for folder in folders where !words.isEmpty {
                guard let id = folder["id"] as? String, let hit = excerpt(id, words.map(String.init)) else { continue }
                excerpts[id] = hit
                if !found.contains(where: { $0["id"] as? String == id }) { found.append(folder) }
            }
        }
        return ["gesamt": found.count, "von": 0, "mappen": found, "ausschnitte": excerpts]
    }

    /// The line of a document that holds all words, marked like Ablago does.
    private func excerpt(_ folder: String, _ words: [String]) -> [String: String]? {
        for (id, name) in documents(folder) {
            for line in lines(id) where words.allSatisfy({ line.lowercased().contains($0) }) {
                var marked = line
                for word in words {
                    if let range = marked.range(of: word, options: .caseInsensitive) { marked.replaceSubrange(range, with: "\u{2}\(marked[range])\u{3}") }
                }
                return ["dokument": name, "text": marked]
            }
        }
        return nil
    }

    private func documents(_ id: String) -> [(String, String)] {
        switch id {
        case "waschmaschine": [("kassenbon", t("Kassenbon.pdf", "Receipt.pdf")), ("anleitung", t("Anleitung.pdf", "Manual.pdf"))]
        case "hausrat": [("beitragsrechnung", t("Beitragsrechnung 2027.pdf", "Premium 2027.pdf")), ("police", "Police.pdf")]
        case "versichertenkarte": [("karte", t("Versichertenkarte.pdf", "Insurance card.pdf"))]
        case "strom": [("abschlag", t("Abschlagsplan 2027.pdf", "Instalments 2027.pdf"))]
        case "rauchmelder": [("ankuendigung", t("Ankündigung.pdf", "Notice.pdf"))]
        default: scanned.filter { $0.id == id && $0.file != nil }.map { ($0.id, $0.name) }
        }
    }

    private func details(_ id: String) -> (Data, Int) {
        guard let folder = (folders + allPost).first(where: { $0["id"] as? String == id }) else { return json([String: Any](), status: 404) }
        let references = Dictionary(uniqueKeysWithValues: folders.map { folder in
            (folder["id"] as? String ?? "", ["titel": folder["titel"] ?? "", "typId": folder["typId"] ?? ""])
        })
        let backlinks: [[String: Any]] = folders.flatMap { source in
            (source["werte"] as? [String: Any] ?? [:]).filter { $0.value as? String == id }.map { field in
                ["quelleId": source["id"] ?? "", "quelleTypId": source["typId"] ?? "", "feldKey": field.key, "titel": source["titel"] ?? ""]
            }
        }
        return json([
            "mappe": folder, "favorit": favourites.contains(id), "bezuege": references, "rueckverweise": backlinks,
            "aufgaben": tasks.filter { $0["mappeId"] as? String == id },
            "dokumente": documents(id).map { ["id": $0.0, "name": $0.1, "mime": "application/pdf", "groesse": 24_000, "ocr": ["seiten": 1]] },
        ])
    }

    private func document(_ id: String) -> (Data, Int) {
        if let file = scanned.first(where: { $0.id == id })?.file { return (file, 200) }
        return (Self.pdf(lines(id)), 200)
    }

    private func lines(_ id: String) -> [String] {
        switch id {
        case "kassenbon": ["Elektro Beispiel, Ahornfeld", "", "Wavia WM 714", "WV714-2107-55931", "", "549,00 EUR"]
        case "beitragsrechnung": ["Lindgrün Versicherung AG", "", t("Beitragsrechnung 2027", "Premium 2027"), "HR-3381-2207", "", "104,90 EUR"]
        case "karte": ["Gesundkasse Nord", "", "Lena Becker", "X000000000"]
        default: ["Ablago", "", t("Beispieldokument", "Sample document"), t("Alle Angaben sind erfunden.", "Everything here is made up.")]
        }
    }

    private func json(_ value: Any, status: Int = 200) -> (Data, Int) {
        ((try? JSONSerialization.data(withJSONObject: value)) ?? Data(), status)
    }

    /// A page with a few lines of text, without any drawing library.
    static func pdf(_ lines: [String]) -> Data {
        let text = lines.map { line in
            let safe = line.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "(", with: "\\(").replacingOccurrences(of: ")", with: "\\)")
            return "(\(safe)) Tj T*"
        }.joined(separator: "\n")
        let stream = "BT /F1 22 Tf 34 TL 60 740 Td\n\(text)\nET"
        let length = stream.data(using: .isoLatin1, allowLossyConversion: true)?.count ?? 0
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 5 0 R /Resources << /Font << /F1 4 0 R >> >> >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
            "<< /Length \(length) >>\nstream\n\(stream)\nendstream",
        ]
        var data = Data("%PDF-1.4\n".utf8)
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(data.count)
            data.append("\(index + 1) 0 obj\n\(object)\nendobj\n".data(using: .isoLatin1, allowLossyConversion: true) ?? Data())
        }
        let start = data.count
        var end = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { end += String(format: "%010d 00000 n \n", offset) }
        end += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(start)\n%%EOF\n"
        data.append(Data(end.utf8))
        return data
    }
}
