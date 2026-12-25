import AblagoCore
import SwiftUI

@main
struct AblagoApp: App {
    @State private var model = AppModel()

    init() { NotificationTaps.shared.listen() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.accent)
                #if DEBUG
                // For the screenshots of UITests/: the simulator ignores the appearance a test asks for.
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : nil)
                #endif
                // The QR code under "My devices" in Ablago. Only fills in the address; connecting stays a tap of the person.
                .onOpenURL { url in
                    guard let link = ConnectLink(url) else { return }
                    model.link = link
                    if model.session != nil { model.isAdding = true }
                }
        }
        .backgroundTask(.urlSession(Uploads.identifier)) { await Uploads.shared.deliverEvents() }
    }
}

/// Which libraries the app is connected to, if any, and which one is open.
@Observable
final class AppModel {
    /// All of them, in the order they were connected. They live side by side, so that letters of each go out and the
    /// others can say that something new has come.
    private(set) var sessions: [Session] = []
    /// The one that is open.
    private(set) var session: Session?
    /// The person connects a further library, or the same one again.
    var isAdding = false
    @ObservationIgnored private var reminders = DeadlineReminders(isDemo: false)
    /// iOS has started the app in the background while the iPhone is locked: the key cannot be read before it is unlocked.
    private(set) var waitsForUnlock = false
    var link: ConnectLink?
    /// Just connected: the app asks now what iOS would otherwise ask in the middle of something else.
    var isSettingUp = false
    let lock = AppLock()
    /// A reminder that was tapped, until its library is open.
    @ObservationIgnored private var tap: NotificationTaps.Tap?

    #if DEBUG
    @ObservationIgnored private(set) var breakingLine: BreakingLine?
    #endif

    init() {
        #if DEBUG
        // What comes only once, also in the demo: every test sees it like on a new iPhone.
        if ProcessInfo.processInfo.arguments.contains("-fresh") {
            for key in [DeadlineReminders.key, DeadlineReminders.othersKey, DeadlineReminders.titlesKey, DeadlineReminders.badgeKey, FoldTip.key, StartView.tipKey, TourView.key, CameraModel.byItselfKey] { UserDefaults.standard.removeObject(forKey: key) }
        }
        #endif
        NotificationTaps.shared.onTap = { [weak self] in
            self?.tap = $0
            self?.openTap()
        }
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            startDemo()
            return
        }
        #if DEBUG
        // Every test starts like on a new iPhone, whatever the one before has left.
        if ProcessInfo.processInfo.arguments.contains("-fresh") {
            AccountStore.delete()
            Uploads.shared.store.removeAll()
            lock.isEnabled = true
        }
        // Already connected: "-connect http://localhost:18099", the pretended Ablago of scripts/walk.sh. Without the lock,
        // because nobody is there to answer when the simulator asks for the code.
        if let address = UserDefaults.standard.string(forKey: "connect").flatMap({ try? ServerAddress($0) }) {
            UserDefaults.standard.set(true, forKey: "installed")
            var accounts = AccountStore.load()
            accounts.connect(address, key: "dms_test", user: nil)
            try? AccountStore.save(accounts)
            lock.isEnabled = false
        }
        #endif
        open()
    }

    /// Finds the libraries in the keychain, at the start or once the iPhone is unlocked.
    func open() {
        guard session == nil else { return }
        waitsForUnlock = AccountStore.isLocked
        guard !waitsForUnlock else { return }
        let defaults = UserDefaults.standard
        // The keychain outlives the app. Whoever deletes the app and installs it again starts from the beginning.
        if !defaults.bool(forKey: "installed") {
            AccountStore.delete()
            defaults.set(true, forKey: "installed")
        }
        let accounts = AccountStore.load()
        guard let active = accounts.active else { return }
        sessions = accounts.all.map { Session(account: $0, reminders: reminders) }
        enter(active.id)
        lock.lockIfWanted()
        openTap()
    }

    /// The folder of the tapped reminder, in "To do" of its library.
    private func openTap() {
        guard let tap, let target = sessions.first(where: { $0.library == tap.library }) ?? session else { return }
        self.tap = nil
        if target !== session { change(to: target) }
        target.tab = .tasks
        let title = target.tasks.first { $0.folderId == tap.folder }?.folderTitle ?? ""
        target.opening = FolderLink(id: tap.folder, title: title)
    }

    func connect(_ address: ServerAddress, key: String) async throws {
        if session?.isDemo == true { disconnect() }
        // Whether it is a library the app already knows. The first one cannot be.
        let user = sessions.isEmpty ? nil : try? await AblagoClient(address: address, key: key).me().user.id
        var accounts = AccountStore.load()
        let account = accounts.connect(address, key: key, user: user)
        try AccountStore.save(accounts)
        let new = Session(account: account, reminders: reminders)
        if let index = sessions.firstIndex(where: { $0.library == account.id }) { sessions[index] = new } else { sessions.append(new) }
        enter(account.id)
        isAdding = false
        isSettingUp = true
    }

    /// Opens another library.
    func change(to session: Session) {
        var accounts = AccountStore.load()
        accounts.activate(session.library)
        // At worst the app opens the other one the next time. An empty list means the keychain did not answer.
        if !accounts.all.isEmpty { try? AccountStore.save(accounts) }
        enter(session.library)
        Task { await reminders.replan() }
    }

    private func enter(_ library: String) {
        if let old = session, old.library != library {
            old.leave()
            Task { await old.finishAll() }
        }
        reminders.active = library
        session = sessions.first { $0.library == library }
        session?.enter()
    }

    /// Letters that wait in the other libraries, and what has come there.
    func refreshOthers() async {
        for other in sessions where other !== session { await other.refresh() }
    }

    /// The number at the own picture.
    var newsElsewhere: Int { sessions.reduce(0) { $0 + ($1 === session ? 0 : $1.news.new.count) } }

    /// Its name, or its address when another one has the same name.
    func title(of session: Session) -> String {
        sessions.contains { $0 !== session && $0.name == session.name } ? session.client.address.display : session.name
    }

    func startDemo() {
        let german = Bundle.main.preferredLocalizations.first == "de"
        var transport: any Transport = DemoTransport(german: german)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-loses-connection") {
            let line = BreakingLine(transport)
            breakingLine = line
            transport = line
        }
        #endif
        let demo = Session(client: AblagoClient(address: DemoTransport.address, key: nil, transport: transport), account: nil, reminders: DeadlineReminders(isDemo: true))
        sessions = [demo]
        session = demo
        demo.enter()
    }

    /// Forgets everything of the open library on this iPhone: key, address and letters that were still waiting. Others stay.
    func disconnect() {
        guard let old = session else { return }
        if !old.isDemo {
            var accounts = AccountStore.load()
            accounts.remove(old.library)
            // The key must go, even if that costs the others.
            do { try AccountStore.save(accounts) } catch { AccountStore.delete() }
            old.outbox.removeAll()
            old.forgetOnThisIPhone()
            old.offline.forget()
            reminders.forget(library: old.library)
        }
        old.desk.removeAll()
        sessions.removeAll { $0 === old }
        session = nil
        isSettingUp = false
        if let next = sessions.first { change(to: next) } else { lock.unlockWithoutAsking() }
    }
}

#if DEBUG
/// For UITests/: the connection is gone for good once the app was left.
actor BreakingLine: Transport {
    private let transport: any Transport
    private var isTorn = false

    init(_ transport: any Transport) { self.transport = transport }

    func tear() { isTorn = true }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        if isTorn { throw AblagoError.offline }
        return try await transport.send(request)
    }
}
#endif

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var shield = Shield()

    var body: some View {
        Group {
            if model.session != nil, model.isSettingUp {
                SetupView()
            } else if model.isAdding, model.session != nil {
                WelcomeView()
            } else if let session = model.session {
                MainView().environment(session).id(ObjectIdentifier(session))
            } else if model.waitsForUnlock {
                Logo().frame(width: 96)
            } else {
                WelcomeView()
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            if phase == .background {
                model.lock.wentToBackground()
                model.sessions.forEach { $0.offline.isUnlocked = false }
                #if DEBUG
                Task { await model.breakingLine?.tear() }
                #endif
            }
            if phase == .active, model.waitsForUnlock { model.open() }
            if phase == .active { model.lock.cameBack(protecting: model.session?.isDemo == false) }
            shield.update(phase: phase, model: model)
            if phase == .active { Task { await model.lock.askByItself() } }
        }
        .onChange(of: model.lock.isLocked) { shield.update(phase: phase, model: model) }
    }
}
