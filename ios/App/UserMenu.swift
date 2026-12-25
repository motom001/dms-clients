import AblagoCore
import PhotosUI
import SwiftUI

/// The one door to account and settings: the own picture in the top right corner.
struct UserMenu: View {
    /// Gets what is to happen once the menu is gone.
    let then: (@escaping () -> Void) -> Void
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var asksToDisconnect = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { MyAccountView() } label: {
                        HStack(spacing: 14) {
                            Avatar(size: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: session.me?.user.name ?? "").font(.headline)
                                Text("menu.account.text").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .accessibilityIdentifier("myAccount")
                }
                LibrariesSection(leave: leave)
                Section {
                    NavigationLink { ThisIPhoneView() } label: { Label("settings.title", systemImage: "iphone") }
                        .accessibilityIdentifier("thisIPhone")
                    NavigationLink { DiscoverView() } label: { Label("discover.title", systemImage: "lightbulb") }
                        .accessibilityIdentifier("discover")
                    if !session.isDemo {
                        Button {
                            leave { model.isAdding = true }
                        } label: {
                            Label("libraries.add", systemImage: "link")
                        }
                        .accessibilityIdentifier("addLibrary")
                    }
                }
                Section {
                    Button(role: .destructive) {
                        if session.isDemo { leave { model.disconnect() } } else { asksToDisconnect = true }
                    } label: {
                        disconnect
                    }
                }
            }
            .navigationTitle(session.profile?.library.nilIfEmpty.map { Text(verbatim: $0) } ?? Text(verbatim: "Ablago"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("action.done") { dismiss() } } }
            .confirmationDialog("settings.disconnect.ask", isPresented: $asksToDisconnect, titleVisibility: .visible) {
                Button(role: .destructive) { leave { model.disconnect() } } label: { disconnect }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("settings.disconnect.text")
            }
        }
    }

    private func leave(_ action: @escaping () -> Void) {
        then(action)
        dismiss()
    }

    private var disconnect: Text {
        if session.isDemo { return Text("settings.endDemo") }
        return model.sessions.count > 1 ? Text("libraries.disconnect \(model.title(of: session))") : Text("settings.disconnect")
    }
}

/// The person's picture, or the first letter of the name as in the browser.
struct Avatar: View {
    let size: CGFloat
    @Environment(Session.self) private var session

    var body: some View {
        Group {
            if let picture = session.picture {
                Image(uiImage: picture).resizable().scaledToFill()
            } else if let letter = session.me?.user.name.first {
                Text(verbatim: String(letter).uppercased())
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: size, height: size)
                    .background(Theme.accent)
            } else {
                Image(systemName: "person.crop.circle").resizable()
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

/// What belongs to the person in all of Ablago, not to this iPhone.
private struct MyAccountView: View {
    @Environment(Session.self) private var session
    @State private var choice: PhotosPickerItem?
    @State private var isBusy = false
    @State private var problem: String?
    @State private var asksForName = false
    @State private var name = ""

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Avatar(size: 104)
                    if let picture = session.profile?.picture, picture.isOn, picture.isOwn, !session.isOffline {
                        PhotosPicker(selection: $choice, matching: .images) { [isBusy] in
                            if isBusy { ProgressView() } else { Text("account.picture.change").font(.subheadline.bold()) }
                        }
                        .accessibilityIdentifier("changePicture")
                        if picture.stamp != nil {
                            Button("account.picture.remove", role: .destructive) { change { try await session.setPicture(nil) } }
                                .font(.subheadline)
                        }
                    }
                }
                .buttonStyle(.borderless)
                .disabled(isBusy)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                Button {
                    name = session.me?.user.name ?? ""
                    asksForName = true
                } label: {
                    LabeledContent("account.name") { Text(verbatim: session.me?.user.name ?? "") }
                }
                .foregroundStyle(.primary)
                .disabled(session.profile == nil || session.isOffline || isBusy)
                .accessibilityIdentifier("changeName")
                if let email = session.profile?.email { LabeledContent("account.email") { Text(verbatim: email) } }
                if let problem { ProblemText(problem) }
            } footer: {
                if session.isOffline {
                    Text("account.offline")
                } else if session.profile == nil {
                    Text("account.tooOld")
                } else if session.profile?.picture.isOn == true, session.profile?.picture.isOwn == false {
                    Text("account.picture.locked")
                } else {
                    Text("account.everywhere")
                }
            }
            if !session.isDemo {
                Section {
                    browserLink("account.passwords", "profil/sicherheit/dokument-passwoerter")
                    browserLink("account.devices", "profil/meine-geraete")
                } header: {
                    Text("account.security")
                } footer: {
                    Text("account.browser")
                }
            }
            Section("settings.connected") {
                LabeledContent("settings.address") { Text(verbatim: session.client.address.display) }
                if !session.isDemo, !session.client.address.isEncrypted {
                    Text("settings.unencrypted").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("account.title")
        .navigationBarTitleDisplayMode(.inline)
        .alert("account.name", isPresented: $asksForName) {
            TextField("account.name", text: $name).textContentType(.name)
            Button("note.save") {
                let name = self.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, name != session.me?.user.name else { return }
                change { try await session.rename(name) }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .onChange(of: choice) { _, item in
            guard let item else { return }
            choice = nil
            change {
                guard let data = try await item.loadTransferable(type: Data.self), let small = Self.portrait(data) else {
                    throw AblagoError.server(status: 422, message: String(localized: "account.picture.failed"))
                }
                try await session.setPicture(small)
            }
        }
    }

    private func browserLink(_ title: LocalizedStringKey, _ path: String) -> some View {
        Link(destination: session.client.address.url.appending(path: path)) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }

    private func change(_ action: @escaping () async throws -> Void) {
        isBusy = true
        problem = nil
        Task {
            defer { isBusy = false }
            do { try await action() } catch { problem = errorText(error) }
        }
    }

    /// The middle of the photo, small enough for Ablago (512 KB). Drawing it anew leaves out where it was taken.
    private static func portrait(_ data: Data) -> Data? {
        guard let photo = UIImage(data: data), photo.size.width > 0, photo.size.height > 0 else { return nil }
        let side = 512.0, scale = side / min(photo.size.width, photo.size.height)
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).jpegData(withCompressionQuality: 0.85) { _ in
            photo.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
    }
}
