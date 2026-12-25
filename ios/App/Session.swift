import AblagoCore
import SwiftUI

/// What the app knows of one Ablago while it runs. Nothing of it is written to disk, except letters on their way.
@Observable
final class Session {
    let client: AblagoClient
    let isDemo: Bool
    let outbox: Outbox
    let desk: ScanDesk
    let text = FieldText(locale: .current, yes: String(localized: "value.yes"), no: String(localized: "value.no"))

    private(set) var me: Me?
    private(set) var types: [String: FolderType] = [:]
    private(set) var newPost: [Folder] = []
    private(set) var tasks: [AblagoTask] = []
    private(set) var favourites: [Folder] = []
    private(set) var hasLoaded = false
    /// The last error of loading; the lists keep what they had.
    private(set) var problem: (any Error)?

    init(client: AblagoClient, isDemo: Bool) {
        self.client = client
        self.isDemo = isDemo
        outbox = Outbox(client: client, uploads: isDemo ? nil : .shared)
        desk = ScanDesk(isDemo: isDemo)
        outbox.onArrival = { [weak self] in Task { await self?.load() } }
    }

    var isDisconnected: Bool { problem as? AblagoError == .disconnected }

    func refresh() async {
        // Finished letters from the last time, when the app was left too early.
        for scan in desk.finished { _ = try? await send(scan.id, waits: false) }
        await outbox.sendAll()
        await load()
    }

    private func load() async {
        do {
            async let me = client.me()
            async let types = client.types()
            async let tasks = client.tasks()
            async let favourites = client.favourites()
            let user = try await me
            let known = try await types
            self.me = user
            self.types = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            self.tasks = Self.sorted(try await tasks)
            self.favourites = try await favourites.folders
            if let post = known.first(where: { $0.system == "post" }) {
                // Like the counter in the browser: for this person or for nobody in particular.
                newPost = try await client.newPost(type: post).folders.filter { folder in
                    let recipient = folder.values["an"]?.string ?? ""
                    return recipient.isEmpty || recipient == user.user.id
                }
            }
            problem = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            problem = error
        }
    }

    private var sending: Set<UUID> = []

    /// Sends a photographed letter.
    @discardableResult func send(_ scan: UUID, waits: Bool = true) async throws -> Outbox.Outcome {
        guard desk.scan(scan) != nil, sending.insert(scan).inserted else { return .sending }
        defer { sending.remove(scan) }
        desk.finish(scan)
        let file = try await desk.document(scan)
        guard let letter = desk.scan(scan) else { return .sending }
        let subject = String(localized: "scan.subject \(letter.created.formatted(date: .numeric, time: .shortened))")
        let delivery = Delivery(id: scan, name: "Scan.pdf", mime: "application/pdf", subject: subject, channel: "Scan", created: letter.created)
        return try await outbox.deliver(file, delivery, waits: waits) { desk.remove(scan) }
    }

    func complete(_ task: AblagoTask) async throws {
        try await client.complete(task: task.id)
        tasks.removeAll { $0.id == task.id }
    }

    func setFavourite(_ on: Bool, _ folder: Folder) async throws {
        try await client.setFavourite(on, folder: folder.id)
        favourites.removeAll { $0.id == folder.id }
        if on { favourites.append(folder) }
    }

    func typeName(_ folder: Folder) -> String { types[folder.typeId]?.name(in: text.language) ?? "" }
    func isPost(_ folder: Folder) -> Bool { types[folder.typeId]?.system == "post" }

    /// Dated tasks first, the most urgent on top.
    private static func sorted(_ tasks: [AblagoTask]) -> [AblagoTask] {
        tasks.sorted { ($0.date ?? "9999", $0.text) < ($1.date ?? "9999", $1.text) }
    }

    /// "until 15/01/2027 · 24 days left"
    func due(_ task: AblagoTask) -> String? {
        guard let date = task.date, let days = FieldText.days(until: date) else { return nil }
        let left = switch days {
        case ..<0: String(localized: "due.overdue")
        case 0: String(localized: "due.today")
        default: String(localized: "due.days \(days)")
        }
        return "\(text.date(date)) · \(left)"
    }
}
