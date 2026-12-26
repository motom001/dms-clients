import AblagoCore
import SwiftUI

/// What the app knows of one Ablago while it runs. Nothing of it is written to disk, except letters on their way.
@Observable
final class Session {
    let client: AblagoClient
    /// `Account.id`; empty for the demo.
    let library: String
    let isDemo: Bool
    let outbox: Outbox
    let desk: ScanDesk
    let reminders: DeadlineReminders
    let offline: Offline
    let text = FieldText(locale: .current, yes: String(localized: "value.yes"), no: String(localized: "value.no"))

    var tab = MainTab.start
    /// A folder to open in "To do", for example from a reminder on the locked iPhone.
    var opening: FolderLink?
    /// The search field on the start screen was tapped: the search opens with the keyboard.
    var wantsToSearch = false
    private(set) var me: Me?
    /// nil with an Ablago older than the app.
    private(set) var profile: Profile?
    private(set) var picture: UIImage?
    /// The stamp of `picture`.
    @ObservationIgnored private var pictureStamp: String?
    private(set) var types: [String: FolderType] = [:]
    private(set) var newPost: [Folder] = []
    private(set) var tasks: [AblagoTask] = []
    /// Assigned or handed over by this person: open ones, and those done in the last days.
    private(set) var tasksWithOthers: [AblagoTask] = []
    private(set) var favourites: [Folder] = []
    private(set) var hasLoaded = false
    /// The last error of loading; the lists keep what they had.
    private(set) var problem: (any Error)?
    /// Says for a few seconds what has just worked, where "Undo" stands otherwise.
    private(set) var notice: String?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    /// Ticked off a moment ago and still to be taken back: Ablago cannot reopen a task, so it hears of it only afterwards.
    private(set) var undoable: AblagoTask?
    /// Ticked off while the app runs, also those still waiting: a list loaded meanwhile does not bring them back.
    private(set) var completed: Set<String> = []
    @ObservationIgnored private var waiting: [String: (task: AblagoTask, timer: Task<Void, Never>)] = [:]

    /// What came in here while another library was open.
    private(set) var news: News
    /// The same after opening this library: the lists mark it, until the person leaves for another one.
    private(set) var marked: Set<String> = []
    @ObservationIgnored private var isOpen = false
    /// Disconnected: an answer that comes late must not leave anything behind.
    @ObservationIgnored private var isForgotten = false
    /// What the library was called the last time.
    @ObservationIgnored private var knownName: String?

    convenience init(account: Account, reminders: DeadlineReminders) {
        self.init(client: AblagoClient(address: account.address, key: account.key), account: account, reminders: reminders)
        reminders.names[library] = name
    }

    /// `account`: nil for the demo.
    init(client: AblagoClient, account: Account?, reminders: DeadlineReminders) {
        self.client = client
        self.reminders = reminders
        library = account?.id ?? ""
        isDemo = account == nil
        knownName = account?.name
        news = News(seen: isDemo ? nil : UserDefaults.standard.stringArray(forKey: Self.key("seen", library)).map(Set.init))
        offline = Offline(account: account)
        outbox = Outbox(client: client, library: library, uploads: isDemo ? nil : .shared)
        desk = ScanDesk(library: isDemo ? nil : library)
        outbox.onArrival = { [weak self] in Task { await self?.load() } }
    }

    /// The name of a setting or folder that each library has for itself.
    static func key(_ name: String, _ library: String) -> String { library.isEmpty ? name : "\(name)-\(library)" }

    /// What the library is called; its address when Ablago has not said it yet.
    var name: String { profile?.library.nilIfEmpty ?? knownName ?? client.address.display }

    func enter() {
        isOpen = true
        marked = news.open()
        keepSeen()
    }

    func leave() {
        isOpen = false
        marked = []
    }

    private func look() {
        news.update(Set(newPost.map(\.id) + tasks.map(\.id)), isOpen: isOpen)
        keepSeen()
    }

    private func keepSeen() {
        if !isDemo, let seen = news.seen { UserDefaults.standard.set(Array(seen), forKey: Self.key("seen", library)) }
    }

    /// The iPhone no longer belongs to this library.
    func forgetOnThisIPhone() {
        isForgotten = true
        for name in ["seen", Self.recentKey] { UserDefaults.standard.removeObject(forKey: Self.key(name, library)) }
    }

    var isDisconnected: Bool { problem as? AblagoError == .disconnected }

    /// No connection, but the favourites are on this iPhone: they can be read, nothing can be changed.
    var isOffline: Bool { offline.hasFolders && (problem as? AblagoError)?.isTemporary == true }
    /// A letter would have to wait on this iPhone, with or without favourites on it.
    var isUnreachable: Bool { !isDemo && (!outbox.isOnline || (problem as? AblagoError)?.isTemporary == true) }

    /// Asks Ablago for a sign of life: the lists may be older than the last dead zone.
    func checkConnection() async {
        guard !isDemo else { return }
        do {
            _ = try await client.me()
            if (problem as? AblagoError)?.isTemporary == true { await load() }
        } catch let error as AblagoError where error.isTemporary {
            problem = error
        } catch {}
    }

    /// Answers questions about folders, from Ablago or from this iPhone.
    var reader: AblagoClient { isOffline ? offline.client : client }

    func turnOffline(_ on: Bool) { offline.turn(on, transport: client.transport) }

    func search(_ words: String) async throws -> FolderPage {
        if isOffline { return .search(words, in: favourites) }
        do {
            return try await client.search(words)
        } catch let error as AblagoError where error.isTemporary && offline.hasFolders {
            problem = error
            return .search(words, in: favourites)
        }
    }

    func refresh() async {
        // Finished letters from the last time, when the app was left too early.
        for scan in desk.finished { _ = try? await send(scan.id, waits: false) }
        await outbox.sendAll()
        await load()
    }

    private func load() async {
        await offline.load()
        do {
            async let me = client.me()
            async let types = client.types()
            async let tasks = client.tasks()
            async let favourites = client.favourites()
            let user = try await me
            let known = try await types
            self.me = user
            self.types = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            self.tasks = Self.sorted(try await tasks).filter { !completed.contains($0.id) }
            self.favourites = try await favourites.folders
            if let post = known.first(where: { $0.system == "post" }) {
                // Like the counter in the browser: for this person or for nobody in particular.
                newPost = try await client.newPost(type: post).folders.filter { folder in
                    let recipient = folder.values["an"]?.string ?? ""
                    return recipient.isEmpty || recipient == user.user.id
                }
            }
            // Not worth an error of its own: the person's own list is there.
            if let others = try? await client.tasksWithOthers() { tasksWithOthers = others }
            guard !isForgotten else { return }
            problem = nil
            hasLoaded = true
            offline.isUnlocked = false
            offline.update(transport: client.transport)
            look()
            await reminders.plan(self.tasks, of: library)
            await reminders.count(waitingCount, of: library)
            await loadProfile()
            remember(user.user.id)
        } catch is CancellationError {
        } catch {
            problem = error
            // Signed out in the browser, for example because the iPhone was lost.
            if isDisconnected { offline.forget() }
            if isOffline, !hasLoaded { await loadOffline() }
        }
    }

    /// So that the app can name the library and recognise the person before Ablago has answered.
    private func remember(_ user: String) {
        guard !isDemo else { return }
        let before = AccountStore.load()
        var accounts = before
        accounts.note(user: user, name: profile?.library, of: library)
        if accounts != before { try? AccountStore.save(accounts) }
        reminders.names[library] = name
    }

    /// New post and things to do, for the number on the icon of the app.
    var waitingCount: Int { newPost.count + tasks.count }

    /// Not worth an error of its own: without it there is the initial of the name.
    private func loadProfile() async {
        guard let known = try? await client.profile() else { return }
        profile = known
        guard let stamp = known.picture.stamp else {
            (picture, pictureStamp) = (nil, nil)
            return
        }
        guard stamp != pictureStamp, let data = try? await client.picture(of: known.id, stamp: stamp), let image = UIImage(data: data) else { return }
        (picture, pictureStamp) = (image, stamp)
    }

    func rename(_ name: String) async throws {
        try await client.rename(name)
        me = try await client.me()
        await loadProfile()
    }

    /// nil takes the picture away.
    func setPicture(_ picture: Data?) async throws {
        try await client.setPicture(picture)
        await loadProfile()
    }

    /// Started without a connection: the lists come from this iPhone.
    private func loadOffline() async {
        guard let known = try? await offline.client.types(), let folders = try? await offline.client.favourites().folders else { return }
        types = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        favourites = folders
        me = try? await offline.client.me()
        tasks = Self.sorted((try? await offline.client.tasks()) ?? [])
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

    /// Long enough to notice a wrong tap or to read a sentence; longer while VoiceOver reads it out.
    private var undoTime: Duration { UIAccessibility.isVoiceOverRunning ? .seconds(15) : .seconds(6) }

    /// Off the list at once; Ablago hears of it when the time for "Undo" is over, or when the app is left.
    func complete(_ task: AblagoTask) {
        guard waiting[task.id] == nil, !completed.contains(task.id) else { return }
        completed.insert(task.id)
        tasks.removeAll { $0.id == task.id }
        undoable = task
        notice = nil
        let time = undoTime
        let timer = Task { [weak self] in
            do { try await Task.sleep(for: time) } catch { return }
            await self?.finish(task.id)
        }
        waiting[task.id] = (task, timer)
    }

    func undo() {
        guard let task = undoable, let entry = waiting.removeValue(forKey: task.id) else { return }
        entry.timer.cancel()
        undoable = nil
        completed.remove(task.id)
        putBack(task)
    }

    /// The app is left: Ablago hears of everything ticked off at once, while iOS still gives the app some seconds.
    func finishAll() async {
        guard !waiting.isEmpty else { return }
        let time = BackgroundTime()
        defer { time.end() }
        for id in Array(waiting.keys) { await finish(id) }
    }

    private func finish(_ id: String) async {
        guard let entry = waiting.removeValue(forKey: id) else { return }
        entry.timer.cancel()
        if undoable?.id == id { undoable = nil }
        do {
            try await client.complete(task: id)
            reminders.forget(id, of: library)
        } catch {
            // It stays to do, and the list says why.
            completed.remove(id)
            putBack(entry.task)
            problem = error
        }
    }

    private func putBack(_ task: AblagoTask) {
        guard !tasks.contains(where: { $0.id == task.id }) else { return }
        tasks = Self.sorted(tasks + [task])
    }

    /// The task leaves the own list and stands under "With ..." from now on.
    func handOver(_ task: AblagoTask, to recipient: Recipient) async throws {
        try await client.handOver(task: task.id, to: recipient)
        tasks.removeAll { $0.id == task.id }
        reminders.forget(task.id, of: library)
        say(String(localized: "handOver.done \(recipient.name)"))
        if let others = try? await client.tasksWithOthers() { tasksWithOthers = others }
    }

    func remind(_ task: AblagoTask, _ later: Later) async throws {
        let day = later.day()
        try await client.remind(ofFolder: task.folderId, on: day, text: task.text)
        say(String(localized: "later.done \(text.date(day))"))
    }

    /// "Put in folder": the documents of the letter move there, and it leaves "New post".
    func assign(_ post: Folder, to target: FolderLink) async throws {
        try await client.assign(post: post.id, to: target.id)
        newPost.removeAll { $0.id == post.id }
        // The sheet does not wait for the lists, or for letters that are still going out.
        Task { await refresh() }
    }

    /// "Just done, no folder".
    func finish(_ post: Folder) async throws {
        try await client.finish(post: post.id)
        newPost.removeAll { $0.id == post.id }
        Task { await refresh() }
    }

    func say(_ sentence: String) {
        notice = sentence
        AccessibilityNotification.Announcement(sentence).post()
        noticeTimer?.cancel()
        let time = undoTime
        noticeTimer = Task { [weak self] in
            do { try await Task.sleep(for: time) } catch { return }
            self?.notice = nil
        }
    }

    /// The one name when all lie with the same person; otherwise nil.
    var onlyHolder: String? {
        let holders = Set(tasksWithOthers.map(\.holder))
        return holders.count == 1 ? holders.first ?? nil : nil
    }

    // MARK: Looked at last

    /// Only the ids are kept on the iPhone, never a title.
    private static let recentKey = "recent"

    private(set) var recent: [FolderLink] = []
    @ObservationIgnored private var titles: [String: String] = [:]
    @ObservationIgnored private lazy var recentIds: [String] = isDemo ? [] : UserDefaults.standard.stringArray(forKey: Self.key(Self.recentKey, library)) ?? []

    func lookedAt(_ folder: Folder) {
        titles[folder.id] = folder.title
        recentIds = Array(([folder.id] + recentIds.filter { $0 != folder.id }).prefix(6))
        if !isDemo { UserDefaults.standard.set(recentIds, forKey: Self.key(Self.recentKey, library)) }
        showRecent()
    }

    /// Asks for the titles that are not known since the app was started. What is gone falls off the list.
    func loadRecent() async {
        for id in recentIds where titles[id] == nil {
            do { titles[id] = try await client.folder(id).folder.title } catch AblagoError.notFound { recentIds.removeAll { $0 == id } } catch {}
        }
        showRecent()
    }

    private func showRecent() { recent = recentIds.compactMap { id in titles[id].map { FolderLink(id: id, title: $0) } } }

    /// "today", "yesterday" or the date.
    func day(_ iso: String) -> String {
        guard let days = FieldText.days(until: iso) else { return iso }
        return switch days {
        case 0: String(localized: "due.today")
        case -1: String(localized: "due.yesterday")
        default: text.date(iso)
        }
    }

    func setFavourite(_ on: Bool, _ folder: Folder) async throws {
        try await client.setFavourite(on, folder: folder.id)
        favourites.removeAll { $0.id == folder.id }
        if on { favourites.append(folder) }
        offline.update(transport: client.transport, force: true)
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
