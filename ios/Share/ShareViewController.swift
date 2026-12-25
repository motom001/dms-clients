import AblagoCore
import SwiftUI
import UniformTypeIdentifiers

/// "Ablago" in the share sheet of Mail, bank and insurance apps: the file goes to New post, unchanged.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        let providers = items.flatMap { $0.attachments ?? [] }
        let view = ShareView(providers: providers) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: view.tint(Theme.accent))
        addChild(host)
        host.view.frame = self.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

private struct SharedFile: Identifiable {
    let id = UUID()
    let name: String
    let mime: String
    let url: URL
    var delivery: Delivery
    var isDone = false
    /// Kept on this iPhone because Ablago could not be reached. The app sends it.
    var isKept = false
    /// Set for a PDF with a password.
    var pdf: ProtectedPDF?
    /// What became of the password.
    var note: String?
}

private struct ShareView: View {
    let providers: [NSItemProvider]
    let close: () -> Void

    @State private var files: [SharedFile] = []
    @State private var isLoading = true
    @State private var isSending = false
    @State private var problem: String?

    private let accounts = AccountStore.load()
    /// The library the person chose; the open one of the app until then.
    @State private var chosen: String?
    private var account: Account? { accounts.all.first { $0.id == chosen } ?? accounts.active }
    private var client: AblagoClient? { account.map { AblagoClient(address: $0.address, key: $0.key) } }
    private let store = OutboxStore.shared()
    private var isFinished: Bool { !files.isEmpty && files.allSatisfy(\.isDone) }

    var body: some View {
        NavigationStack {
            List {
                if account == nil {
                    Text("share.notConnected")
                } else if isLoading {
                    ProgressView("state.loading")
                } else if files.isEmpty {
                    Text("share.nothing")
                } else {
                    Section {
                        ForEach(files) { file in
                            Label { Text(verbatim: file.name) } icon: {
                                Image(systemName: file.isKept ? "clock.fill" : file.isDone ? "checkmark.circle.fill" : "doc.text").foregroundStyle(Theme.accent)
                            }
                        }
                    } footer: {
                        if files.count > 1 { Text("share.each") }
                    }
                    if !isFinished { ForEach(files) { file in if let pdf = file.pdf { PasswordForm(pdf: pdf) } } }
                    ForEach(files) { file in if file.isDone, let note = file.note { Text(verbatim: note).font(.subheadline) } }
                    if isFinished, files.contains(where: \.isKept) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("arrival.waiting", systemImage: "clock.fill").font(.headline)
                            Text("share.waiting.text").font(.subheadline)
                        }
                    } else if isFinished {
                        Label("arrival.title", systemImage: "tray.and.arrow.down.fill").font(.headline)
                    } else if accounts.all.count > 1 {
                        Picker("share.library", selection: Binding(get: { account?.id ?? "" }, set: { chosen = $0 })) {
                            ForEach(accounts.all) { Text(verbatim: title($0)).tag($0.id) }
                        }
                        // Once a letter is there, its file belongs to it.
                        .disabled(isSending || files.contains { $0.isDone || $0.delivery.postId != nil })
                        .accessibilityIdentifier("library")
                    } else if let address = account?.address.display {
                        Text("share.target \(address)").font(.subheadline)
                    }
                }
                if let problem {
                    Label { Text(verbatim: problem) } icon: { Image(systemName: "exclamationmark.triangle") }.foregroundStyle(.red)
                }
                if account != nil, !files.isEmpty {
                    Button { isFinished ? close() : send() } label: {
                        if isSending { ProgressView().tint(Theme.onAccent) } else { Text(isFinished ? "action.done" : "share.send") }
                    }
                    .buttonStyle(MainButtonStyle())
                    .disabled(isSending || files.contains { !$0.isDone && $0.pdf.map { !$0.password.isEmpty && !$0.isRight } ?? false })
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("share.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isFinished {
                    ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { cancel() }.disabled(isSending) }
                }
            }
        }
        .task { await load() }
        .onDisappear { removeCopies() }
    }

    /// Its name, or its address when another one has the same name.
    private func title(_ account: Account) -> String {
        guard let name = account.name, !accounts.all.contains(where: { $0.id != account.id && $0.name == name }) else { return account.address.display }
        return name
    }

    private func load() async {
        for provider in providers {
            guard let copy = await provider.temporaryCopy() else { continue }
            let delivery = Delivery(
                name: copy.name, mime: copy.mime, subject: (copy.name as NSString).deletingPathExtension, channel: "Hochgeladen")
            var file = SharedFile(name: copy.name, mime: copy.mime, url: copy.url, delivery: delivery)
            if copy.mime == "application/pdf", let data = try? Data(contentsOf: copy.url, options: .mappedIfSafe) {
                file.pdf = ProtectedPDF(data, name: copy.name)
            }
            files.append(file)
        }
        isLoading = false
    }

    private func send() {
        guard let client, let library = account?.id else { return }
        isSending = true
        problem = nil
        Task {
            defer { isSending = false }
            var isReachable = true
            for index in files.indices where !files[index].isDone {
                do {
                    let data = try Data(contentsOf: files[index].url, options: .mappedIfSafe)
                    guard data.count <= 100 * 1024 * 1024 else { throw AblagoError.tooLarge }
                    var delivery = files[index].delivery
                    delivery.library = library
                    defer { files[index].delivery = delivery }
                    do {
                        // Once is enough: every further file would only wait for the same silence.
                        guard isReachable else { throw AblagoError.unreachable }
                        try await delivery.send(data, with: client)
                        if let answer = files[index].pdf?.answer {
                            files[index].note = passwordOutcome(await client.open(delivery, with: answer), answer)
                        }
                    } catch let error as AblagoError where error.isTemporary {
                        guard let store else { throw error }
                        try store.keep(data, delivery)
                        files[index].isKept = true
                        if files[index].pdf != nil { files[index].note = String(localized: "password.later") }
                        isReachable = false
                    }
                    files[index].isDone = true
                } catch {
                    problem = errorText(error)
                    return
                }
            }
        }
    }

    private func cancel() {
        let halfDone = files.filter { !$0.isDone }.compactMap(\.delivery.postId)
        Task {
            // A post whose file never arrived would only puzzle people.
            for post in halfDone { try? await client?.discardPost(post) }
            close()
        }
    }

    private func removeCopies() {
        for file in files { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
    }
}

private struct TemporaryCopy: Sendable {
    let name: String
    let mime: String
    let url: URL
}

private extension NSItemProvider {
    /// The original file where there is one; pictures without a usual format become a JPEG.
    func temporaryCopy() async -> TemporaryCopy? {
        let types = registeredContentTypes
        guard let type = types.first(where: { $0.conforms(to: .pdf) }) ?? types.first(where: { $0.conforms(to: .image) })
            ?? types.first(where: { $0.conforms(to: .data) && !$0.conforms(to: .url) && !$0.conforms(to: .plainText) })
        else { return nil }
        let suggested = suggestedName
        return await withCheckedContinuation { continuation in
            _ = loadFileRepresentation(for: type) { url, _, _ in
                continuation.resume(returning: url.flatMap { copyOfFile($0, type: type, suggestedName: suggested) })
            }
        }
    }
}

/// The file of the other app is gone once the callback returns, so it is copied right there.
private nonisolated func copyOfFile(_ source: URL, type: UTType, suggestedName: String?) -> TemporaryCopy? {
    var name = suggestedName ?? source.lastPathComponent
    if (name as NSString).pathExtension.isEmpty {
        name += "." + (source.pathExtension.isEmpty ? type.preferredFilenameExtension ?? "data" : source.pathExtension)
    }
    name = name.replacingOccurrences(of: "/", with: "-")
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if type.conforms(to: .image), !type.conforms(to: .jpeg), !type.conforms(to: .png),
           let picture = UIImage(contentsOfFile: source.path)?.jpegData(compressionQuality: 0.85) {
            name = (name as NSString).deletingPathExtension + ".jpg"
            let target = folder.appending(path: name)
            try picture.write(to: target, options: .completeFileProtection)
            return TemporaryCopy(name: name, mime: "image/jpeg", url: target)
        }
        let target = folder.appending(path: name)
        try FileManager.default.copyItem(at: source, to: target)
        return TemporaryCopy(name: name, mime: type.preferredMIMEType ?? "application/octet-stream", url: target)
    } catch {
        return nil
    }
}
