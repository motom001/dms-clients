import Foundation

/// The folder with letters that Ablago does not have yet: per letter the file and a note about how far it got. App and
/// share extension write into the same one. The file comes first, so a note never points to nothing.
public struct OutboxStore: Sendable {
    private let folder: URL

    /// `old`: where version 0.2 kept them. What still waits there moves over.
    public init(folder: URL, movingFrom old: URL? = nil) {
        self.folder = folder
        if let old { move(from: old) }
    }

    /// Oldest first.
    public func all() -> [Delivery] {
        files(in: folder).filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Delivery.self, from: Data(contentsOf: $0)) }
            .sorted { $0.created < $1.created }
    }

    public func delivery(_ id: UUID) -> Delivery? {
        try? JSONDecoder().decode(Delivery.self, from: Data(contentsOf: noteURL(id)))
    }

    public func keep(_ file: Data, _ delivery: Delivery) throws {
        try prepareFolder()
        try file.write(to: fileURL(delivery.id), options: Self.options)
        try note(delivery)
    }

    /// Only for letters that are still here: an answer that comes late must not bring back a deleted one.
    public func update(_ delivery: Delivery) throws {
        guard FileManager.default.fileExists(atPath: noteURL(delivery.id).path) else { return }
        try note(delivery)
    }

    public func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: noteURL(id))
        try? FileManager.default.removeItem(at: fileURL(id))
    }

    public func removeAll() { files(in: folder).forEach { try? FileManager.default.removeItem(at: $0) } }

    public func fileURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).data") }

    /// nil: the file is gone.
    public func size(_ id: UUID) -> Int? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL(id).path)
        return (attributes?[.size] as? NSNumber)?.intValue
    }

    // MARK: Plumbing

    // Encrypted by iOS until the iPhone was unlocked once after starting. Stricter would stop an upload as soon as the
    // iPhone locks.
    #if os(iOS)
    private static let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    #else
    private static let options: Data.WritingOptions = [.atomic]
    #endif

    private func noteURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    private func note(_ delivery: Delivery) throws {
        try JSONEncoder().encode(delivery).write(to: noteURL(delivery.id), options: Self.options)
    }

    private func files(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private func prepareFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        #endif
    }

    private func move(from old: URL) {
        // Files before their notes, like when keeping them.
        let waiting = files(in: old).sorted { $0.pathExtension < $1.pathExtension }
        guard !waiting.isEmpty, (try? prepareFolder()) != nil else { return }
        for file in waiting {
            let target = folder.appendingPathComponent(file.lastPathComponent)
            guard (try? FileManager.default.moveItem(at: file, to: target)) != nil else { continue }
            #if os(iOS)
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: target.path)
            #endif
        }
    }
}
