import AblagoCore
import SwiftUI

struct SearchView: View {
    @Environment(Session.self) private var session
    @State private var text = ""
    @State private var page: FolderPage?
    @State private var problem: String?

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if let problem { ProblemText(problem) }
            if let page, !words.isEmpty {
                ForEach(page.folders) { folder in
                    FolderRow(folder: folder, detail: detail(folder, page))
                }
                if page.total > page.folders.count { Text("search.more \(page.total)").font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .overlay {
            if words.isEmpty {
                ContentUnavailableView("search.start", systemImage: "magnifyingglass", description: Text("search.start.text"))
            } else if let page, page.folders.isEmpty, problem == nil {
                ContentUnavailableView("search.none", systemImage: "magnifyingglass", description: Text("search.none.text"))
            }
        }
        .navigationTitle("tab.search")
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("search.prompt"))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .task(id: words) { await search() }
    }

    private func detail(_ folder: Folder, _ page: FolderPage) -> String {
        [session.typeName(folder), page.excerpts?[folder.id]?.plain ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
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
            page = try await session.client.search(words)
            problem = nil
        } catch is CancellationError {
        } catch {
            problem = errorText(error)
        }
    }
}

struct FavouritesView: View {
    @Environment(Session.self) private var session

    var body: some View {
        List {
            ProblemSection()
            ForEach(session.favourites) { FolderRow(folder: $0) }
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

struct TasksView: View {
    @Environment(Session.self) private var session

    var body: some View {
        List {
            ProblemSection()
            ForEach(session.tasks) { task in
                TaskRow(task: task).swipeActions {
                    if task.canComplete { Button("task.done") { session.complete(task) }.tint(Theme.accent) }
                }
            }
        }
        .overlay {
            if session.hasLoaded, session.tasks.isEmpty {
                ContentUnavailableView("tasks.none", systemImage: "checkmark.circle", description: Text("tasks.none.text"))
            }
        }
        .navigationTitle("tab.tasks")
        .refreshable { await session.refresh() }
    }
}
