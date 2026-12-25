import AblagoCore
import SwiftUI
import UniformTypeIdentifiers

struct StartView: View {
    static let tipKey = "startTip"
    @Binding var path: [FolderLink]
    @AppStorage(StartView.tipKey) private var isTipGone = false
    @AppStorage(TourView.key) private var isTourOffered = false
    @State private var showsTour = false
    @State private var scansCode = false
    @Environment(Session.self) private var session
    @State private var camera: CameraModel?
    @State private var showsFiles = false
    @State private var showsSettings = false
    /// Chosen in the user menu and changes the screen below it, so it waits until the menu is gone.
    @State private var afterMenu: (() -> Void)?
    @State private var arrival: Arrival?
    /// A letter that got here while the camera was still closing: iOS would drop a sheet shown at that moment.
    @State private var arrivalAfterCamera: Arrival?
    /// Chosen under "It is in New post", done once that sheet is gone.
    @State private var afterArrival: (() -> Void)?
    @State private var showsCamera = false
    @State private var protected: ProtectedImport?
    @State private var problem: String?
    @State private var isPreparing = false

    var body: some View {
        List {
            LibraryName()
            if session.isDemo { Section { Label("start.demo", systemImage: "theatermasks").font(.subheadline) } }
            Section {
                SearchButton { scansCode = true }
                if !isTourOffered, !session.isDemo { tourOffer } else if !isTipGone, !session.isDemo { tip }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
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
            Section {
                ForEach(session.newPost.prefix(5)) { NewPostRow(folder: $0) }
                if session.newPost.count > 5 {
                    NavigationLink { NewPostView() } label: { Text("start.newPost.all \(session.newPost.count)").foregroundStyle(Theme.accent) }
                }
                if session.newPost.isEmpty { Text(session.hasLoaded ? "start.newPost.none" : "state.loading").foregroundStyle(.secondary) }
            } header: {
                HStack {
                    Text("start.newPost")
                    Spacer()
                    if !session.newPost.isEmpty { Text(verbatim: session.newPost.count.formatted()) }
                }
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
                Button("start.file", systemImage: "doc.badge.plus") { chooseFile() }
                MenuButton { showsSettings = true }
            }
        }
        .sheet(isPresented: $showsSettings) {
            afterMenu?()
            afterMenu = nil
        } content: {
            UserMenu { afterMenu = $0 }
        }
        .sheet(isPresented: $showsTour) { TourView() }
        .fullScreenCover(isPresented: $scansCode) { NumberScanner { path.append($0) } }
        .sheet(item: $arrival, onDismiss: arrivalIsGone) { arrivalView($0) }
        .sheet(item: $protected, onDismiss: arrivalIsGone) { ProtectedImportView(item: $0, result: arrivalView) }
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

    /// Once, after connecting.
    private var tourOffer: some View {
        HStack(spacing: 8) {
            Button("tour.offer", systemImage: "play.circle") {
                isTourOffered = true
                showsTour = true
            }
            .font(.subheadline.bold())
            .frame(minHeight: 44)
            .accessibilityIdentifier("tourOffer")
            Spacer(minLength: 0)
            Button("action.close", systemImage: "xmark") { isTourOffered = true }
                .labelStyle(.iconOnly).font(.footnote).foregroundStyle(.secondary).frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .padding(.top, 6)
        .padding(.leading, 4)
    }

    private var tip: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("start.tip").font(.footnote).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button("action.close", systemImage: "xmark") { isTipGone = true }
                .labelStyle(.iconOnly).font(.footnote).foregroundStyle(.secondary).buttonStyle(.plain).frame(minWidth: 44, minHeight: 32)
        }
        .padding(.top, 10)
        .padding(.leading, 4)
    }

    private func arrivalView(_ arrival: Arrival) -> ArrivalView {
        ArrivalView(arrival: arrival) {
            afterArrival = { scan() }
        } assign: { post in
            afterArrival = { path.append(FolderLink(id: post, title: arrival.subject)) }
        }
    }

    private func arrivalIsGone() {
        afterArrival?()
        afterArrival = nil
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
        send(subject, pages: letter.pages.count, delivery: scan) { try await session.send(scan) }
    }

    private func chooseFile() {
        #if DEBUG
        if SamplePDF.isWanted {
            protect(SamplePDF.file, Delivery(name: SamplePDF.name, mime: "application/pdf", subject: "Gehaltsabrechnung November", channel: "Hochgeladen"))
            return
        }
        #endif
        showsFiles = true
    }

    /// true: the file is a PDF with a password, and the app asks for it first.
    @discardableResult private func protect(_ file: Data, _ delivery: Delivery) -> Bool {
        guard let pdf = ProtectedPDF(file, name: delivery.name) else { return false }
        protected = ProtectedImport(pdf: pdf, delivery: delivery)
        return true
    }

    private func importFile(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        let delivery = Delivery(
            name: url.lastPathComponent, mime: type.preferredMIMEType ?? "application/octet-stream",
            subject: url.deletingPathExtension().lastPathComponent, channel: "Hochgeladen")
        do {
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
            defer { url.stopAccessingSecurityScopedResource() }
            let file = try Data(contentsOf: url)
            if protect(file, delivery) { return }
            send(delivery.subject ?? delivery.name, pages: nil, delivery: delivery.id) { try await session.outbox.deliver(file, delivery) }
        } catch {
            problem = errorText(error)
        }
    }

    private func send(_ subject: String, pages: Int?, delivery: UUID, deliver: @escaping () async throws -> Outbox.Outcome) {
        isPreparing = true
        problem = nil
        Task {
            defer { isPreparing = false }
            do {
                let outcome = try await deliver()
                let post = outcome == .arrived ? session.outbox.arrivedPosts[delivery] : nil
                show(Arrival(outcome: outcome, subject: subject, pages: pages, post: post))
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
        showWaitingArrival()
    }

    private func showWaitingArrival() {
        guard let waiting = arrivalAfterCamera else { return }
        arrivalAfterCamera = nil
        arrival = waiting
    }
}

/// Looks like the search field and leads to it, so there is only one search.
private struct SearchButton: View {
    let scan: () -> Void
    @Environment(Session.self) private var session

    var body: some View {
        HStack(spacing: 0) {
            Button {
                session.wantsToSearch = true
                session.tab = .search
            } label: {
                Label("search.prompt", systemImage: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .accessibilityIdentifier("searchOnStart")
            Button("search.code", systemImage: "barcode.viewfinder", action: scan)
                .labelStyle(.iconOnly)
                .foregroundStyle(Theme.accent)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .padding(.leading, 12)
        .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 12))
    }
}

struct NewPostRow: View {
    let folder: Folder
    @Environment(Session.self) private var session

    var body: some View {
        let day = folder.values["datum"]?.string.map { session.day($0) }
        FolderRow(folder: folder, detail: [folder.values["von"]?.string, day].compactMap { $0?.nilIfEmpty }.joined(separator: " · ").nilIfEmpty)
            .marked(session.marked.contains(folder.id))
    }
}

struct NewPostView: View {
    @Environment(Session.self) private var session

    var body: some View {
        List { ForEach(session.newPost) { NewPostRow(folder: $0) } }
            .navigationTitle("start.newPost")
            .refreshable { await session.refresh() }
    }
}

struct Arrival: Identifiable {
    let id = UUID()
    let outcome: Outbox.Outcome
    let subject: String
    let pages: Int?
    /// What became of the password of a protected PDF.
    var note: String?
    /// The letter in "New post", once it has arrived.
    var post: String?
}

/// "It is in New post" – or honestly "It is being sent" or "It is waiting".
struct ArrivalView: View {
    let arrival: Arrival
    let another: () -> Void
    let assign: (String) -> Void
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
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .font(.system(size: 56)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text(title).font(.title.bold()).multilineTextAlignment(.center)
            VStack(spacing: 4) {
                Text(verbatim: arrival.subject)
                if let pages = arrival.pages { Text("arrival.pages \(pages)") }
            }
            .foregroundStyle(.secondary)
            Group {
                switch arrival.outcome {
                case .arrived: EmptyView()
                case .sending: Text("arrival.sending.text")
                case .waiting: Text("arrival.waiting.text")
                }
                if let note = arrival.note { Text(verbatim: note) }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if case .arrived = arrival.outcome, let post = arrival.post {
                Button("post.assign") {
                    assign(post)
                    dismiss()
                }
                .buttonStyle(MainButtonStyle())
                .accessibilityIdentifier("assignNow")
                Button("action.done") { dismiss() }
            } else {
                Button("action.done") { dismiss() }.buttonStyle(MainButtonStyle())
            }
            Button("arrival.another") {
                another()
                dismiss()
            }
        }
        .padding(24)
        .presentationDetents([.medium, .large])
        // Glass would let the start screen shine through behind the words.
        .presentationBackground(Color(.systemBackground))
    }
}
