import AblagoCore
import SwiftUI

@main
struct AblagoApp: App {
    @State private var model = AppModel()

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
                    if let link = ConnectLink(url) { model.link = link }
                }
        }
        .backgroundTask(.urlSession(Uploads.identifier)) { await Uploads.shared.deliverEvents() }
    }
}

/// Which Ablago the app is connected to, if any.
@Observable
final class AppModel {
    private(set) var session: Session?
    /// iOS has started the app in the background while the iPhone is locked: the key cannot be read before it is unlocked.
    private(set) var waitsForUnlock = false
    var link: ConnectLink?
    /// Just connected: the app asks now what iOS would otherwise ask in the middle of something else.
    var isSettingUp = false
    let lock = AppLock()

    #if DEBUG
    @ObservationIgnored private(set) var breakingLine: BreakingLine?
    #endif

    init() {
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
            Session.forgetRecent()
            for key in [Offline.key, DeadlineReminders.key, DeadlineReminders.titlesKey, DeadlineReminders.badgeKey, FoldTip.key, StartView.tipKey, TourView.key, CameraModel.byItselfKey] { UserDefaults.standard.removeObject(forKey: key) }
        }
        // Already connected: "-connect http://localhost:18099", the pretended Ablago of scripts/walk.sh. Without the lock,
        // because nobody is there to answer when the simulator asks for the code.
        if let address = UserDefaults.standard.string(forKey: "connect").flatMap({ try? ServerAddress($0) }) {
            UserDefaults.standard.set(true, forKey: "installed")
            try? AccountStore.save(Account(address: address, key: "dms_test"))
            lock.isEnabled = false
        }
        #endif
        open()
    }

    /// Finds the account in the keychain, at the start or once the iPhone is unlocked.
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
        if let account = AccountStore.load() {
            session = Session(client: AblagoClient(address: account.address, key: account.key), account: account)
            lock.lockIfWanted()
        }
    }

    func connect(_ account: Account) throws {
        try AccountStore.save(account)
        session = Session(client: AblagoClient(address: account.address, key: account.key), account: account)
        isSettingUp = true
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
        session = Session(client: AblagoClient(address: DemoTransport.address, key: nil, transport: transport), account: nil)
    }

    /// Forgets everything on this iPhone: key, address and letters that were still waiting.
    func disconnect() {
        if session?.isDemo == false {
            AccountStore.delete()
            session?.outbox.removeAll()
            session?.reminders.removeAll()
            Session.forgetRecent()
            session?.offline.forget()
        }
        session?.desk.removeAll()
        session = nil
        isSettingUp = false
        lock.unlockWithoutAsking()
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
                model.session?.offline.isUnlocked = false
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
