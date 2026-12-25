import Foundation

/// One letter or file on its way to "New post". Two steps with the post's id in between: if the line breaks after the
/// first one, the next try only sends the file and no second post appears.
public struct Delivery: Codable, Sendable, Identifiable, Equatable {
    public enum Step: Equatable, Sendable {
        /// An earlier try did get through, only its answer was lost.
        case arrived
        /// The post is there and waits for the file.
        case upload(post: String)
    }

    public let id: UUID
    public let name: String
    public let mime: String
    public let subject: String?
    /// How it came in, one of Ablago's fixed values: `Scan` or `Hochgeladen`.
    public let channel: String
    public let created: Date
    /// Which library it goes to (`Account.id`); nil in notes from before there could be several.
    public var library: String?
    public private(set) var postId: String?
    /// Something was sent and no answer has come yet. The next try looks first what has arrived.
    private var unanswered: Bool?

    public init(id: UUID = UUID(), name: String, mime: String, subject: String?, channel: String, created: Date = .now) {
        self.id = id
        self.name = name
        self.mime = mime
        self.subject = subject
        self.channel = channel
        self.created = created
    }

    /// Everything before the file: finds or creates the post. `others` are posts that belong to other waiting letters.
    /// `progress` gets the delivery to be remembered, each time before something goes out.
    public mutating func prepare(
        size: Int, with client: AblagoClient, others: Set<String> = [],
        progress: @Sendable (Delivery) async throws -> Void = { _ in }
    ) async throws -> Step {
        if unanswered == true {
            if let postId {
                do {
                    let documents = try await client.folder(postId).documents
                    if documents.contains(where: { $0.name == name && $0.size == size }) { return .arrived }
                } catch AblagoError.notFound {
                    self.postId = nil
                }
            } else if let subject {
                postId = try await client.emptyPost(subject: subject, others: others)
            }
            unanswered = nil
        }
        if postId == nil {
            unanswered = true
            try await progress(self)
            do {
                postId = try await client.createPost(subject: subject, channel: channel).id
            } catch {
                failed(with: error)
                throw error
            }
        }
        unanswered = true
        try await progress(self)
        return .upload(post: postId ?? "")
    }

    /// What a failed try means for the next one.
    public mutating func failed(with error: any Error) {
        switch error as? AblagoError {
        case .notFound?:
            // Someone deleted the waiting post in the meantime: start over on the next try.
            postId = nil
            unanswered = nil
        case .disconnected?, .forbidden?, .tooLarge?, .tooMany?, .redirected?: unanswered = nil
        default: break
        }
    }

    /// Both steps at once, for as long as the app or the share sheet is open.
    public mutating func send(
        _ file: Data, with client: AblagoClient, progress: @Sendable (Delivery) async throws -> Void = { _ in }
    ) async throws {
        guard case .upload(let post) = try await prepare(size: file.count, with: client, progress: progress) else { return }
        do {
            try await client.upload(file, name: name, mime: mime, toPost: post)
        } catch {
            failed(with: error)
            try await progress(self)
            if error as? AblagoError == .notFound { throw AblagoError.server(status: 503, message: nil) }
            throw error
        }
    }
}

/// How long to wait before the next try: soon at first, then less and less often.
public struct RetryPlan: Sendable {
    private var tries = 0
    public init() {}

    public mutating func next() -> Duration {
        defer { tries += 1 }
        return .seconds(min(5 << min(tries, 6), 300))
    }

    public mutating func reset() { tries = 0 }
}
