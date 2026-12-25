import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What can go wrong, by what the person can do about it. `message` is Ablago's own sentence, never the key.
public enum AblagoError: Error, Equatable, Sendable {
    case offline
    case unreachable
    case untrustedCertificate
    case redirected
    case notAblago
    case disconnected
    case forbidden(message: String?)
    case notFound
    case tooLarge
    case tooMany
    case pairingUnknown
    /// Another device was faster with this QR code.
    case invitationUsed
    case invitationExpired
    /// This Ablago does not know what the app asks for yet.
    case tooOld
    case server(status: Int, message: String?)

    /// Nothing is wrong with the request itself: trying again later may work.
    public var isTemporary: Bool {
        switch self {
        case .offline, .unreachable, .tooMany: true
        case .server(let status, _): status >= 500
        default: false
        }
    }
}

/// One exchange with the server. The app uses `HTTPTransport`, the demo and the tests bring their own.
public protocol Transport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

/// Ablago's public API v1, only what the app needs.
public struct AblagoClient: Sendable {
    public let address: ServerAddress
    private let key: String?
    public let transport: any Transport

    public init(address: ServerAddress, key: String?, transport: any Transport = HTTPTransport.shared) {
        self.address = address
        self.key = key
        self.transport = transport
    }

    // MARK: Connecting

    /// Asks for a code to show, or accepts the invitation of a QR code. Works without a key.
    public func requestPairing(invitation: String? = nil, device: String? = nil) async throws -> Pairing {
        var question = ["art": "iphone"]
        if let invitation {
            question["einladung"] = invitation
            question["name"] = device
        }
        let (data, status) = try await exchange("POST", "geraete/koppeln", json: question)
        switch status {
        case 201: return try decode(data)
        // This Ablago is older than the app and does not know iPhones yet.
        case 422: throw AblagoError.pairingUnknown
        case 404, 405: throw AblagoError.notAblago
        case 409 where invitation != nil: throw AblagoError.invitationUsed
        case 410 where invitation != nil: throw AblagoError.invitationExpired
        default: throw Self.failure(status, data)
        }
    }

    /// Has the person decided? The key comes exactly once.
    public func collectKey(_ pairing: Pairing) async throws -> PairingState {
        struct Answer: Decodable { let stand: String?; let schluessel: String? }
        let (data, status) = try await exchange("POST", "geraete/koppeln/abholen", json: ["abholen": pairing.secret])
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        switch status {
        case 202: return .waiting
        case 410: return .expired
        case 403 where answer?.stand == "abgelehnt": return .declined
        case 200:
            guard let key = answer?.schluessel else { throw AblagoError.notAblago }
            return .allowed(key: key)
        default: throw Self.failure(status, data)
        }
    }

    // MARK: Reading

    public func me() async throws -> Me { try await get("ich") }
    /// nil: this Ablago is older than the question.
    public func profile() async throws -> Profile? {
        do { return try await get("konto/profil") } catch AblagoError.notFound { return nil }
    }

    /// The picture of a person; the stamp comes from the profile.
    public func picture(of person: String, stamp: String) async throws -> Data {
        let (data, status) = try await exchange("GET", "profilbild/\(try Self.segment(person))", ["v": stamp])
        guard status == 200 else { throw Self.failure(status, data) }
        return data
    }

    public func counters() async throws -> Counters { try await get("ich/zaehler") }
    public func types() async throws -> [FolderType] { try await get("typen") }
    public func tasks() async throws -> [AblagoTask] { try await get("aufgaben") }
    public func folder(_ id: String) async throws -> FolderDetails { try await get("mappen/\(try Self.segment(id))") }

    public func favourites() async throws -> FolderPage {
        try await get("mappen", ["sicht": "favoriten", "anzahl": "200"])
    }

    /// Post that nobody has dealt with yet, newest first.
    public func newPost(type: FolderType) async throws -> FolderPage {
        try await get("mappen", [
            "sicht": "link", "link": "typ=\(type.key ?? "post")&stand=Neu",
            "sortierung": "_erstellt", "absteigend": "true", "anzahl": "100",
        ])
    }

    /// Titles, values and the text of the documents, like the search field in the browser.
    public func search(_ text: String) async throws -> FolderPage {
        try await get("mappen", ["sicht": "suche", "link": "", "suche": text, "volltext": "true", "anzahl": "50"])
    }

    /// `opened`: the version without a password that Ablago made of a protected PDF.
    public func content(of document: String, opened: Bool = false) async throws -> Data {
        let (data, status) = try await transport.send(try contentRequest(of: document, opened: opened))
        guard status == 200 else { throw Self.failure(status, data) }
        return data
    }

    /// Tasks this person assigned or handed over that now lie with someone else, also those done in the last days.
    /// An older Ablago does not know the question: nothing to show then.
    public func tasksWithOthers() async throws -> [AblagoTask] {
        do { return try await get("aufgaben/bei-anderen") } catch AblagoError.notFound { return [] }
    }

    public func recipients(ofTask id: String) async throws -> [Recipient] {
        let (data, status) = try await exchange("GET", "aufgaben/\(try Self.segment(id))/empfaenger")
        if status == 404 { throw AblagoError.tooOld }
        guard status == 200 else { throw Self.failure(status, data) }
        let answer: Recipients = try decode(data)
        return answer.all
    }

    /// What Ablago read in a new letter, and where it may belong.
    public func recognition(ofPost id: String) async throws -> Recognition { try await get("post/\(try Self.segment(id))/erkennung") }

    public func notes(ofFolder id: String) async throws -> [Note] { try await get("mappen/\(try Self.segment(id))/notizen") }

    func contentRequest(of document: String, opened: Bool) throws -> URLRequest {
        try request("GET", "dokumente/\(try Self.segment(document))/\(opened ? "fassung" : "inhalt")", [:], timeout: 300)
    }

    // MARK: Changing

    public func rename(_ name: String) async throws { try await change("PUT", "konto/profil", json: ["name": name]) }

    /// nil takes the picture away.
    public func setPicture(_ picture: Data?) async throws {
        guard let picture else { return try await change("DELETE", "konto/profilbild") }
        var request = try request("PUT", "konto/profilbild", [:], timeout: 60)
        request.httpBody = picture
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (data, status) = try await transport.send(request)
        guard status == 200 else { throw Self.failure(status, data) }
    }

    public func handOver(task id: String, to recipient: Recipient) async throws {
        try await change("POST", "aufgaben/\(try Self.segment(id))/delegieren", json: [recipient.isRole ? "rolle" : "empfaengerId": recipient.id])
    }

    /// The documents of the post move to the folder; the post stays, marked "Assigned", as in the browser.
    public func assign(post id: String, to folder: String) async throws {
        try await change("POST", "post/\(try Self.segment(id))/zuordnen", json: ["ziel": folder])
    }

    /// "Just done, no folder": nothing more to do with this letter. It stays findable in the search.
    public func finish(post id: String) async throws {
        struct Change: Encodable { let werte: [String: String] }
        var request = try request("PUT", "mappen/\(try Self.segment(id))", [:], timeout: 20)
        request.httpBody = try JSONEncoder().encode(Change(werte: ["stand": "Erledigt"]))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, status) = try await transport.send(request)
        guard (200..<300).contains(status) else { throw Self.failure(status, data) }
    }

    public func addNote(_ text: String, toFolder id: String) async throws {
        try await change("POST", "mappen/\(try Self.segment(id))/notizen", json: ["text": text])
    }

    /// On that day the reminder stands in "To do", here and in the browser.
    public func remind(ofFolder id: String, on day: String, text: String) async throws {
        try await change("POST", "mappen/\(try Self.segment(id))/erinnerungen", json: ["datum": day, "text": text])
    }

    /// Opens a protected PDF for good, so that Ablago can read it. The original stays as it is.
    public func open(document id: String, with password: DocumentPassword) async throws -> OpenedDocument {
        struct Question: Encodable { var passwort: String?; var merken: Bool?; var name: String?; var gemerkte: Bool? }
        struct Answer: Decodable { let pdfSchutz: Document.Protection?; let hinweis: String? }
        let question = switch password {
        case .remembered: Question(gemerkte: true)
        case .typed(let text, let name): Question(passwort: text, merken: name == nil ? nil : true, name: name)
        }
        var request = try request("POST", "dokumente/\(try Self.segment(id))/entsperren", [:], timeout: 60)
        request.httpBody = try JSONEncoder().encode(question)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, status) = try await transport.send(request)
        if status == 404 { throw AblagoError.tooOld }
        guard status == 200 else { throw Self.failure(status, data) }
        let answer: Answer = try decode(data)
        return OpenedDocument(isOpen: answer.pdfSchutz?.entsperrt != nil, hint: answer.hinweis)
    }

    /// The same for a file that has just arrived. nil: it stays protected for now; opening it asks again.
    public func open(_ delivery: Delivery, with password: DocumentPassword) async -> OpenedDocument? {
        guard let post = delivery.postId, let documents = try? await folder(post).documents,
              let document = documents.first(where: { $0.name == delivery.name }) ?? documents.first else { return nil }
        return try? await open(document: document.id, with: password)
    }

    public func complete(task id: String) async throws {
        try await change("POST", "aufgaben/\(try Self.segment(id))/erledigt")
    }

    public func setFavourite(_ on: Bool, folder id: String) async throws {
        try await change(on ? "PUT" : "DELETE", "mappen/\(try Self.segment(id))/favorit")
    }

    /// First half of delivering a letter: the post itself. Its id is kept, so a second try does not create a second post.
    public func createPost(subject: String?, channel: String) async throws -> Folder {
        var values = ["kanal": channel]
        if let subject, !subject.isEmpty { values["betreff"] = String(subject.prefix(250)) }
        let (data, status) = try await exchange("POST", "post", json: values)
        guard status == 201 else { throw Self.failure(status, data) }
        return try decode(data)
    }

    /// Second half: the file.
    public func upload(_ file: Data, name: String, mime: String, toPost id: String) async throws {
        var request = try uploadRequest(name: name, mime: mime, toPost: id)
        request.httpBody = file
        let (data, status) = try await transport.send(request)
        if let problem = Self.uploadProblem(status, data) { throw problem }
    }

    /// The same without the file, for an upload that iOS carries on when the app is left.
    public func uploadRequest(name: String, mime: String, toPost id: String) throws -> URLRequest {
        let query = ["register": "dokumente", "name": name, "typ": mime]
        var request = try request("POST", "mappen/\(try Self.segment(id))/dokumente", query, timeout: 600)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        return request
    }

    /// nil: the file has arrived.
    public static func uploadProblem(_ status: Int, _ data: Data) -> AblagoError? {
        status == 201 ? nil : failure(status, data)
    }

    /// A post with this subject that has no file yet: left over when the answer to `createPost` was lost.
    func emptyPost(subject: String, others: Set<String>) async throws -> String? {
        guard let type = try await types().first(where: { $0.system == "post" }) else { return nil }
        let title = String(subject.prefix(250))
        for post in try await newPost(type: type).folders where post.title == title && !others.contains(post.id) {
            if try await folder(post.id).documents.isEmpty { return post.id }
        }
        return nil
    }

    /// Takes back a post that stayed empty because the person gave up. It goes to the bin, not away for good.
    public func discardPost(_ id: String) async throws {
        try await change("DELETE", "mappen/\(try Self.segment(id))")
    }

    // MARK: Plumbing

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        let (data, status) = try await exchange("GET", path, query)
        guard status == 200 else { throw Self.failure(status, data) }
        return try decode(data)
    }

    private func change(_ method: String, _ path: String, json: [String: String]? = nil) async throws {
        let (data, status) = try await exchange(method, path, json: json)
        guard (200..<300).contains(status) else { throw Self.failure(status, data) }
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw AblagoError.notAblago }
    }

    private func exchange(
        _ method: String, _ path: String, _ query: [String: String] = [:],
        json: [String: String]? = nil, timeout: TimeInterval = 20
    ) async throws -> (Data, Int) {
        var request = try request(method, path, query, timeout: timeout)
        if let json {
            request.httpBody = try JSONEncoder().encode(json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await transport.send(request)
    }

    private func request(
        _ method: String, _ path: String, _ query: [String: String], timeout: TimeInterval
    ) throws -> URLRequest {
        guard var parts = URLComponents(url: address.url, resolvingAgainstBaseURL: false) else { throw AblagoError.notFound }
        parts.path += "/api/v1/" + path
        if !query.isEmpty {
            // URLComponents leaves "+" as it is, the server reads it as a space.
            parts.percentEncodedQuery = query.sorted { $0.key < $1.key }
                .map { "\(Self.escaped($0.key))=\(Self.escaped($0.value))" }
                .joined(separator: "&")
        }
        guard let url = parts.url else { throw AblagoError.notFound }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return request
    }

    private static func failure(_ status: Int, _ data: Data) -> AblagoError {
        struct Message: Decodable { let fehler: String }
        let message = (try? JSONDecoder().decode(Message.self, from: data))?.fehler
        switch status {
        case 300..<400: return .redirected
        case 401: return .disconnected
        case 403: return .forbidden(message: message)
        case 404: return .notFound
        case 413: return .tooLarge
        case 429: return .tooMany
        default: return .server(status: status, message: message)
        }
    }

    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    private static func escaped(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "" }

    /// Ids come from the server, but one with a slash must never lead to another call.
    private static func segment(_ id: String) throws -> String {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { throw AblagoError.notFound }
        return id
    }
}
