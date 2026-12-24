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
                    if let address = ConnectLink.address(in: url) { model.addressFromLink = address }
                }
        }
    }
}

/// Which Ablago the app is connected to, if any.
@Observable
final class AppModel {
    private(set) var session: Session?
    var addressFromLink: String?
    let lock = AppLock()

    init() {
        let defaults = UserDefaults.standard
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            startDemo()
            return
        }
        // The keychain outlives the app. Whoever deletes the app and installs it again starts from the beginning.
        if !defaults.bool(forKey: "installed") {
            AccountStore.delete()
            defaults.set(true, forKey: "installed")
        }
        if let account = AccountStore.load() {
            session = Session(client: AblagoClient(address: account.address, key: account.key), isDemo: false)
            lock.lockIfWanted()
        }
    }

    func connect(_ account: Account) throws {
        try AccountStore.save(account)
        session = Session(client: AblagoClient(address: account.address, key: account.key), isDemo: false)
    }

    func startDemo() {
        let german = Bundle.main.preferredLocalizations.first == "de"
        session = Session(
            client: AblagoClient(address: DemoTransport.address, key: nil, transport: DemoTransport(german: german)), isDemo: true)
    }

    /// Forgets everything on this iPhone: key, address and letters that were still waiting.
    func disconnect() {
        if session?.isDemo == false {
            AccountStore.delete()
            session?.outbox.removeAll()
        }
        session?.desk.removeAll()
        session = nil
        lock.unlockWithoutAsking()
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var shield = Shield()

    var body: some View {
        Group {
            if let session = model.session {
                MainView().environment(session).id(ObjectIdentifier(session))
            } else {
                WelcomeView()
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            if phase == .background { model.lock.wentToBackground() }
            if phase == .active { model.lock.cameBack(protecting: model.session?.isDemo == false) }
            shield.update(phase: phase, model: model)
            if phase == .active { Task { await model.lock.askByItself() } }
        }
        .onChange(of: model.lock.isLocked) { shield.update(phase: phase, model: model) }
    }
}
