import AblagoCore
import SwiftUI

/// A folder: what is to do first, then the values, then the documents.
struct FolderView: View {
    let link: FolderLink
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var details: FolderDetails?
    @State private var notes: [Note] = []
    @State private var problem: String?
    @State private var shown: ShownDocument?
    @State private var hasOpened = false
    /// Types of linked folders the person opened or closed; until then short lists are open.
    @State private var unfolded: [String: Bool] = [:]

    var body: some View {
        Group {
            if session.isOffline, !session.offline.isUnlocked { OfflineLock() } else { content }
        }
        .navigationTitle(Text(verbatim: details?.folder.title ?? link.title))
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $shown) {
            DocumentView(document: $0.document, folder: details?.folder.title ?? link.title, showsAtOnce: $0.isForShowing)
        }
    }

    private var content: some View {
        List {
            if session.isOffline { OfflineBadge().listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            if let problem { ProblemText(problem) }
            if let details {
                if isNew(details.folder) { PostSorting(post: details.folder, documents: details.documents) { dismiss() } }
                ForEach(details.tasks.filter(isMine)) { TaskCard(task: $0) { Task { await load() } } }
                ForEach(withOthers) { WithOthersCard(task: $0) }
                values(details)
                documents(details)
                linked(details)
                NotesSection(notes: notes)
            } else if problem == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .toolbar {
            if let details, !session.isOffline {
                Button(details.favourite ? "folder.unstar" : "folder.star", systemImage: details.favourite ? "star.fill" : "star") {
                    toggleFavourite(details)
                }
            }
        }
        .task(id: session.isOffline) { await load() }
        .refreshable { await load() }
    }

    /// A letter nobody has assigned yet.
    private func isNew(_ folder: Folder) -> Bool {
        session.isPost(folder) && session.newPost.contains { $0.id == folder.id }
    }

    private func isMine(_ task: AblagoTask) -> Bool {
        // Tasks without a recipient belong to a role or to whoever manages Ablago; "To do" lists them only for those.
        task.done == nil && !session.completed.contains(task.id)
            && (task.recipientId == session.me?.user.id || session.tasks.contains { $0.id == task.id })
    }

    /// Handed over or assigned by this person, and not done yet.
    private var withOthers: [AblagoTask] { session.tasksWithOthers.filter { $0.folderId == link.id && $0.done == nil } }

    @ViewBuilder private func values(_ details: FolderDetails) -> some View {
        if let type = session.types[details.folder.typeId] {
            let lines = session.text.lines(type, details.folder.values, details.references)
            Section {
                ForEach(lines) { line in
                    if line.links.isEmpty {
                        FieldLine(label: line.label) { Text(verbatim: line.text).textSelection(.enabled) }
                            .accessibilityElement(children: .combine)
                    } else {
                        ForEach(line.links, id: \.id) { target in
                            NavigationLink(value: FolderLink(id: target.id, title: target.title)) {
                                FieldLine(label: line.label) {
                                    Label { Text(verbatim: target.title) } icon: { Image(systemName: "folder").imageScale(.small) }
                                        .labelStyle(.titleAndIcon)
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                }
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: type.name(in: session.text.language))
                    Text(verbatim: details.folder.title).font(.title2.bold()).foregroundStyle(Color.primary)
                }
                .textCase(nil)
                .padding(.bottom, 6)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private func documents(_ details: FolderDetails) -> some View {
        Section {
            ForEach(details.documents) { document in
                HStack(spacing: 8) {
                    Button { shown = ShownDocument(document: document, isForShowing: false) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: document.name).foregroundStyle(Color.primary)
                                if let pages = document.pages, pages > 0 {
                                    Text("arrival.pages \(pages)").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: document.enclosureOf == nil ? "doc.text" : "paperclip").foregroundStyle(Theme.accent)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("folder.show"))
                    Button("document.show") { shown = ShownDocument(document: document, isForShowing: true) }
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(Theme.accentSoft, in: .capsule)
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("document.show.said \(document.name)"))
                        .accessibilityIdentifier("show")
                }
            }
            if details.documents.isEmpty { Text("folder.documents.none").foregroundStyle(.secondary) }
        } header: {
            HStack {
                Text("folder.documents")
                Spacer()
                if !details.documents.isEmpty { Text(verbatim: details.documents.count.formatted()) }
            }
        }
    }

    /// What links to this folder. From a vehicle to its invoices, and on from there.
    @ViewBuilder private func linked(_ details: FolderDetails) -> some View {
        let groups = details.linked(session.types, language: session.text.language)
        if !groups.isEmpty {
            Section("folder.linked") {
                ForEach(groups) { group in
                    DisclosureGroup(isExpanded: isUnfolded(group)) {
                        ForEach(group.folders) { folder in
                            NavigationLink(value: FolderLink(id: folder.id, title: folder.title)) { Text(verbatim: folder.title) }
                        }
                    } label: {
                        HStack {
                            Text(verbatim: group.name)
                            Spacer()
                            Text(verbatim: group.folders.count.formatted()).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func isUnfolded(_ group: LinkedFolders) -> Binding<Bool> {
        Binding(get: { unfolded[group.id] ?? (group.folders.count <= 5) }, set: { unfolded[group.id] = $0 })
    }

    private func load() async {
        do {
            let details = try await session.reader.folder(link.id)
            self.details = details
            problem = nil
            session.lookedAt(details.folder)
            if !hasOpened, let name = link.document, let document = details.documents.first(where: { $0.name == name }) {
                shown = ShownDocument(document: document, isForShowing: false)
            }
            hasOpened = true
            // The folder is worth showing without its notes.
            if let notes = try? await session.reader.notes(ofFolder: link.id) { self.notes = notes }
        } catch is CancellationError {
        } catch {
            guard details == nil || !session.isOffline else { return }
            problem = session.isOffline ? String(localized: "offline.notThere") : errorText(error)
        }
    }

    private func toggleFavourite(_ details: FolderDetails) {
        Task {
            do {
                try await session.setFavourite(!details.favourite, details.folder)
                self.details?.favourite = !details.favourite
            } catch { problem = errorText(error) }
        }
    }
}

/// A document on the screen; `isForShowing`: held up at a counter right away.
struct ShownDocument: Identifiable {
    let document: Document
    let isForShowing: Bool
    var id: String { document.id }
}

/// Label on the left, value on the right; below each other when there is not enough room.
private struct FieldLine<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(verbatim: label).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                value.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: label).font(.footnote).foregroundStyle(.secondary)
                value
            }
        }
    }
}
