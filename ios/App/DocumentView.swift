import AblagoCore
import PDFKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Ablago's document; since iOS 27 SwiftUI has a `Document` too.
typealias Document = AblagoCore.Document

/// A document over the whole screen, to read. "Show" is for a counter: black around it, bright, and the screen stays on.
/// PDFs and pictures touch the disk only to be shared.
struct DocumentView: View {
    let document: Document
    let folder: String
    /// Opened with "Show": closing it leads straight back.
    let showsAtOnce: Bool
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var content: Content?
    @State private var data = Data()
    @State private var problem: String?
    @State private var isShowing: Bool
    @State private var page = 1
    @State private var showsHint = true
    @State private var showsDetails = false
    @State private var shared: SharedFile?
    /// The brightness from before, to give back.
    @State private var brightness: CGFloat?

    init(document: Document, folder: String, showsAtOnce: Bool) {
        self.document = document
        self.folder = folder
        self.showsAtOnce = showsAtOnce
        _isShowing = State(initialValue: showsAtOnce)
    }

    private enum Content {
        case pages(PDFDocument)
        case locked(ProtectedPDF)
        case file(URL)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch content {
                case .pages(let pages):
                    PagesView(document: pages, isShowing: isShowing) { page = $0 }.id(isShowing).ignoresSafeArea(edges: .bottom)
                case .locked(let pdf): lock(pdf)
                case .file(let url): FilePreview(url: url).ignoresSafeArea(edges: .bottom)
                case nil:
                    if let problem {
                        ContentUnavailableView {
                            Label("document.problem", systemImage: "doc.questionmark")
                        } description: {
                            Text(verbatim: problem)
                        }
                    } else {
                        ProgressView("state.loading")
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isShowing && isReadable ? Color.black : Color(uiColor: .systemGroupedBackground))
            .overlay(alignment: .bottom) { if isShowing, showsHint, isReadable { hint } }
            .navigationTitle(Text(verbatim: document.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { bars }
            .toolbar(isShowing ? .hidden : .visible, for: .bottomBar)
            .toolbarBackground(isShowing ? Color.black : Color(uiColor: .systemBackground), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .environment(\.colorScheme, isShowing ? .dark : scheme)
        .statusBarHidden(isShowing)
        .sheet(isPresented: $showsDetails) { details }
        .sheet(item: $shared, onDismiss: { removeTemporary() }) { ShareSheet(url: $0.url) }
        .task { await load() }
        .task(id: isShowing) {
            guard isShowing else { return }
            showsHint = true
            try? await Task.sleep(for: .seconds(4))
            withAnimation { showsHint = false }
        }
        .onChange(of: isShowing, initial: true) { light() }
        .onChange(of: phase) { light() }
        .onChange(of: isReadable) { light() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            dim()
            removeTemporary()
            if case .file(let url) = content { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        }
    }

    @Environment(\.colorScheme) private var scheme

    @ToolbarContentBuilder private var bars: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if isShowing {
                Button("action.done") { if showsAtOnce { dismiss() } else { isShowing = false } }
            } else {
                Button("action.close") { dismiss() }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if case .pages(let pages) = content, pages.pageCount > 1 {
                Text(verbatim: "\(page) / \(pages.pageCount)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text(verbatim: "\(String(localized: "document.details.pages")): \(page) / \(pages.pageCount)"))
            }
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button { share() } label: { BarLabel("document.share", "square.and.arrow.up") }.disabled(content == nil || session.isOffline)
            Spacer()
            Button { isShowing = true } label: { BarLabel("document.show", "iphone") }.disabled(!isReadable)
            Spacer()
            Button { showsDetails = true } label: { BarLabel("document.details", "info.circle") }
        }
    }

    private var hint: some View {
        Label("document.show.hint", systemImage: "sun.max")
            .font(.subheadline)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.black.opacity(0.7), in: .capsule)
            .foregroundStyle(.white)
            .padding(.bottom, 32)
            .transition(.opacity)
            .allowsHitTesting(false)
    }

    private var details: some View {
        NavigationStack {
            List {
                LabeledContent("document.details.name") { Text(verbatim: document.name) }
                LabeledContent("document.details.folder") { Text(verbatim: folder) }
                LabeledContent("document.details.kind") {
                    Text(verbatim: UTType(mimeType: document.mime)?.localizedDescription ?? document.mime)
                }
                if let pages = document.pages, pages > 0 { LabeledContent("document.details.pages") { Text(verbatim: pages.formatted()) } }
                if document.size > 0 {
                    LabeledContent("document.details.size") { Text(verbatim: Int64(document.size).formatted(.byteCount(style: .file))) }
                }
            }
            .navigationTitle("document.details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("action.done") { showsDetails = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    /// There is something to look at.
    private var isReadable: Bool {
        switch content {
        case .pages, .file: true
        case .locked, nil: false
        }
    }

    private func lock(_ pdf: ProtectedPDF) -> some View {
        Form {
            PasswordForm(pdf: pdf, mayBeEmpty: false)
            Button("password.open") { open(pdf) }
                .buttonStyle(MainButtonStyle())
                .disabled(!pdf.isRight)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("openProtected")
        }
        .environment(\.colorScheme, scheme)
    }

    /// Readable at once; Ablago gets the password too, so that it can read and find the document from now on.
    private func open(_ pdf: ProtectedPDF) {
        guard let pages = pdf.open() else { return }
        content = .pages(pages)
        guard !session.isOffline else { return }
        let answer = pdf.answer
        Task {
            do {
                session.say(passwordOutcome(try await session.client.open(document: document.id, with: answer), answer))
            } catch {
                session.say(errorText(error))
            }
        }
    }

    /// Bright only while it is held up, and never left behind when the app is left.
    private func light() {
        guard isShowing, isReadable, phase == .active else { return dim() }
        guard brightness == nil else { return }
        brightness = UIScreen.main.brightness
        UIScreen.main.brightness = 1
    }

    private func dim() {
        if let before = brightness { UIScreen.main.brightness = before }
        brightness = nil
    }

    private func share() {
        do { shared = SharedFile(url: try temporary(data)) } catch { problem = errorText(error) }
    }

    private func removeTemporary() {
        if let shared { try? FileManager.default.removeItem(at: shared.url.deletingLastPathComponent()) }
        shared = nil
    }

    private func load() async {
        guard content == nil else { return }
        do {
            var isOpen = document.hasOpenVersion
            // Perhaps Ablago knows the password by now.
            if document.isLocked, !session.isOffline {
                isOpen = (try? await session.client.open(document: document.id, with: .remembered))?.isOpen ?? false
            }
            let data = try await session.reader.content(of: document.id, opened: isOpen)
            self.data = data
            if let locked = ProtectedPDF(data, name: document.name) {
                content = .locked(locked)
            } else if let pages = PDFDocument(data: data) {
                content = .pages(pages)
            } else if let image = UIImage(data: data), let page = PDFPage(image: image) {
                let pages = PDFDocument()
                pages.insert(page, at: 0)
                content = .pages(pages)
            } else {
                content = .file(try temporary(data))
            }
        } catch is CancellationError {
        } catch {
            problem = errorText(error)
        }
    }

    /// Word, Excel and others: iOS shows them only from a file. It is deleted when the page closes.
    private func temporary(_ data: Data) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = document.name.replacingOccurrences(of: "/", with: "-")
        let url = folder.appending(path: name.isEmpty || name.hasPrefix(".") ? "Dokument" : name)
        try data.write(to: url, options: .completeFileProtection)
        return url
    }
}

/// What iOS passes on; lies on the disk only while the sheet is open.
private struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct BarLabel: View {
    let title: LocalizedStringKey
    let symbol: String

    init(_ title: LocalizedStringKey, _ symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
            Text(title).font(.caption2)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct PagesView: UIViewRepresentable {
    let document: PDFDocument
    let isShowing: Bool
    let turned: (Int) -> Void

    func makeCoordinator() -> Watcher { Watcher(turned: turned) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = isShowing ? .black : .systemGroupedBackground
        view.document = document
        context.coordinator.watch(view)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}

    final class Watcher: NSObject {
        private let turned: (Int) -> Void
        init(turned: @escaping (Int) -> Void) { self.turned = turned }

        func watch(_ view: PDFView) {
            NotificationCenter.default.addObserver(self, selector: #selector(hasTurned), name: .PDFViewPageChanged, object: view)
        }

        @objc private func hasTurned(_ notification: Notification) {
            guard let view = notification.object as? PDFView, let page = view.currentPage, let index = view.document?.index(for: page) else { return }
            turned(index + 1)
        }
    }
}

private struct FilePreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Source { Source(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Source: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { url as NSURL }
    }
}
