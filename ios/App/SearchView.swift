import AblagoCore
import SwiftUI

struct SearchView: View {
    @Binding var path: [FolderLink]
    @Environment(Session.self) private var session
    @State private var text = ""
    @State private var isTyping = false
    @State private var page: FolderPage?
    /// The words `page` belongs to.
    @State private var found = ""
    @State private var problem: String?
    @State private var scansCode = false

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if session.isOffline { Section { OfflineBadge() } footer: { Text("offline.search") }.listRowBackground(Color.clear) }
            if let problem { ProblemText(problem) }
            if words.isEmpty {
                recent
            } else if let page {
                results(page)
            }
        }
        .overlay {
            if words.isEmpty, session.recent.isEmpty {
                ContentUnavailableView("search.start", systemImage: "magnifyingglass", description: Text("search.start.text"))
            } else if !words.isEmpty, let page, page.folders.isEmpty, problem == nil {
                ContentUnavailableView("search.none", systemImage: "magnifyingglass", description: Text("search.none.text"))
            }
        }
        .navigationTitle("tab.search")
        .searchable(text: $text, isPresented: $isTyping, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("search.prompt"))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .toolbar { Button("search.code", systemImage: "barcode.viewfinder") { scansCode = true } }
        .fullScreenCover(isPresented: $scansCode) { NumberScanner { path.append($0) } }
        .onChange(of: session.wantsToSearch, initial: true) { _, wants in
            guard wants else { return }
            session.wantsToSearch = false
            path = []
            isTyping = true
        }
        .task(id: words) { await search() }
        .task { await session.loadRecent() }
    }

    @ViewBuilder private var recent: some View {
        if !session.recent.isEmpty {
            Section("search.recent") {
                ForEach(session.recent, id: \.id) { link in
                    NavigationLink(value: link) {
                        Label { Text(verbatim: link.title) } icon: { Image(systemName: "folder").foregroundStyle(Theme.accent) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func results(_ page: FolderPage) -> some View {
        let folders = page.hits(found), documents = page.documentHits
        if !folders.isEmpty {
            Section("search.folders") { ForEach(folders) { FolderRow(folder: $0, detail: detail($0)) } }
        }
        if !documents.isEmpty {
            Section("search.documents") { ForEach(documents, id: \.folder.id) { DocumentHit(folder: $0.folder, excerpt: $0.excerpt) } }
        }
        if page.total > page.folders.count { Text("search.more \(page.total)").font(.footnote).foregroundStyle(.secondary) }
    }

    /// The type, and the value that was found: "Device · Serial number: WV714".
    private func detail(_ folder: Folder) -> String {
        let name = session.typeName(folder)
        guard let type = session.types[folder.typeId], !folder.title.localizedStandardContains(found) else { return name }
        let line = session.text.lines(type, folder.values, [:]).first { $0.text.localizedStandardContains(found) }
        return [name, line.map { "\($0.label): \($0.text)" }].compactMap { $0?.nilIfEmpty }.joined(separator: " · ")
    }

    private func search() async {
        guard !words.isEmpty else {
            page = nil
            problem = nil
            return
        }
        do {
            // Not after every letter.
            try await Task.sleep(for: .milliseconds(350))
            let asked = words
            page = try await session.search(asked)
            found = asked
            problem = nil
        } catch is CancellationError {
        } catch {
            problem = errorText(error)
        }
    }
}

/// A document that holds the words, with the place in its text.
private struct DocumentHit: View {
    let folder: Folder
    let excerpt: FolderPage.Excerpt

    var body: some View {
        NavigationLink(value: FolderLink(id: folder.id, title: folder.title, document: excerpt.document)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: excerpt.document ?? "")
                    Text("search.in \(folder.title)").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    if excerpt.text?.isEmpty == false { quote.font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
                }
            } icon: {
                Image(systemName: "doc.text").foregroundStyle(Theme.accent)
            }
        }
    }

    private var quote: Text {
        excerpt.parts.reduce(Text(verbatim: "")) { text, part in
            let piece = Text(verbatim: part.text)
            return text + (part.isHit ? piece.bold().foregroundColor(.primary) : piece)
        }
    }
}

struct FavouritesView: View {
    @Environment(Session.self) private var session

    var body: some View {
        List {
            LibraryName()
            ProblemSection()
            Section { ForEach(session.favourites) { FolderRow(folder: $0) } } footer: {
                if session.isOffline { Text("offline.others") }
            }
            if !session.isOffline { Section { OfflineSwitch() } }
        }
        .overlay {
            if session.hasLoaded, session.favourites.isEmpty {
                ContentUnavailableView("favourites.none", systemImage: "star", description: Text("favourites.none.text"))
            }
        }
        .navigationTitle("tab.favourites")
        .refreshable { await session.refresh() }
    }
}
