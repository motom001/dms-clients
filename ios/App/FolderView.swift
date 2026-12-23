import AblagoCore
import SwiftUI

/// A folder: what is to do first, then the values, then the documents.
struct FolderView: View {
    let link: FolderLink
    @Environment(Session.self) private var session
    @State private var details: FolderDetails?
    @State private var problem: String?
    @State private var asked: AblagoTask?
    @State private var shown: Document?

    var body: some View {
        List {
            if let problem { ProblemText(problem) }
            if let details {
                ForEach(details.tasks.filter(isMine)) { taskCard($0) }
                values(details)
                documents(details)
            } else if problem == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .navigationTitle(Text(verbatim: details?.folder.title ?? link.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let details {
                Button(details.favourite ? "folder.unstar" : "folder.star", systemImage: details.favourite ? "star.fill" : "star") {
                    toggleFavourite(details)
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .completeDialog($asked, action: complete)
        .fullScreenCover(item: $shown) { DocumentView(document: $0) }
    }

    private func isMine(_ task: AblagoTask) -> Bool {
        // Tasks without a recipient belong to a role or to whoever manages Ablago; "To do" lists them only for those.
        task.done == nil && (task.recipientId == session.me?.user.id || session.tasks.contains { $0.id == task.id })
    }

    private func taskCard(_ task: AblagoTask) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("task.yours").font(.footnote.bold()).foregroundStyle(Theme.taskText)
                Text(verbatim: task.text).font(.headline)
                if let due = session.due(task) { Text(verbatim: due).font(.subheadline).foregroundStyle(.secondary) }
                if task.canComplete { Button("task.done") { asked = task }.buttonStyle(MainButtonStyle()).padding(.top, 4) }
            }
            .padding(.vertical, 4)
            .listRowBackground(Theme.taskGround)
        }
    }

    @ViewBuilder private func values(_ details: FolderDetails) -> some View {
        if let type = session.types[details.folder.typeId] {
            let lines = session.text.lines(type, details.folder.values, details.references)
            Section {
                ForEach(lines) { line in
                    if line.links.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: line.label).font(.footnote).foregroundStyle(.secondary)
                            Text(verbatim: line.text).textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        ForEach(line.links, id: \.id) { target in
                            NavigationLink(value: FolderLink(id: target.id, title: target.title)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: line.label).font(.footnote).foregroundStyle(.secondary)
                                    Text(verbatim: target.title).foregroundStyle(Theme.accent)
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
        Section("folder.documents") {
            ForEach(details.documents) { document in
                Button { shown = document } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: document.name).foregroundStyle(Color.primary)
                            if let pages = document.pages, pages > 0 {
                                Text("arrival.pages \(pages)").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: document.enclosureOf == nil ? "doc.text" : "paperclip")
                    }
                }
                .accessibilityHint(Text("folder.show"))
            }
            if details.documents.isEmpty { Text("folder.documents.none").foregroundStyle(.secondary) }
        }
    }

    private func load() async {
        do {
            details = try await session.client.folder(link.id)
            problem = nil
        } catch is CancellationError {
        } catch {
            problem = errorText(error)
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

    private func complete(_ task: AblagoTask) async {
        do {
            try await session.complete(task)
            details?.tasks.removeAll { $0.id == task.id }
        } catch { problem = errorText(error) }
    }
}
