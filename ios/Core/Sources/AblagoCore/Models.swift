import Foundation

// The parts of Ablago's API v1 the app reads. The names on the wire are German (`mappe`, `aufgabe`); here they are English
// as in the glossary. Everything that a later Ablago may leave out or extend is optional, unknown fields are ignored.

public struct Me: Decodable, Sendable {
    public struct User: Decodable, Sendable {
        public let id: String
        public let name: String
    }

    public struct Key: Decodable, Sendable {
        public let name: String?
        public let recht: String?
    }

    public let user: User
    public let key: Key?

    enum CodingKeys: String, CodingKey { case user = "benutzer", key = "schluessel" }

    /// "Read and write" – with less the app could not put post into Ablago.
    public var canWrite: Bool { key?.recht == "schreiben" }
}

public struct Counters: Decodable, Equatable, Sendable {
    public let newPost: Int
    public let toDo: Int
    public let overdue: Int

    enum CodingKeys: String, CodingKey { case newPost = "neuePost", toDo = "zuErledigen", overdue = "ueberfaellig" }
}

public struct FolderType: Decodable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let key: String?
    public let system: String?
    public let fields: [Field]
    public let registers: [Register]?
    let labels: [String: Labels]?

    struct Labels: Decodable, Sendable { let name: String? }

    enum CodingKeys: String, CodingKey {
        case id, name, system
        case key = "schluessel", fields = "felder", registers = "register", labels = "beschriftungen"
    }

    public func name(in language: String) -> String { labels?[language]?.name.nonEmpty ?? name }
}

public struct Register: Decodable, Sendable {
    public let key: String
    public let name: String
    public let kind: String
    public let fields: [String]?
    public let hidden: Bool?

    enum CodingKeys: String, CodingKey { case key, name, kind = "art", fields = "felder", hidden = "ausgeblendet" }
}

public struct Field: Decodable, Sendable {
    public let key: String
    public let label: String
    /// Kind of field, e.g. `betrag`, `datum`, `referenz`. A text, so a new kind breaks nothing.
    public let kind: String
    public let precision: String?
    public let decimals: Int?
    public let format: String?
    let labels: [String: Labels]?

    struct Labels: Decodable, Sendable {
        let label: String?
        let options: [String: String]?
        enum CodingKeys: String, CodingKey { case label, options = "optionen" }
    }

    enum CodingKeys: String, CodingKey {
        case key, label, format
        case kind = "typ", precision = "genauigkeit", decimals = "nachkomma", labels = "beschriftungen"
    }

    public func label(in language: String) -> String { labels?[language]?.label.nonEmpty ?? label }
    public func option(_ value: String, in language: String) -> String { labels?[language]?.options?[value].nonEmpty ?? value }
}

public struct Folder: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let typeId: String
    public let title: String
    public let values: [String: JSONValue]
    public let created: String?

    enum CodingKeys: String, CodingKey { case id, typeId = "typId", title = "titel", values = "werte", created = "erstellt" }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        typeId = try box.decode(String.self, forKey: .typeId)
        title = try box.decodeIfPresent(String.self, forKey: .title) ?? ""
        values = try box.decodeIfPresent([String: JSONValue].self, forKey: .values) ?? [:]
        created = try box.decodeIfPresent(String.self, forKey: .created)
    }
}

/// Title and type of a folder that another one links to. Without a title the person may not read it.
public struct Reference: Decodable, Sendable, Hashable {
    public let title: String?
    public let typeId: String?

    enum CodingKeys: String, CodingKey { case title = "titel", typeId = "typId" }
}

public struct FolderPage: Decodable, Sendable {
    public struct Excerpt: Decodable, Sendable {
        public let document: String?
        public let text: String?
        enum CodingKeys: String, CodingKey { case document = "dokument", text }

        /// Ablago marks the found words with two control characters; in the list they only get in the way.
        public var plain: String {
            (text ?? "").replacingOccurrences(of: "\u{2}", with: "").replacingOccurrences(of: "\u{3}", with: "")
        }
    }

    public let total: Int
    public let folders: [Folder]
    public let excerpts: [String: Excerpt]?

    enum CodingKeys: String, CodingKey { case total = "gesamt", folders = "mappen", excerpts = "ausschnitte" }
}

public struct Document: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let mime: String
    public let size: Int
    public let pages: Int?
    /// Set when the document hangs on another one as an enclosure.
    public let enclosureOf: String?

    enum CodingKeys: String, CodingKey { case id, name, mime, size = "groesse", ocr, enclosureOf = "anlageZu" }
    private struct Recognition: Decodable { let seiten: Int? }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        name = try box.decode(String.self, forKey: .name)
        mime = try box.decodeIfPresent(String.self, forKey: .mime) ?? "application/octet-stream"
        size = try box.decodeIfPresent(Int.self, forKey: .size) ?? 0
        pages = (try? box.decodeIfPresent(Recognition.self, forKey: .ocr))?.seiten
        enclosureOf = try box.decodeIfPresent(String.self, forKey: .enclosureOf)
    }
}

public struct AblagoTask: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let folderId: String
    public let recipientId: String?
    public let kind: String
    public let text: String
    /// `2027-01-15`, for deadlines and reminders.
    public let date: String?
    public let done: String?
    public let folderTitle: String?

    enum CodingKeys: String, CodingKey {
        case id, text
        case folderId = "mappeId", recipientId = "empfaengerId", kind = "art", date = "datum", done = "erledigt"
        case folderTitle = "mappeTitel"
    }

    /// A task that a value "does not fit" goes away by itself once the value is right; Ablago refuses to complete it.
    public var canComplete: Bool { kind != "passung" && done == nil }
}

public struct FolderDetails: Decodable, Sendable {
    public let folder: Folder
    public var favourite: Bool
    public let documents: [Document]
    public var tasks: [AblagoTask]
    public let references: [String: Reference]

    enum CodingKeys: String, CodingKey {
        case folder = "mappe", favourite = "favorit", documents = "dokumente", tasks = "aufgaben", references = "bezuege"
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        folder = try box.decode(Folder.self, forKey: .folder)
        favourite = try box.decodeIfPresent(Bool.self, forKey: .favourite) ?? false
        documents = try box.decodeIfPresent([Document].self, forKey: .documents) ?? []
        tasks = try box.decodeIfPresent([AblagoTask].self, forKey: .tasks) ?? []
        references = try box.decodeIfPresent([String: Reference].self, forKey: .references) ?? [:]
    }
}

public struct Pairing: Decodable, Sendable {
    /// To show, e.g. `K7PX-3MNA`.
    public let code: String
    /// Secret, never shown: with it the app collects its key.
    public let secret: String
    public let interval: Int

    enum CodingKeys: String, CodingKey { case code, secret = "abholen", interval = "intervall" }
}

public enum PairingState: Equatable, Sendable {
    case waiting
    case declined
    case expired
    case allowed(key: String)
}

extension Optional where Wrapped == String {
    var nonEmpty: String? { self?.isEmpty == false ? self : nil }
}
