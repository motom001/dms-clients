import AblagoCore
import SwiftUI

/// "Favourites available offline": the switch, and what lies on this iPhone because of it.
@Observable
final class Offline {
    /// The switch of this library in the settings of the app.
    private let setting: String
    private let address: ServerAddress
    private let key: String?
    private let isDemo: Bool
    private let store: OfflineStore
    /// Answers from this iPhone.
    let client: AblagoClient

    private(set) var isOn: Bool
    private(set) var items: [OfflineStore.Item] = []
    private(set) var updated: Date?
    private(set) var isUpdating = false
    /// Face ID was right; holds until the app is left or the connection is back.
    var isUnlocked = false
    @ObservationIgnored private var round: Task<Void, Never>?

    init(account: Account?) {
        isDemo = account == nil
        address = account?.address ?? DemoTransport.address
        key = account?.key
        let library = account?.id ?? ""
        setting = Session.key("offline", library)
        let base = isDemo ? URL.temporaryDirectory : URL.applicationSupportDirectory
        store = OfflineStore(folder: base.appending(path: Session.key("Offline", library), directoryHint: .isDirectory))
        client = AblagoClient(address: address, key: nil, transport: store)
        isOn = account != nil && UserDefaults.standard.bool(forKey: setting)
    }

    /// There is something to show without a connection.
    var hasFolders: Bool { isOn && updated != nil }
    var bytes: Int { items.reduce(0) { $0 + $1.bytes } }

    func load() async {
        items = await store.items
        updated = await store.updated
    }

    func turn(_ on: Bool, transport: any Transport) {
        isOn = on
        if !isDemo { UserDefaults.standard.set(on, forKey: setting) }
        if on { update(transport: transport, force: true) } else { removeAll() }
    }

    /// Not more often than every few minutes, unless the favourites have changed.
    func update(transport: any Transport, force: Bool = false) {
        guard isOn, force || updated.map({ Date.now.timeIntervalSince($0) > 300 }) ?? true else { return }
        let before = round
        before?.cancel()
        isUpdating = true
        round = Task(priority: .utility) {
            // One after the other: the end of the old round tidies up the folder.
            await before?.value
            try? await store.update(address: address, key: key, transport: transport)
            guard !Task.isCancelled else { return }
            await load()
            isUpdating = false
        }
    }

    func removeAll() {
        let before = round
        before?.cancel()
        isUpdating = false
        items = []
        updated = nil
        round = Task {
            await before?.value
            await store.removeAll()
        }
    }

    /// Everything, the switch as well: the iPhone no longer belongs to this Ablago.
    func forget() {
        isOn = false
        if !isDemo { UserDefaults.standard.removeObject(forKey: setting) }
        removeAll()
    }

    /// "Offline · as of today, 07:40"
    var asOf: String {
        guard let updated else { return "" }
        let time = updated.formatted(date: .omitted, time: .shortened)
        let day = Calendar.current.isDateInToday(updated) ? String(localized: "due.today") : updated.formatted(date: .numeric, time: .omitted)
        return "\(day), \(time)"
    }
}

/// The same calm badge wherever something comes from this iPhone.
struct OfflineBadge: View {
    @Environment(Session.self) private var session

    var body: some View {
        Label("offline.badge \(session.offline.asOf)", systemImage: "arrow.down.circle")
            .font(.footnote.bold())
            .padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundStyle(Theme.accent)
            .background(Theme.accentSoft, in: .capsule)
            .accessibilityIdentifier("offline")
    }
}

/// The switch, with a sentence that fits its position.
struct OfflineSwitch: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var model

    var body: some View {
        Toggle(isOn: Binding(get: { session.offline.isOn }, set: { session.turnOffline($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("offline.switch")
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .disabled(!canProtect && !session.offline.isOn)
        .accessibilityIdentifier("offlineSwitch")
    }

    private var canProtect: Bool { session.isDemo || model.lock.isPossible }

    private var text: LocalizedStringKey {
        if !canProtect { return "offline.impossible" }
        return session.offline.isOn ? "offline.on" : "offline.off"
    }
}

/// Stands in front of a folder without a connection until Face ID was right.
struct OfflineLock: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("offline.locked", systemImage: "faceid")
        } description: {
            Text("offline.locked.text")
        } actions: {
            Button("lock.open") { Task { await unlock() } }.buttonStyle(.borderedProminent)
        }
        .task { await unlock() }
    }

    private func unlock() async {
        if session.isDemo {
            session.offline.isUnlocked = true
        } else if await model.lock.confirm() {
            session.offline.isUnlocked = true
        }
    }
}

/// On this iPhone → Offline: what is there, how big, and away with it.
struct OfflineSettingsView: View {
    @Environment(Session.self) private var session
    @State private var asksToDelete = false

    var body: some View {
        let offline = session.offline
        List {
            Section { OfflineSwitch() }
            if offline.isOn {
                Section {
                    ForEach(offline.items) { item in
                        LabeledContent {
                            Text(verbatim: size(item.bytes))
                        } label: {
                            Label { Text(verbatim: item.title) } icon: { Image(systemName: "arrow.down.circle").foregroundStyle(Theme.accent) }
                        }
                    }
                    if offline.isUpdating {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("offline.updating").foregroundStyle(.secondary)
                        }
                    } else if offline.items.isEmpty {
                        Text("favourites.none").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("offline.items")
                } footer: {
                    if offline.updated != nil {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("offline.sum \(size(offline.bytes))")
                            Text("offline.updated \(offline.asOf)")
                            Text("offline.star")
                        }
                    }
                }
                Section("offline.protection") {
                    Text("offline.protection.text")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("offline.lost")
                        Text("offline.lost.text").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("offline.delete", role: .destructive) { asksToDelete = true }
                } footer: {
                    Text("offline.emergency")
                }
            }
        }
        .navigationTitle("offline.title")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("offline.delete.ask", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("offline.delete", role: .destructive) { session.turnOffline(false) }
            Button("action.cancel", role: .cancel) {}
        }
    }

    private func size(_ bytes: Int) -> String { Int64(bytes).formatted(.byteCount(style: .file)) }
}
