import AblagoCore
import Network
import SwiftUI

/// Letters on their way to Ablago. Each one lies encrypted by iOS in a folder of the app until Ablago has it, so a dead
/// zone or a crash loses nothing. What counts is whether Ablago answers; the network state of the iPhone only says when
/// trying is worth it.
@Observable
final class Outbox {
    struct Item: Identifiable {
        var delivery: Delivery
        var problem: (any Error)?
        /// iOS is sending the file.
        var isUploading = false
        var id: UUID { delivery.id }
    }

    enum Outcome { case arrived, sending, waiting }

    private(set) var waiting: [Item] = []
    /// Whether the iPhone has a network at all.
    private(set) var isOnline = true
    /// A letter has arrived.
    @ObservationIgnored var onArrival: (() -> Void)?
    /// The post of each letter that has arrived while the app runs, so that "Assign" can open it.
    @ObservationIgnored private(set) var arrivedPosts: [UUID: String] = [:]

    private let client: AblagoClient
    private let library: String
    /// nil with the sample data: then everything stays in memory.
    private let uploads: Uploads?
    private var files: [UUID: Data] = [:]
    private var starting: Set<UUID> = []
    private var isSending = false
    private var plan = RetryPlan()
    private var retry: Task<Void, Never>?
    private let monitor = NWPathMonitor()

    init(client: AblagoClient, library: String, uploads: Uploads?) {
        self.client = client
        self.library = library
        self.uploads = uploads
        waiting = uploads?.store.all().filter { $0.library ?? "" == library }.map { Item(delivery: $0) } ?? []
        uploads?.onOutcome[library] = { [weak self] id, outcome in self?.ended(id, outcome) }
        monitor.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor in
                self?.isOnline = isOnline
                if isOnline { await self?.sendAll() }
            }
        }
        monitor.start(queue: .main)
    }

    isolated deinit {
        monitor.cancel()
        retry?.cancel()
    }

    /// Keeps the file first, then tries to send. `kept` is called as soon as the file is safe here. With `waits` it stays
    /// a few seconds with the upload, because most letters are through by then.
    func deliver(_ file: Data, _ delivery: Delivery, waits: Bool = true, kept: () -> Void = {}) async throws -> Outcome {
        // The same letter again, because the app stopped right after keeping it? Then it already lies here.
        if !waiting.contains(where: { $0.id == delivery.id }) {
            var delivery = delivery
            delivery.library = library
            if let uploads { try uploads.store.keep(file, delivery) } else { files[delivery.id] = file }
            waiting.append(Item(delivery: delivery))
        }
        kept()
        do {
            try await start(delivery.id)
            for _ in 0..<(waits ? 50 : 0) {
                guard let item = waiting.first(where: { $0.id == delivery.id }) else { return .arrived }
                guard item.isUploading || starting.contains(item.id) else { break }
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard let item = waiting.first(where: { $0.id == delivery.id }) else { return .arrived }
            if item.isUploading { return .sending }
            if let problem = item.problem { throw problem }
            return .waiting
        } catch let error as AblagoError where error.isTemporary {
            planRetry()
            return .waiting
        }
    }

    /// Now, because there is a reason to: the app was opened, the person asked for it or the network has changed.
    func sendAll() async {
        plan.reset()
        await tryAll()
    }

    func remove(_ id: UUID) async {
        guard let item = waiting.first(where: { $0.id == id }) else { return }
        forget(id)
        await uploads?.cancel(id)
        if let post = item.delivery.postId { try? await client.discardPost(post) }
    }

    func removeAll() {
        let ids = waiting.map(\.id)
        ids.forEach(forget)
        retry?.cancel()
        uploads?.onOutcome[library] = nil
        Task { [uploads] in for id in ids { await uploads?.cancel(id) } }
    }

    // MARK: Sending

    private func tryAll() async {
        guard !isSending else { return }
        isSending = true
        await lookAround()
        for item in waiting where !item.isUploading {
            do {
                try await start(item.id)
            } catch AblagoError.offline, AblagoError.unreachable {
                // The next one would only wait for the same silence.
                break
            } catch {}
        }
        isSending = false
        planRetry()
    }

    /// Letters the share extension has left here, and uploads that go on since the last time.
    private func lookAround() async {
        guard let uploads else { return }
        for delivery in uploads.store.all() where delivery.library ?? "" == library && !waiting.contains(where: { $0.id == delivery.id }) {
            waiting.append(Item(delivery: delivery))
        }
        // What starts while iOS is still answering is not in its answer.
        let before = waiting.filter(\.isUploading).map(\.id)
        let running = await uploads.running()
        before.filter { !running.contains($0) }.forEach { change($0) { $0.isUploading = false } }
        running.forEach { change($0) { $0.isUploading = true } }
    }

    /// While something waits and the app is open, it tries again by itself. Not for what waiting does not mend, like a
    /// disconnected iPhone, and not without a network: its return is reported.
    private func planRetry() {
        retry?.cancel()
        retry = nil
        let isWorthIt = waiting.contains { !$0.isUploading && ($0.problem as? AblagoError)?.isTemporary != false }
        guard isWorthIt, isOnline else { return }
        let pause = plan.next()
        retry = Task { [weak self] in
            guard (try? await Task.sleep(for: pause)) != nil, let self else { return }
            // From here on it is the current try and no longer to be cancelled.
            self.retry = nil
            await self.tryAll()
        }
    }

    /// Gets the post ready and hands the file to iOS.
    private func start(_ id: UUID) async throws {
        guard let item = waiting.first(where: { $0.id == id }), !item.isUploading, starting.insert(id).inserted else { return }
        let time = BackgroundTime()
        defer {
            starting.remove(id)
            time.end()
        }
        guard let size = files[id]?.count ?? uploads?.store.size(id) else { return forget(id) }
        var delivery = item.delivery
        let others = Set(waiting.filter { $0.id != id }.compactMap(\.delivery.postId))
        do {
            let step = try await delivery.prepare(size: size, with: client, others: others) { @MainActor sent in try self.remember(sent) }
            guard case .upload(let post) = step else { return arrived(id, post: delivery.postId) }
            // Deleted in the meantime?
            guard waiting.contains(where: { $0.id == id }) else {
                try? await client.discardPost(post)
                return
            }
            if let uploads {
                let request = try client.uploadRequest(name: delivery.name, mime: delivery.mime, toPost: post)
                uploads.start(request, file: uploads.store.fileURL(id), for: id)
                change(id) {
                    $0.isUploading = true
                    $0.problem = nil
                }
            } else {
                try await client.upload(files[id] ?? Data(), name: delivery.name, mime: delivery.mime, toPost: post)
                arrived(id, post: post)
            }
        } catch {
            delivery.failed(with: error)
            try? remember(delivery)
            change(id) { $0.problem = error }
            throw error
        }
    }

    private func ended(_ id: UUID, _ outcome: Uploads.Outcome) {
        switch outcome {
        case .arrived: arrived(id)
        case .stopped(let problem):
            change(id) {
                $0.isUploading = false
                // Without its post it simply starts over.
                $0.problem = problem == .notFound ? nil : problem
                if let delivery = uploads?.store.delivery(id) { $0.delivery = delivery }
            }
            planRetry()
        }
    }

    private func arrived(_ id: UUID, post: String? = nil) {
        if let post = post ?? waiting.first(where: { $0.id == id })?.delivery.postId { arrivedPosts[id] = post }
        forget(id)
        onArrival?()
    }

    private func remember(_ delivery: Delivery) throws {
        change(delivery.id) { $0.delivery = delivery }
        try uploads?.store.update(delivery)
    }

    private func change(_ id: UUID, _ body: (inout Item) -> Void) {
        if let index = waiting.firstIndex(where: { $0.id == id }) { body(&waiting[index]) }
    }

    private func forget(_ id: UUID) {
        waiting.removeAll { $0.id == id }
        files[id] = nil
        uploads?.store.remove(id)
    }
}
