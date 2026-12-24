import AblagoCore
import SwiftUI

/// A letter that is being photographed.
nonisolated struct Scan: Codable, Identifiable, Sendable {
    nonisolated struct Page: Codable, Identifiable, Sendable {
        let id: UUID
        /// nil: no page found in the photo.
        var corners: PageCorners?
        /// The person wants the whole photo.
        var isWhole = false
        /// Quarter turns clockwise.
        var turns = 0
        /// The light as it was. Set by the app when evening it out did not help, or by the person.
        var isPlain = false
        var hasBright = false
        var isReady = false
    }

    let id: UUID
    let created: Date
    var pages: [Page] = []
    /// The person pressed "Done": it goes out as soon as every page is ready.
    var isFinished = false
}

/// Letters between camera and outbox. The photos lie encrypted by iOS in the app's folder from the first moment, and the
/// pages are made ready while the person photographs the next one. Whoever leaves the app loses nothing: unfinished
/// letters can be continued, finished ones go out the next time.
@Observable
final class ScanDesk {
    private(set) var scans: [Scan] = []
    private let folder: URL
    private var work: Task<Void, Never>?

    init(isDemo: Bool) {
        if isDemo {
            folder = URL.temporaryDirectory.appending(path: "Scans", directoryHint: .isDirectory)
            try? FileManager.default.removeItem(at: folder)
        } else {
            folder = URL.applicationSupportDirectory.appending(path: "Scans", directoryHint: .isDirectory)
            restore()
        }
    }

    var unfinished: [Scan] { scans.filter { !$0.isFinished } }
    var finished: [Scan] { scans.filter(\.isFinished) }
    func scan(_ id: UUID) -> Scan? { scans.first { $0.id == id } }

    func begin() -> UUID {
        let scan = Scan(id: UUID(), created: .now)
        scans.append(scan)
        return scan.id
    }

    func add(_ choice: PageWorkshop.Choice, to id: UUID) throws {
        let page = Scan.Page(id: UUID(), corners: choice.corners)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try write(choice.photo, page.id, .photo)
        change(id) { $0.pages.append(page) }
        workOn()
    }

    func update(_ page: UUID, in id: UUID, _ body: (inout Scan.Page) -> Void) {
        change(id) { scan in
            guard let index = scan.pages.firstIndex(where: { $0.id == page }) else { return }
            body(&scan.pages[index])
        }
        workOn()
    }

    func removePage(_ page: UUID, from id: UUID) {
        change(id) { $0.pages.removeAll { $0.id == page } }
        Kind.allCases.forEach { try? FileManager.default.removeItem(at: url(page, $0)) }
    }

    func remove(_ id: UUID) {
        scan(id)?.pages.forEach { removePage($0.id, from: id) }
        scans.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: noteURL(id))
    }

    func removeAll() { scans.map(\.id).forEach(remove) }

    func finish(_ id: UUID) { change(id) { $0.isFinished = true } }

    /// The page as it would go out; nil until it is ready.
    func picture(_ page: Scan.Page) -> Data? {
        guard page.isReady else { return nil }
        return (try? Data(contentsOf: url(page.id, page.hasBright && !page.isPlain ? .bright : .plain)))
            ?? (try? Data(contentsOf: url(page.id, .photo)))
    }

    /// The finished letter as a PDF, as soon as all its pages are ready.
    func document(_ id: UUID) async throws -> Data {
        // Leaving the app right after "Done" should not stop it.
        let time = BackgroundTime()
        defer { time.end() }
        while scan(id)?.pages.contains(where: { !$0.isReady }) == true {
            workOn()
            await work?.value
        }
        return try await PDFMaker.document(from: (scan(id)?.pages ?? []).compactMap(picture))
    }

    // MARK: Making pages ready

    private func workOn() {
        guard work == nil else { return }
        work = Task {
            while let (scan, page) = nextPage() { await develop(page, of: scan) }
            work = nil
        }
    }

    private func nextPage() -> (UUID, Scan.Page)? {
        for scan in scans { if let page = scan.pages.first(where: { !$0.isReady }) { return (scan.id, page) } }
        return nil
    }

    private func develop(_ page: Scan.Page, of scan: UUID) async {
        var pages: PageWorkshop.Pages?
        if let photo = try? Data(contentsOf: url(page.id, .photo)) {
            pages = await PageWorkshop.shared.develop(photo, corners: page.isWhole ? nil : page.corners, turns: page.turns)
        }
        // Deleted or turned again in the meantime?
        guard let now = self.scan(scan)?.pages.first(where: { $0.id == page.id }), now.turns == page.turns, now.isWhole == page.isWhole
        else { return }
        if let pages {
            try? write(pages.plain, page.id, .plain)
            if let bright = pages.bright { try? write(bright, page.id, .bright) }
        }
        change(scan) { scan in
            guard let index = scan.pages.firstIndex(where: { $0.id == page.id }) else { return }
            scan.pages[index].hasBright = pages?.bright != nil
            scan.pages[index].isReady = true
        }
    }

    // MARK: On disk

    private enum Kind: String, CaseIterable { case photo, plain, bright }

    private func url(_ page: UUID, _ kind: Kind) -> URL { folder.appending(path: "\(page.uuidString)-\(kind.rawValue).jpg") }
    private func noteURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

    private func write(_ data: Data, _ page: UUID, _ kind: Kind) throws {
        try data.write(to: url(page, kind), options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private func change(_ id: UUID, _ body: (inout Scan) -> Void) {
        guard let index = scans.firstIndex(where: { $0.id == id }) else { return }
        body(&scans[index])
        try? JSONEncoder().encode(scans[index]).write(to: noteURL(id), options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private func restore() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        scans = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Scan.self, from: Data(contentsOf: $0)) }
            .filter { !$0.pages.isEmpty }
            .sorted { $0.created < $1.created }
        // Photos nobody knows any more, for example after a crash between two steps.
        let known = Set(scans.flatMap { [$0.id.uuidString] + $0.pages.map(\.id.uuidString) })
        for file in files where !known.contains(String(file.lastPathComponent.prefix(36))) { try? FileManager.default.removeItem(at: file) }
        if !scans.isEmpty { workOn() }
    }
}

/// Asks iOS for some more seconds after the app was left. iOS ends an app that does not give them back in time.
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() } }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
