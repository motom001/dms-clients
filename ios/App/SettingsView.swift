import AblagoCore
import SwiftUI

/// Everything that counts for this iPhone only.
struct ThisIPhoneView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @AppStorage(CameraModel.byItselfKey) private var shootsByItself = true

    var body: some View {
        List {
            if !session.isDemo {
                Section {
                    Toggle("settings.lock", isOn: Binding(get: { model.lock.isEnabled && model.lock.isPossible }, set: { setLock($0) }))
                        .disabled(!model.lock.isPossible)
                } footer: {
                    Text(model.lock.isPossible ? "settings.lock.text" : "settings.lock.impossible")
                }
            }
            OutsideSection()
            Section("settings.outside.ways") {
                NavigationLink { NotificationsView() } label: {
                    LabeledContent("notifications.title") { Text(session.reminders.isOn ? "offline.state.on" : "offline.state.off") }
                }
                .accessibilityIdentifier("notifications")
            }
            Section("settings.inside") {
                NavigationLink { OfflineSettingsView() } label: {
                    LabeledContent("offline.title") { Text(session.offline.isOn ? "offline.state.on" : "offline.state.off") }
                }
                Toggle(isOn: $shootsByItself) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("settings.shoots")
                        Text(shootsByItself ? "settings.shoots.on" : "settings.shoots.off").font(.footnote).foregroundStyle(.secondary)
                    }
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
        }
        .navigationTitle("settings.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    /// Switching the lock off is as sensitive as opening it.
    private func setLock(_ on: Bool) {
        Task { if await model.lock.confirm() { model.lock.isEnabled = on } }
    }
}

/// How much others may read over the person's shoulder. One choice for everything the app shows outside of itself.
private struct OutsideSection: View {
    @Environment(Session.self) private var session

    var body: some View {
        Section {
            row(false, "settings.outside.hints", "settings.outside.hints.text")
            row(true, "settings.outside.titles", "settings.outside.titles.text")
        } header: {
            Text("settings.outside")
        } footer: {
            Text("settings.outside.locked")
        }
    }

    private func row(_ titles: Bool, _ name: LocalizedStringKey, _ example: LocalizedStringKey) -> some View {
        let isChosen = session.reminders.showsTitles == titles
        return Button {
            session.reminders.showsTitles = titles
            Task { await session.reminders.replan() }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                    Text(example).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if isChosen { Image(systemName: "checkmark").foregroundStyle(Theme.accent).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(titles ? "withTitles" : "hintsOnly")
    }
}

private struct NotificationsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Environment(\.openURL) private var openURL

    var body: some View {
        let reminders = session.reminders
        List {
            Section {
                Toggle(isOn: Binding(
                    get: { reminders.isOn },
                    set: { on in if on { Task { await reminders.agree() } } else { reminders.decline() } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("settings.reminders")
                        Text("settings.reminders.text").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("reminders")
                Toggle(isOn: Binding(
                    get: { reminders.isCounting },
                    set: { on in Task { await reminders.count(on) } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("notifications.badge")
                        Text("notifications.badge.text").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("badge")
            } header: {
                Text("notifications.when")
            } footer: {
                if !reminders.isDenied { Text("notifications.local") }
            }
            .disabled(reminders.isDenied)
            if model.sessions.count > 1 {
                Section("notifications.several") {
                    Toggle(isOn: Binding(get: { reminders.remindsOfOthers }, set: { on in Task { await reminders.remindOfOthers(on) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("notifications.others")
                            Text("notifications.others.text").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("others")
                }
                .disabled(reminders.isDenied)
            }
            if reminders.isDenied {
                Section {
                    Text("settings.reminders.denied")
                    Button("camera.settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
            }
        }
        .navigationTitle("notifications.title")
        .navigationBarTitleDisplayMode(.inline)
        // Whether iOS still allows it, after a visit to its settings.
        .task { await reminders.replan() }
    }
}
