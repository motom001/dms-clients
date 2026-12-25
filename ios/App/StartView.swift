import AblagoCore
import SwiftUI
import UniformTypeIdentifiers

struct StartView: View {
    @Environment(Session.self) private var session
    @State private var camera: CameraModel?
    @State private var showsFiles = false
    @State private var showsSettings = false
    @State private var arrival: Arrival?
    /// A letter that got here while the camera was still closing: iOS would drop a sheet shown at that moment.
    @State private var arrivalAfterCamera: Arrival?
    @State private var showsCamera = false
    @State private var problem: String?
    @State private var isPreparing = false

    var body: some View {
        List {
            if session.isDemo { Section { Label("start.demo", systemImage: "theatermasks").font(.subheadline) } }
            Section {
                Button { scan() } label: {
                    if isPreparing {
                        ProgressView().tint(Theme.onAccent)
                    } else {
                        Label("start.scan", systemImage: "camera")
                    }
                }
                .buttonStyle(MainButtonStyle())
                .disabled(isPreparing)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                if let problem { ProblemText(problem) }
            }
            ProblemSection()
            if !drafts.isEmpty { unfinished }
            if !session.outbox.waiting.isEmpty { waiting }
            ReminderQuestion()
            Section("start.newPost") {
                ForEach(session.newPost.prefix(8)) { folder in
                    FolderRow(folder: folder, detail: detail(folder))
                }
                if session.newPost.isEmpty { Text(session.hasLoaded ? "start.newPost.none" : "state.loading").foregroundStyle(.secondary) }
            }
            Section("start.due") {
                let due = session.tasks.filter { $0.date != nil }.prefix(3)
                ForEach(due) { TaskRow(task: $0) }
                if due.isEmpty { Text(session.hasLoaded ? "start.due.none" : "state.loading").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("tab.start")
        .refreshable { await session.refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("start.file", systemImage: "doc.badge.plus") { showsFiles = true }
                Button("settings.title", systemImage: "person.crop.circle") { showsSettings = true }
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sheet(item: $arrival) { arrival in
            ArrivalView(arrival: arrival) { scan() }
        }
        .onChange(of: camera == nil) { _, isClosing in if !isClosing { showsCamera = true } }
        .fullScreenCover(item: $camera, onDismiss: cameraIsGone) { model in
            CameraScreen(model: model) { isComplete in
                camera = nil
                if isComplete { deliver(model.scan) } else { session.desk.remove(model.scan) }
            }
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.pdf, .image, .data], onCompletion: importFile)
    }

    /// Letters whose camera was left before "Done", for example by a call.
    private var drafts: [Scan] { camera == nil ? session.desk.unfinished.filter { !$0.pages.isEmpty } : [] }

    private var unfinished: some View {
        Section("start.draft") {
            ForEach(drafts) { scan in
                Button { camera = CameraModel(desk: session.desk, scan: scan.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("start.draft.continue")
                        Text("arrival.pages \(scan.pages.count)").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .swipeActions { Button("action.delete", role: .destructive) { session.desk.remove(scan.id) } }
            }
        }
    }

    private var waiting: some View {
        Section(session.outbox.waiting.allSatisfy(\.isUploading) ? "arrival.sending" : "start.waiting") {
            ForEach(session.outbox.waiting) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.delivery.subject ?? item.delivery.name)
                    Text(verbatim: item.isUploading ? String(localized: "arrival.sending.text") : item.problem.map(errorText) ?? String(localized: "start.waiting.text"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("action.delete", role: .destructive) { Task { await session.outbox.remove(item.id) } }
                }
            }
        }
    }

    private func detail(_ folder: Folder) -> String? {
        let date = folder.values["datum"]?.string.map { session.text.date($0) }
        return [folder.values["von"]?.string, date].compactMap { $0?.nilIfEmpty }.joined(separator: " · ").nilIfEmpty
    }

    private func scan() {
        problem = nil
        if hasCamera { camera = CameraModel(desk: session.desk, scan: session.desk.begin()) } else { showsFiles = true }
    }

    private var hasCamera: Bool {
        #if DEBUG
        if SampleLetter.isWanted { return true }
        #endif
        return Camera.isAvailable
    }

    private func deliver(_ scan: UUID) {
        guard let letter = session.desk.scan(scan), !letter.pages.isEmpty else { return }
        let subject = String(localized: "scan.subject \(letter.created.formatted(date: .numeric, time: .shortened))")
        send(subject, pages: letter.pages.count) { try await session.send(scan) }
    }

    private func importFile(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        let delivery = Delivery(
            name: url.lastPathComponent, mime: type.preferredMIMEType ?? "application/octet-stream",
            subject: url.deletingPathExtension().lastPathComponent, channel: "Hochgeladen")
        send(delivery.subject ?? delivery.name, pages: nil) {
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
            defer { url.stopAccessingSecurityScopedResource() }
            return try await session.outbox.deliver(try Data(contentsOf: url), delivery)
        }
    }

    private func send(_ subject: String, pages: Int?, deliver: @escaping () async throws -> Outbox.Outcome) {
        isPreparing = true
        problem = nil
        Task {
            defer { isPreparing = false }
            do {
                show(Arrival(outcome: try await deliver(), subject: subject, pages: pages))
                await session.refresh()
            } catch {
                problem = errorText(error)
            }
        }
    }

    private func show(_ new: Arrival) {
        if showsCamera { arrivalAfterCamera = new } else { arrival = new }
    }

    private func cameraIsGone() {
        showsCamera = false
        guard let waiting = arrivalAfterCamera else { return }
        arrivalAfterCamera = nil
        arrival = waiting
    }
}

struct Arrival: Identifiable {
    let id = UUID()
    let outcome: Outbox.Outcome
    let subject: String
    let pages: Int?
}

/// "It is in New post" – or honestly "It is being sent" or "It is waiting".
private struct ArrivalView: View {
    let arrival: Arrival
    let another: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var symbol: String {
        switch arrival.outcome {
        case .arrived: "checkmark.circle.fill"
        case .sending: "arrow.up.circle.fill"
        case .waiting: "clock.fill"
        }
    }

    private var title: LocalizedStringKey {
        switch arrival.outcome {
        case .arrived: "arrival.title"
        case .sending: "arrival.sending"
        case .waiting: "arrival.waiting"
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 64)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text(title).font(.title.bold()).multilineTextAlignment(.center)
            VStack(spacing: 4) {
                Text(verbatim: arrival.subject)
                if let pages = arrival.pages { Text("arrival.pages \(pages)") }
            }
            .foregroundStyle(.secondary)
            switch arrival.outcome {
            case .arrived: EmptyView()
            case .sending: Text("arrival.sending.text").multilineTextAlignment(.center)
            case .waiting: Text("arrival.waiting.text").multilineTextAlignment(.center)
            }
            Spacer()
            Button("action.done") { dismiss() }.buttonStyle(MainButtonStyle())
            Button("arrival.another") {
                dismiss()
                another()
            }
        }
        .padding(24)
        .presentationDetents([.medium, .large])
    }
}
