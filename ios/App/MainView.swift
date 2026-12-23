import AblagoCore
import SwiftUI

/// The four places at the bottom, as in the click draft: Start, Search, To do, Favourites.
struct MainView: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView {
            Place { StartView() }.tabItem { Label("tab.start", systemImage: "house") }
            Place { SearchView() }.tabItem { Label("tab.search", systemImage: "magnifyingglass") }
            Place { TasksView() }.tabItem { Label("tab.tasks", systemImage: "checklist") }.badge(session.tasks.count)
            Place { FavouritesView() }.tabItem { Label("tab.favourites", systemImage: "star") }
        }
        .task(id: phase == .active) { if phase == .active { await session.refresh() } }
    }
}

/// A place with its own way back.
private struct Place<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            content.navigationDestination(for: FolderLink.self) { FolderView(link: $0) }
        }
    }
}

struct FolderLink: Hashable {
    let id: String
    let title: String
}

/// One folder or post in a list.
struct FolderRow: View {
    let folder: Folder
    var detail: String?
    @Environment(Session.self) private var session

    var body: some View {
        NavigationLink(value: FolderLink(id: folder.id, title: folder.title)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: folder.title)
                    if let detail = detail ?? session.typeName(folder).nilIfEmpty {
                        Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            } icon: {
                Image(systemName: session.isPost(folder) ? "tray" : "folder").foregroundStyle(Theme.accent)
            }
        }
    }
}

struct TaskRow: View {
    let task: AblagoTask
    @Environment(Session.self) private var session

    var body: some View {
        NavigationLink(value: FolderLink(id: task.folderId, title: task.folderTitle ?? "")) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: task.text)
                Text(verbatim: [task.folderTitle, session.due(task)].compactMap { $0?.nilIfEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// Says why a list may be out of date, and leads back in when the iPhone was disconnected.
struct ProblemSection: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var model

    var body: some View {
        if let problem = session.problem {
            Section {
                ProblemText(errorText(problem))
                if session.isDisconnected {
                    Button("start.reconnect") { model.disconnect() }
                } else {
                    Button("action.retry") { Task { await session.refresh() } }
                }
            }
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
