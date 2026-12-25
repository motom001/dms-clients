import AblagoCore
import SwiftUI

/// The four places at the bottom, as in the click draft: Start, Search, To do, Favourites.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var session = session
        TabView(selection: $session.tab) {
            Place(tab: .start) { StartView(path: $0) }.tabItem { Label("tab.start", systemImage: "house") }.tag(MainTab.start)
            Place(tab: .search) { SearchView(path: $0) }.tabItem { Label("tab.search", systemImage: "magnifyingglass") }.tag(MainTab.search)
            Place(tab: .tasks) { _ in TasksView() }.tabItem { Label("tab.tasks", systemImage: "checklist") }.badge(session.tasks.count).tag(MainTab.tasks)
            Place(tab: .favourites) { _ in FavouritesView() }.tabItem { Label("tab.favourites", systemImage: "star") }.tag(MainTab.favourites)
        }
        .task(id: phase == .active) {
            guard phase == .active else { return }
            await session.refresh()
            await model.refreshOthers()
        }
        .onChange(of: phase) { _, phase in if phase == .background { Task { await session.finishAll() } } }
        // Once, not in each of the four places that show the bar.
        .onChange(of: session.undoable) { _, task in
            if let task { AccessibilityNotification.Announcement(String(localized: "task.doneNow.said \(task.text)")).post() }
        }
    }
}

enum MainTab { case start, search, tasks, favourites }

/// A place with its own way back.
private struct Place<Content: View>: View {
    let tab: MainTab
    @ViewBuilder let content: (Binding<[FolderLink]>) -> Content
    @State private var path: [FolderLink] = []
    @Environment(Session.self) private var session

    var body: some View {
        NavigationStack(path: $path) {
            content($path).navigationDestination(for: FolderLink.self) { FolderView(link: $0) }
        }
        .safeAreaInset(edge: .bottom) { UndoBar() }
        // A reminder was tapped: its folder opens here, on top of "To do".
        .task(id: session.opening) {
            guard tab == .tasks, let link = session.opening else { return }
            session.opening = nil
            path = [link]
        }
    }
}

/// "Done" can be taken back for a few seconds, instead of a question before every tick.
private struct UndoBar: View {
    @Environment(Session.self) private var session

    var body: some View {
        ZStack {
            if let task = session.undoable {
                HStack(spacing: 12) {
                    Label {
                        Text("task.doneNow \(task.text)").lineLimit(2)
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                    }
                    .font(.subheadline)
                    Spacer(minLength: 8)
                    Button("task.undo") { session.undo() }
                        .font(.subheadline.bold())
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("undo")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: .rect(cornerRadius: 14))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let notice = session.notice {
                Label {
                    Text(verbatim: notice).lineLimit(3)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: .rect(cornerRadius: 14))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.default, value: session.undoable?.id)
        .animation(.default, value: session.notice)
    }
}

struct FolderLink: Hashable {
    let id: String
    let title: String
    /// Opens this document right away: found through a word in it.
    var document: String?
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

/// Says why a list may be out of date, and leads back in when the iPhone was disconnected.
struct ProblemSection: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var model

    var body: some View {
        if session.isOffline {
            Section { OfflineBadge() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        } else if let problem = session.problem {
            Section {
                ProblemText(errorText(problem))
                if session.isDisconnected {
                    Button("start.reconnect") { model.isAdding = true }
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
