import Foundation

/// What Ablago read in a new letter, as a suggestion where it belongs (API v1: `GET /post/{id}/erkennung`, no AI).
public struct Recognition: Decodable, Sendable {
    public struct Sender: Decodable, Sendable, Hashable {
        public let folderId: String
        public let title: String
        /// Found by something unique, such as a customer number or an IBAN.
        public let isStrong: Bool
        public let reasons: [String]

        enum CodingKeys: String, CodingKey { case folderId = "mappeId", title = "titel", isStrong = "stark", reasons = "gruende" }

        public init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            folderId = try box.decode(String.self, forKey: .folderId)
            title = try box.decodeIfPresent(String.self, forKey: .title) ?? ""
            isStrong = try box.decodeIfPresent(Bool.self, forKey: .isStrong) ?? false
            reasons = try box.decodeIfPresent([String].self, forKey: .reasons) ?? []
        }
    }

    /// A folder the letter may belong to, with the reasons that speak for it.
    public struct Target: Decodable, Sendable, Hashable, Identifiable {
        public let folderId: String
        public let typeId: String?
        public let title: String
        public let reasons: [String]
        public var id: String { folderId }

        enum CodingKeys: String, CodingKey { case folderId = "mappeId", typeId = "typId", title = "titel", reasons = "gruende" }

        public init(folderId: String, typeId: String?, title: String, reasons: [String]) {
            self.folderId = folderId
            self.typeId = typeId
            self.title = title
            self.reasons = reasons
        }

        public init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            folderId = try box.decode(String.self, forKey: .folderId)
            typeId = try box.decodeIfPresent(String.self, forKey: .typeId)
            title = try box.decodeIfPresent(String.self, forKey: .title) ?? ""
            reasons = try box.decodeIfPresent([String].self, forKey: .reasons) ?? []
        }
    }

    public struct Number: Decodable, Sendable, Hashable {
        public let label: String
        public let value: String
        enum CodingKeys: String, CodingKey { case label, value = "wert" }
    }

    public let senders: [Sender]
    /// The sender Ablago is sure of.
    public let sure: String?
    public let date: String?
    public let amount: Double?
    public let currency: String?
    public let numbers: [Number]
    public let targets: [Target]
    /// Documents of the post whose text Ablago has read; 0 while it is still reading.
    public let documentsRead: Int?

    enum CodingKeys: String, CodingKey {
        case senders = "absender", sure = "eindeutig", details = "angaben", targets = "ziele", documentsRead = "dokumente"
    }

    private struct Details: Decodable {
        struct Day: Decodable { let wert: String? }
        struct Sum: Decodable {
            struct Value: Decodable { let betrag: Double?; let waehrung: String? }
            let wert: Value?
        }
        let datum: Day?
        let betrag: Sum?
        let nummern: [Number]?
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        senders = try box.decodeIfPresent([Sender].self, forKey: .senders) ?? []
        sure = try box.decodeIfPresent(String.self, forKey: .sure)
        let details = try box.decodeIfPresent(Details.self, forKey: .details)
        date = details?.datum?.wert
        amount = details?.betrag?.wert?.betrag
        currency = details?.betrag?.wert?.waehrung
        numbers = details?.nummern ?? []
        targets = try box.decodeIfPresent([Target].self, forKey: .targets) ?? []
        documentsRead = try box.decodeIfPresent(Int.self, forKey: .documentsRead)
    }

    /// The sender to name: the sure one, else one found by something unique.
    public var sender: Sender? {
        senders.first { $0.folderId == sure } ?? senders.first { $0.isStrong }
    }

    /// The folders to offer first: the suggestions, then the sender's own folder, each once, at most `limit`.
    public func choices(limit: Int = 3) -> [Target] {
        var seen = Set<String>()
        var list: [Target] = []
        for target in targets where seen.insert(target.folderId).inserted { list.append(target) }
        if let sender, seen.insert(sender.folderId).inserted {
            list.append(Target(folderId: sender.folderId, typeId: nil, title: sender.title, reasons: sender.reasons))
        }
        return Array(list.prefix(limit))
    }
}
