import AblagoCore
import SwiftUI

/// Everything about this iPhone. What concerns the person or Ablago itself is in the browser.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var asksToDisconnect = false

    var body: some View {
        NavigationStack {
            List {
                Section("settings.connected") {
                    if let name = session.me?.user.name { LabeledContent("settings.person") { Text(verbatim: name) } }
                    LabeledContent("settings.address") { Text(verbatim: session.client.address.display) }
                    if !session.isDemo, !session.client.address.isEncrypted {
                        Text("settings.unencrypted").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !session.isDemo {
                    Section {
                        Toggle("settings.lock", isOn: Binding(get: { model.lock.isEnabled && model.lock.isPossible }, set: { setLock($0) }))
                            .disabled(!model.lock.isPossible)
                    } footer: {
                        Text(model.lock.isPossible ? "settings.lock.text" : "settings.lock.impossible")
                    }
                }
                if !session.isDemo { reminders }
                Section {
                    NavigationLink { OfflineSettingsView() } label: {
                        LabeledContent("offline.title") { Text(session.offline.isOn ? "offline.state.on" : "offline.state.off") }
                    }
                }
                Section {
                    Text("settings.privacy.text").font(.subheadline)
                    Link("settings.source", destination: URL(string: "https://github.com/motom001/dms-clients/tree/main/ios")!)
                } header: {
                    Text("settings.privacy")
                } footer: {
                    Text("settings.version \(version)")
                }
                Section {
                    Button(session.isDemo ? "settings.endDemo" : "settings.disconnect", role: .destructive) {
                        if session.isDemo { model.disconnect() } else { asksToDisconnect = true }
                    }
                }
            }
            .navigationTitle("settings.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("action.done") { dismiss() } } }
            .confirmationDialog("settings.disconnect.ask", isPresented: $asksToDisconnect, titleVisibility: .visible) {
                Button("settings.disconnect", role: .destructive) { model.disconnect() }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("settings.disconnect.text")
            }
        }
    }

    /// Switched on by "Yes, remind me" on the start screen, or here.
    private var reminders: some View {
        Section {
            Toggle("settings.reminders", isOn: Binding(
                get: { session.reminders.choice == .yes && !session.reminders.isDenied },
                set: { on in
                    if on { Task { await session.reminders.agree(session.tasks) } } else { session.reminders.decline() }
                }
            ))
            .disabled(session.reminders.isDenied)
        } footer: {
            if session.reminders.isDenied {
                VStack(alignment: .leading, spacing: 6) {
                    Text("settings.reminders.denied")
                    Button("camera.settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                    .font(.footnote.bold())
                }
            } else {
                Text("settings.reminders.text")
            }
        }
        // Whether iOS still allows it, after a visit to its settings.
        .task { await session.reminders.plan(session.tasks) }
    }

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    /// Switching the lock off is as sensitive as opening it.
    private func setLock(_ on: Bool) {
        Task { if await model.lock.confirm() { model.lock.isEnabled = on } }
    }
}
