import AblagoCore
import Network
import SwiftUI

/// Letters on their way to Ablago. Each one lies encrypted by iOS in the app's folder until Ablago has it, so a dead zone
/// or a crash loses nothing.
@Observable
final class Outbox {
    struct Item: Identifiable {
        var delivery: Delivery
        var problem: (any Error)?
        var id: UUID { delivery.id }
    }

    private(set) var waiting: [Item] = []
    private let client: AblagoClient
    private let keepsFiles: Bool
    private var files: [UUID: Data] = [:]
    private var isSending = false
    private let monitor = NWPathMonitor()

    init(client: AblagoClient, keepsFiles: Bool) {
        self.client = client
        self.keepsFiles = keepsFiles
        if keepsFiles { restore() }
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in await self?.sendAll() }
        }
        monitor.start(queue: .main)
    }

    isolated deinit { monitor.cancel() }

    /// Keeps the file first, then tries to send. Returns the id of the post, or nil when it has to wait.
    /// `kept` is called as soon as the file is safe here.
    func deliver(_ file: Data, _ delivery: Delivery, kept: () -> Void = {}) async throws -> String? {
        // The same letter again, because the app stopped right after keeping it? Then it already lies here.
        if !waiting.contains(where: { $0.id == delivery.id }) {
            try store(file, delivery)
            waiting.append(Item(delivery: delivery))
        }
        kept()
        do {
            return try await send(delivery.id)
        } catch let error as AblagoError where error.isTemporary {
            return nil
        }
    }

    func sendAll() async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        for item in waiting { _ = try? await send(item.id) }
    }

    func remove(_ id: UUID) async {
        guard let item = waiting.first(where: { $0.id == id }) else { return }
        forget(id)
        if let post = item.delivery.postId { try? await client.discardPost(post) }
    }

    func removeAll() {
        waiting.map(\.id).forEach(forget)
    }

    private var sending: Set<UUID> = []

    private func send(_ id: UUID) async throws -> String? {
        guard let item = waiting.first(where: { $0.id == id }), sending.insert(id).inserted else { return nil }
        defer { sending.remove(id) }
        var delivery = item.delivery
        do {
            guard let file = files[id] ?? (try? Data(contentsOf: fileURL(id))) else {
                forget(id)
                return nil
            }
            let post = try await delivery.send(file, with: client) { @MainActor sent in try self.remember(sent) }
            forget(id)
            return post
        } catch {
            if let index = waiting.firstIndex(where: { $0.id == id }) { waiting[index].problem = error }
            throw error
        }
    }

    // MARK: On disk

    private var folder: URL { URL.applicationSupportDirectory.appending(path: "Outbox", directoryHint: .isDirectory) }
    private func fileURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).data") }
    private func noteURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

    private func store(_ file: Data, _ delivery: Delivery) throws {
        guard keepsFiles else {
            files[delivery.id] = file
            return
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try file.write(to: fileURL(delivery.id), options: [.atomic, .completeFileProtection])
        try writeNote(delivery)
    }

    private func remember(_ delivery: Delivery) throws {
        if let index = waiting.firstIndex(where: { $0.id == delivery.id }) { waiting[index].delivery = delivery }
        if keepsFiles { try writeNote(delivery) }
    }

    private func writeNote(_ delivery: Delivery) throws {
        try JSONEncoder().encode(delivery).write(to: noteURL(delivery.id), options: [.atomic, .completeFileProtection])
    }

    private func forget(_ id: UUID) {
        waiting.removeAll { $0.id == id }
        files[id] = nil
        try? FileManager.default.removeItem(at: fileURL(id))
        try? FileManager.default.removeItem(at: noteURL(id))
    }

    private func restore() {
        let notes = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        waiting = notes.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Delivery.self, from: Data(contentsOf: $0)) }
            .sorted { $0.created < $1.created }
            .map { Item(delivery: $0) }
    }
}
