import Foundation

/// One letter or file on its way to "New post". Two steps with the post's id in between: if the line breaks after the
/// first one, the next try only sends the file and no second post appears.
public struct Delivery: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let mime: String
    public let subject: String?
    /// How it came in, one of Ablago's fixed values: `Scan` or `Hochgeladen`.
    public let channel: String
    public let created: Date
    public private(set) var postId: String?

    public init(id: UUID = UUID(), name: String, mime: String, subject: String?, channel: String, created: Date = .now) {
        self.id = id
        self.name = name
        self.mime = mime
        self.subject = subject
        self.channel = channel
        self.created = created
    }

    /// Sends what is missing. `progress` gets the delivery with the post's id, to be remembered before the file goes out.
    public mutating func send(
        _ file: Data, with client: AblagoClient, progress: @Sendable (Delivery) async throws -> Void = { _ in }
    ) async throws -> String {
        let post: String
        if let postId {
            post = postId
        } else {
            post = try await client.createPost(subject: subject, channel: channel).id
            postId = post
            try await progress(self)
        }
        do {
            try await client.upload(file, name: name, mime: mime, toPost: post)
        } catch AblagoError.notFound {
            // Someone deleted the waiting post in the meantime: start over on the next try.
            postId = nil
            try await progress(self)
            throw AblagoError.server(status: 503, message: nil)
        }
        return post
    }
}
