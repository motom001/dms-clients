import AblagoCore
import AVFoundation
import SwiftUI
import VisionKit

/// Reads the code on a type plate, a meter or a letter and says in which folder it is.
struct NumberScanner: View {
    let open: (FolderLink) -> Void
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var state = CameraModel.State.starting
    @State private var number: String?
    @State private var folders: [Folder] = []
    @State private var isSearching = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("action.cancel") { dismiss() }.frame(minHeight: 44)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            viewfinder.frame(maxWidth: .infinity, maxHeight: .infinity)
            answer
        }
        .background(.black)
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .task { await start() }
        .task(id: number) { await search() }
        .sensoryFeedback(.success, trigger: folders.first?.id) { _, id in id != nil }
    }

    @ViewBuilder private var viewfinder: some View {
        if state != .running {
            CameraProblem(state: state)
        } else if DataScannerViewController.isSupported {
            ScannerView { found in if found != number { number = found } }.ignoresSafeArea(edges: .horizontal)
        } else {
            Text("number.unsupported").foregroundStyle(.white).multilineTextAlignment(.center).padding(24)
        }
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let number {
                if let problem {
                    ProblemText(problem)
                } else if isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("number.searching \(number)")
                    }
                } else if folders.isEmpty {
                    Text("number.none \(number)")
                } else {
                    Text("number.found \(number)").font(.footnote).foregroundStyle(.secondary)
                    ForEach(folders.prefix(3)) { folder in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: folder.title).font(.headline)
                            Button("number.open") {
                                dismiss()
                                open(FolderLink(id: folder.id, title: folder.title))
                            }
                            .buttonStyle(MainButtonStyle())
                            .accessibilityIdentifier("openFound")
                        }
                    }
                }
            } else {
                Text("number.hint")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }

    private func start() async {
        #if DEBUG
        // The simulator has no camera: "-sample-number WV714" is what it sees.
        if let sample = UserDefaults.standard.string(forKey: "sample-number") {
            state = .running
            number = sample
            return
        }
        #endif
        guard Camera.isAvailable else {
            state = .notWorking
            return
        }
        state = await AVCaptureDevice.requestAccess(for: .video) ? .running : .notAllowed
    }

    private func search() async {
        guard let number else { return }
        isSearching = true
        defer { isSearching = false }
        problem = nil
        folders = []
        do {
            folders = try await session.client.search(number).folders
            let said = folders.first.map { String(localized: "number.found \(number)") + " " + $0.title } ?? String(localized: "number.none \(number)")
            AccessibilityNotification.Announcement(said).post()
        } catch is CancellationError {
        } catch {
            problem = errorText(error)
        }
    }
}

/// Barcodes count at once; printed text only when it is tapped, because a plate is full of it.
private struct ScannerView: UIViewControllerRepresentable {
    let found: (String) -> Void

    func makeCoordinator() -> Watcher { Watcher(found: found) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(), .text()], qualityLevel: .accurate, recognizesMultipleItems: true, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Watcher) { scanner.stopScanning() }

    final class Watcher: DataScannerViewControllerDelegate {
        let found: (String) -> Void
        init(found: @escaping (String) -> Void) { self.found = found }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in items { take(code.payloadStringValue) }
        }

        func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            switch item {
            case .barcode(let code): take(code.payloadStringValue)
            case .text(let text): take(Self.number(in: text.transcript))
            @unknown default: break
            }
        }

        private func take(_ text: String?) {
            if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { found(String(text.prefix(200))) }
        }

        /// "S/N WM-4471-2309" stands on the plate, "WM-4471-2309" in the folder: the word with the most digits counts.
        static func number(in text: String) -> String {
            let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
            func digits(_ word: String) -> Int { word.filter(\.isNumber).count }
            guard let best = words.max(by: { digits($0) < digits($1) }), digits(best) >= 3 else { return text }
            return best.trimmingCharacters(in: .punctuationCharacters)
        }
    }
}
