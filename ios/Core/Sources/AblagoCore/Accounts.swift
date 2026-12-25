import Foundation

/// Address and key of one library, together with what the app needs to name it while Ablago cannot be asked.
public struct Account: Codable, Equatable, Identifiable, Sendable {
    /// Also names the folders and settings of this library on the iPhone. Empty for the one connected before the app
    /// could hold several, so that everything of it stays where it was.
    public let id: String
    public let address: ServerAddress
    public fileprivate(set) var key: String
    /// Who is signed in there; nil until Ablago has answered once.
    public fileprivate(set) var user: String?
    /// What the library is called.
    public fileprivate(set) var name: String?

    private enum CodingKeys: String, CodingKey { case id, address, key, user, name }

    fileprivate init(id: String, address: ServerAddress, key: String, user: String?) {
        self.id = id
        self.address = address
        self.key = key
        self.user = user
    }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decodeIfPresent(String.self, forKey: .id) ?? ""
        address = try box.decode(ServerAddress.self, forKey: .address)
        key = try box.decode(String.self, forKey: .key)
        user = try box.decodeIfPresent(String.self, forKey: .user)
        name = try box.decodeIfPresent(String.self, forKey: .name)
    }
}

/// All libraries this iPhone is connected to. Exactly one of them is active: there is no "everything together".
public struct Accounts: Codable, Equatable, Sendable {
    public private(set) var all: [Account] = []
    private var activeId = ""

    private enum CodingKeys: String, CodingKey { case all, activeId }

    public init() {}

    /// Also reads the single account that older versions have kept.
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        if box.contains(.all) {
            all = try box.decode([Account].self, forKey: .all)
            activeId = try box.decode(String.self, forKey: .activeId)
        } else {
            all = [try Account(from: decoder)]
        }
    }

    public var active: Account? { all.first { $0.id == activeId } ?? all.first }

    /// Adds a library and makes it the active one. The same person in the same Ablago is no second library: it only gets
    /// the new key, and letters that still wait there go on with it. `user`: nil when Ablago did not say who it is.
    @discardableResult public mutating func connect(_ address: ServerAddress, key: String, user: String?) -> Account {
        let known = all.firstIndex { $0.address == address && ($0.user == nil || user == nil || $0.user == user) }
        if let known {
            all[known].key = key
            all[known].user = user ?? all[known].user
            activeId = all[known].id
            return all[known]
        }
        let account = Account(id: UUID().uuidString, address: address, key: key, user: user)
        all.append(account)
        activeId = account.id
        return account
    }

    public mutating func activate(_ id: String) { if all.contains(where: { $0.id == id }) { activeId = id } }

    public mutating func remove(_ id: String) { all.removeAll { $0.id == id } }

    /// What Ablago says about itself.
    public mutating func note(user: String, name: String?, of id: String) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].user = user
        if let name, !name.isEmpty { all[index].name = name }
    }
}

/// What has come in a library since the person was there last. Only ids are kept, never a title.
public struct News: Equatable, Sendable {
    /// nil: never looked at, so nothing counts as new.
    public private(set) var seen: Set<String>?
    /// Came while another library was open.
    public private(set) var new: Set<String> = []

    public init(seen: Set<String>?) { self.seen = seen }

    /// `isOpen`: the person is in this library and sees it.
    public mutating func update(_ present: Set<String>, isOpen: Bool) {
        guard !isOpen, let seen else {
            self.seen = present
            new = []
            return
        }
        new = present.subtracting(seen)
        // What is gone may come back later and is new again then.
        self.seen = seen.intersection(present)
    }

    /// The person opens this library; gives back what stood behind the number.
    public mutating func open() -> Set<String> {
        defer {
            seen = seen?.union(new)
            new = []
        }
        return new
    }
}
