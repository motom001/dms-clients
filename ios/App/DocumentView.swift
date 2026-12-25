import AblagoCore
import PDFKit
import QuickLook
import SwiftUI

/// Ablago's document; since iOS 27 SwiftUI has a `Document` too.
typealias Document = AblagoCore.Document

/// A document over the whole screen, to read and to show at a counter: the screen stays on, two fingers zoom.
/// PDFs and pictures never touch the disk.
struct DocumentView: View {
    let document: Document
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var content: Content?
    @State private var problem: String?

    private enum Content {
        case pages(PDFDocument)
        case file(URL)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch content {
                case .pages(let pages): PagesView(document: pages).ignoresSafeArea(edges: .bottom)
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
            .navigationTitle(Text(verbatim: document.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.close") { dismiss() } }
            }
        }
        .task { await load() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            if case .file(let url) = content { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        }
    }

    private func load() async {
        guard content == nil else { return }
        do {
            let data = try await session.client.content(of: document.id)
            if let pages = PDFDocument(data: data) {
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

private struct PagesView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = document
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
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
