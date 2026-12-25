import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The favourites on this iPhone, for the time without a connection. It keeps the answers of Ablago as they came and gives
/// them back to the same questions, so an `AblagoClient` on top of it works like the real one, only that nothing can change.
public actor OfflineStore: Transport {
    public struct Item: Codable, Sendable, Identifiable, Equatable {
        public let id: String
        public let title: String
        public let bytes: Int
    }

    private struct Entry: Codable {
        let file: String
        let bytes: Int
        /// Of a document: the check sum Ablago gave for it. The same one means nothing to load again.
        var stamp: String?
    }

    private struct Index: Codable {
        var entries: [String: Entry] = [:]
        var items: [Item] = []
        var updated: Date?
    }

    private let folder: URL
    private var index: Index

    public init(folder: URL) {
        self.folder = folder
        let data = try? Data(contentsOf: folder.appendingPathComponent(Self.indexName))
        index = data.flatMap { try? JSONDecoder().decode(Index.self, from: $0) } ?? Index()
    }

    public var items: [Item] { index.items }
    /// nil: nothing here yet.
    public var updated: Date? { index.updated }

    /// Whoever asks without a connection gets what was kept, or hears that there is no connection.
    public func send(_ request: URLRequest) async throws -> (Data, Int) {
        guard request.httpMethod ?? "GET" == "GET", let entry = index.entries[Self.key(request)],
              let data = try? Data(contentsOf: folder.appendingPathComponent(entry.file)) else { throw AblagoError.offline }
        return (data, 200)
    }

    /// Fetches the favourites with everything in them. What is no favourite any more goes away, but only when the whole
    /// round worked: a line that breaks in the middle never costs what was there.
    public func update(address: ServerAddress, key: String?, transport: any Transport = HTTPTransport.shared) async throws {
        // Whatever happens, no file stays behind that nobody knows of.
        defer { tidyUp() }
        let recorder = Recorder(transport: transport)
        let client = AblagoClient(address: address, key: key, transport: recorder)
        var kept: [String: Entry] = [:]
        var items: [Item] = []

        _ = try await client.me()
        _ = try await client.types()
        _ = try await client.tasks()
        let favourites = try await client.favourites().folders
        kept.merge(try keep(await recorder.take())) { $1 }
        for favourite in favourites {
            try Task.checkCancellation()
            let details = try await client.folder(favourite.id)
            _ = try await client.notes(ofFolder: favourite.id)
            let answers = try keep(await recorder.take())
            kept.merge(answers) { $1 }
            var bytes = answers.values.reduce(0) { $0 + $1.bytes }
            for document in details.documents {
                let name = Self.key(try client.contentRequest(of: document.id, opened: document.hasOpenVersion))
                if let stamp = document.checksum, let old = index.entries[name], old.stamp == stamp, exists(old) {
                    kept[name] = old
                    bytes += old.bytes
                } else {
                    let data = try await client.content(of: document.id, opened: document.hasOpenVersion)
                    _ = await recorder.take()
                    kept[name] = try write(data, stamp: document.checksum)
                    bytes += data.count
                }
            }
            items.append(Item(id: favourite.id, title: details.folder.title, bytes: bytes))
        }

        try Task.checkCancellation()
        index = Index(entries: kept, items: items, updated: .now)
        try save()
    }

    private func tidyUp() {
        let files = Set(index.entries.values.map(\.file) + [Self.indexName])
        for file in contents where !files.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }

    public func removeAll() {
        index = Index()
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Plumbing

    private static let indexName = "index.json"

    // Readable only while the iPhone is unlocked.
    #if os(iOS)
    private static let options: Data.WritingOptions = [.atomic, .completeFileProtection]
    #else
    private static let options: Data.WritingOptions = [.atomic]
    #endif

    /// The question without the address of the server: path and query.
    private static func key(_ request: URLRequest) -> String {
        guard let url = request.url else { return "" }
        let path = url.path.components(separatedBy: "/api/v1/").last ?? ""
        return url.query.map { "\(path)?\($0)" } ?? path
    }

    private var contents: [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }
    private func exists(_ entry: Entry) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(entry.file).path) }

    private func keep(_ answers: [(URLRequest, Data)]) throws -> [String: Entry] {
        try Dictionary(answers.map { (Self.key($0.0), try write($0.1, stamp: nil)) }) { $1 }
    }

    /// Always a new file: until the round is complete, the old index points to the old ones.
    private func write(_ data: Data, stamp: String?) throws -> Entry {
        try prepareFolder()
        let file = UUID().uuidString
        try data.write(to: folder.appendingPathComponent(file), options: Self.options)
        return Entry(file: file, bytes: data.count, stamp: stamp)
    }

    private func save() throws {
        try prepareFolder()
        try JSONEncoder().encode(index).write(to: folder.appendingPathComponent(Self.indexName), options: Self.options)
    }

    private func prepareFolder() throws {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        #endif
    }
}

/// Passes everything on and remembers the answers for a moment.
private actor Recorder: Transport {
    private let transport: any Transport
    private var answers: [(URLRequest, Data)] = []

    init(transport: any Transport) { self.transport = transport }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, status) = try await transport.send(request)
        if status == 200 { answers.append((request, data)) }
        return (data, status)
    }

    func take() -> [(URLRequest, Data)] {
        defer { answers = [] }
        return answers
    }
}
