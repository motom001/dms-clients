import LocalAuthentication
import SwiftUI

/// Face ID, Touch ID or the code of the iPhone before anything of Ablago is visible.
@Observable
final class AppLock {
    /// Long enough to look something up in another app and come back.
    private static let grace: TimeInterval = 60

    private(set) var isLocked = false
    private var leftAt: Date?
    private var isAsking = false
    /// Face ID comes up by itself only once. After "Cancel" the person taps the button.
    private var hasAsked = false

    var isEnabled: Bool = UserDefaults.standard.object(forKey: "lock") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isEnabled, forKey: "lock") }
    }

    /// Without a code on the iPhone there is nothing to ask for.
    var isPossible: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func lockIfWanted() {
        guard isEnabled, isPossible else { return }
        isLocked = true
        hasAsked = false
    }

    func wentToBackground() { leftAt = leftAt ?? .now }

    func cameBack(protecting: Bool) {
        defer { leftAt = nil }
        if protecting, let leftAt, Date.now.timeIntervalSince(leftAt) > Self.grace { lockIfWanted() }
    }

    func askByItself() async {
        guard isLocked, !hasAsked else { return }
        hasAsked = true
        await unlock()
    }

    func unlock() async {
        if await confirm() { isLocked = false }
    }

    func unlockWithoutAsking() { isLocked = false }

    /// Asks for Face ID, Touch ID or the code. Also before the lock is switched off.
    func confirm() async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        let reason = String(localized: "lock.reason")
        return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

/// Lies above everything, sheets included, while the app is locked or not in front. So the app switcher shows no letter.
final class Shield {
    private var window: UIWindow?

    func update(phase: ScenePhase, model: AppModel) {
        let hidesContent = phase != .active && model.session?.isDemo == false
        guard model.lock.isLocked || hidesContent else {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: ShieldView(lock: model.lock).tint(Theme.accent))
        window.isHidden = false
        self.window = window
    }
}

private struct ShieldView: View {
    let lock: AppLock

    var body: some View {
        VStack(spacing: 28) {
            Logo().frame(width: 96)
            if lock.isLocked {
                Button("lock.open") { Task { await lock.unlock() } }
                    .buttonStyle(MainButtonStyle())
                    .frame(maxWidth: 260)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .ignoresSafeArea()
    }
}
