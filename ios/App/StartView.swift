import AblagoCore
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct StartView: View {
    @Environment(Session.self) private var session
    @State private var showsScanner = false
    @State private var showsFiles = false
    @State private var showsSettings = false
    @State private var arrival: Arrival?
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
            if !session.outbox.waiting.isEmpty { waiting }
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
        .fullScreenCover(isPresented: $showsScanner) {
            Scanner { pages in
                showsScanner = false
                if !pages.isEmpty { deliver(pages) }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.pdf, .image, .data], onCompletion: importFile)
    }

    private var waiting: some View {
        Section("start.waiting") {
            ForEach(session.outbox.waiting) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.delivery.subject ?? item.delivery.name)
                    Text(verbatim: item.problem.map(errorText) ?? String(localized: "start.waiting.text"))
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
        if VNDocumentCameraViewController.isSupported { showsScanner = true } else { showsFiles = true }
    }

    private func deliver(_ pages: [Data]) {
        let subject = String(localized: "scan.subject \(Date.now.formatted(date: .numeric, time: .shortened))")
        let delivery = Delivery(name: "Scan.pdf", mime: "application/pdf", subject: subject, channel: "Scan")
        send(delivery, pages: pages.count) { try await PDFMaker.document(from: pages) }
    }

    private func importFile(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        let delivery = Delivery(
            name: url.lastPathComponent, mime: type.preferredMIMEType ?? "application/octet-stream",
            subject: url.deletingPathExtension().lastPathComponent, channel: "Hochgeladen")
        send(delivery, pages: nil) {
            guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
            defer { url.stopAccessingSecurityScopedResource() }
            return try Data(contentsOf: url)
        }
    }

    private func send(_ delivery: Delivery, pages: Int?, file: @escaping () async throws -> Data) {
        isPreparing = true
        problem = nil
        Task {
            defer { isPreparing = false }
            do {
                let post = try await session.outbox.deliver(try await file(), delivery)
                arrival = Arrival(postId: post, subject: delivery.subject ?? delivery.name, pages: pages)
                await session.refresh()
            } catch {
                problem = errorText(error)
            }
        }
    }
}

struct Arrival: Identifiable {
    let id = UUID()
    /// nil: still waiting for a connection.
    let postId: String?
    let subject: String
    let pages: Int?
}

/// "It is in New post" – or honestly "It is waiting".
private struct ArrivalView: View {
    let arrival: Arrival
    let another: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: arrival.postId == nil ? "clock.fill" : "checkmark.circle.fill")
                .font(.system(size: 64)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text(arrival.postId == nil ? "arrival.waiting" : "arrival.title").font(.title.bold()).multilineTextAlignment(.center)
            VStack(spacing: 4) {
                Text(verbatim: arrival.subject)
                if let pages = arrival.pages { Text("arrival.pages \(pages)") }
            }
            .foregroundStyle(.secondary)
            if arrival.postId == nil { Text("arrival.waiting.text").multilineTextAlignment(.center) }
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
