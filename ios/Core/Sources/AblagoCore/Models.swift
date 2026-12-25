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

/// The person in all of Ablago, and the name of the library.
public struct Profile: Decodable, Equatable, Sendable {
    public struct Picture: Decodable, Equatable, Sendable {
        /// Off: Ablago shows initials everywhere.
        public let isOn: Bool
        /// The person may change it. Otherwise it comes from the administration or from where the business signs in.
        public let isOwn: Bool
        /// Changes with every new picture; nil: there is none.
        public let stamp: String?

        enum CodingKeys: String, CodingKey { case isOn = "an", isOwn = "selbst", stamp = "bild" }
    }

    public let id: String
    public let name: String
    public let email: String?
    public let library: String
    public let picture: Picture

    enum CodingKeys: String, CodingKey { case id, name, email, library = "ablage", picture = "profilbild" }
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

    func holds(_ words: String) -> Bool {
        let own = ([title] + values.values.map(\.words)).joined(separator: " ")
        return words.split(whereSeparator: \.isWhitespace).allSatisfy { own.localizedStandardContains($0) }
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
        public var plain: String { parts.map(\.text).joined() }

        /// The text in pieces, the found words marked.
        public var parts: [(text: String, isHit: Bool)] {
            var parts: [(text: String, isHit: Bool)] = []
            var piece = "", isHit = false
            for character in text ?? "" {
                if character == "\u{2}" || character == "\u{3}" {
                    if !piece.isEmpty { parts.append((piece, isHit)) }
                    piece = ""
                    isHit = character == "\u{2}"
                } else {
                    piece.append(character)
                }
            }
            if !piece.isEmpty { parts.append((piece, isHit)) }
            return parts
        }
    }

    public let total: Int
    public let folders: [Folder]
    public let excerpts: [String: Excerpt]?

    /// Search without a connection: only in these folders, their titles and values.
    public static func search(_ words: String, in folders: [Folder]) -> FolderPage {
        let found = folders.filter { $0.holds(words) }
        return FolderPage(total: found.count, folders: found, excerpts: nil)
    }

    /// Folders that hold the words themselves, in the title or a value. The others were found only through a document.
    public func hits(_ words: String) -> [Folder] {
        folders.filter { excerpts?[$0.id]?.document.nonEmpty == nil || $0.holds(words) }
    }

    /// Folders with a document (or a note) that holds the words.
    public var documentHits: [(folder: Folder, excerpt: Excerpt)] {
        folders.compactMap { folder in
            guard let excerpt = excerpts?[folder.id], excerpt.document.nonEmpty != nil else { return nil }
            return (folder, excerpt)
        }
    }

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
    /// Changes with the content.
    let checksum: String?
    /// Opens only with its password, for Ablago too.
    public let isLocked: Bool
    /// Protected, but Ablago has a version that opens without the password.
    public let hasOpenVersion: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, mime, size = "groesse", ocr, checksum = "sha256", enclosureOf = "anlageZu", protection = "pdfSchutz"
    }
    struct Protection: Decodable {
        struct Opened: Decodable {}
        let art: String?
        let entsperrt: Opened?
    }
    private struct Recognition: Decodable { let seiten: Int? }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        name = try box.decode(String.self, forKey: .name)
        mime = try box.decodeIfPresent(String.self, forKey: .mime) ?? "application/octet-stream"
        size = try box.decodeIfPresent(Int.self, forKey: .size) ?? 0
        pages = (try? box.decodeIfPresent(Recognition.self, forKey: .ocr))?.seiten
        enclosureOf = try box.decodeIfPresent(String.self, forKey: .enclosureOf)
        checksum = try box.decodeIfPresent(String.self, forKey: .checksum)
        let protection = try? box.decodeIfPresent(Protection.self, forKey: .protection)
        hasOpenVersion = protection?.entsperrt != nil
        isLocked = protection?.art == "passwort" && !hasOpenVersion
    }
}

/// How a protected PDF opens.
public enum DocumentPassword: Equatable, Sendable {
    /// `rememberedAs`: Ablago keeps it in the person's account under this name.
    case typed(String, rememberedAs: String?)
    /// Ablago tries the passwords the person has remembered.
    case remembered
}

public struct OpenedDocument: Equatable, Sendable {
    public let isOpen: Bool
    /// Ablago's own sentence, for example why it could not remember the password.
    public let hint: String?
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
    /// Only for tasks that lie with someone else.
    public var recipientName: String? = nil
    public var roleName: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, text
        case folderId = "mappeId", recipientId = "empfaengerId", kind = "art", date = "datum", done = "erledigt"
        case folderTitle = "mappeTitel", recipientName = "empfaengerName", roleName = "rolleName"
    }

    /// The person or role it lies with.
    public var holder: String? { recipientName ?? roleName }

    /// A task that a value "does not fit" goes away by itself once the value is right; Ablago refuses to complete it.
    public var canComplete: Bool { kind != "passung" && done == nil }
}

/// A folder that links to the one on the screen, e.g. an invoice to the car.
public struct Backlink: Decodable, Sendable {
    public let id: String
    public let typeId: String
    public let title: String?
    /// The person may not read it.
    public let hidden: Bool?

    enum CodingKeys: String, CodingKey { case id = "quelleId", typeId = "quelleTypId", title = "titel", hidden = "verborgen" }
}

/// The linked folders of one type.
public struct LinkedFolders: Sendable, Identifiable {
    public struct Item: Sendable, Hashable, Identifiable {
        public let id: String
        public let title: String
    }

    /// The type.
    public let id: String
    public let name: String
    public let folders: [Item]
}

public struct FolderDetails: Decodable, Sendable {
    public let folder: Folder
    public var favourite: Bool
    public let documents: [Document]
    public var tasks: [AblagoTask]
    public let references: [String: Reference]
    let backlinks: [Backlink]

    enum CodingKeys: String, CodingKey {
        case folder = "mappe", favourite = "favorit", documents = "dokumente", tasks = "aufgaben", references = "bezuege"
        case backlinks = "rueckverweise"
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        folder = try box.decode(Folder.self, forKey: .folder)
        favourite = try box.decodeIfPresent(Bool.self, forKey: .favourite) ?? false
        documents = try box.decodeIfPresent([Document].self, forKey: .documents) ?? []
        tasks = try box.decodeIfPresent([AblagoTask].self, forKey: .tasks) ?? []
        references = try box.decodeIfPresent([String: Reference].self, forKey: .references) ?? [:]
        backlinks = try box.decodeIfPresent([Backlink].self, forKey: .backlinks) ?? []
    }

    /// What links to this folder, by type. A folder that does so through several fields counts once.
    public func linked(_ types: [String: FolderType], language: String) -> [LinkedFolders] {
        var seen: Set<String> = [folder.id]
        let readable = backlinks.filter { $0.hidden != true && types[$0.typeId] != nil && seen.insert($0.id).inserted }
        return Dictionary(grouping: readable, by: \.typeId).map { typeId, links in
            let name = types[typeId]?.name(in: language) ?? ""
            let items = links.map { LinkedFolders.Item(id: $0.id, title: $0.title.nonEmpty ?? name) }
            return LinkedFolders(id: typeId, name: name, folders: items.sorted { Self.sorts($0.title, $1.title) })
        }
        .sorted { Self.sorts($0.name, $1.name) }
    }

    private static func sorts(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
}

public struct Pairing: Decodable, Sendable {
    /// To show, e.g. `K7PX-3MNA`.
    public let code: String
    /// Secret, never shown: with it the app collects its key.
    public let secret: String
    public let interval: Int
    /// After an invitation: the number that also stands in the browser. Nobody types anything.
    public let comparison: String?

    enum CodingKeys: String, CodingKey { case code, secret = "abholen", interval = "intervall", comparison = "vergleich" }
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
