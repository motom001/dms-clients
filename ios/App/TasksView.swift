import AblagoCore
import SwiftUI

/// "To do": the own deadlines and tasks, and below them what lies with others.
struct TasksView: View {
    @Environment(Session.self) private var session
    @State private var handsOver: AblagoTask?

    var body: some View {
        let dated = session.tasks.filter { $0.date != nil }, undated = session.tasks.filter { $0.date == nil }
        List {
            LibraryName()
            ProblemSection()
            NewPostSection()
            if !dated.isEmpty {
                Section {
                    ForEach(dated) { row($0) }
                } header: {
                    Text("tasks.deadlines")
                } footer: {
                    Text("tasks.swipe")
                }
            }
            if !undated.isEmpty { Section("tasks.others") { ForEach(undated) { row($0) } } }
            if !session.tasksWithOthers.isEmpty {
                Section {
                    ForEach(session.tasksWithOthers) { HandedOverRow(task: $0) }
                } header: {
                    withOthers
                }
            }
        }
        .overlay {
            if session.hasLoaded, session.tasks.isEmpty, session.tasksWithOthers.isEmpty, session.newPost.isEmpty {
                ContentUnavailableView("tasks.none", systemImage: "checkmark.circle", description: Text("tasks.none.text"))
            }
        }
        .navigationTitle("tab.tasks")
        .refreshable { await session.refresh() }
        .sheet(item: $handsOver) { HandOverView(task: $0) }
    }

    private var withOthers: Text {
        if let name = session.onlyHolder { Text("tasks.with \(name)") } else { Text("tasks.withOthers") }
    }

    private func row(_ task: AblagoTask) -> some View {
        TaskRow(task: task).swipeActions {
            if task.canComplete, !session.isOffline {
                Button("task.done") { session.complete(task) }.tint(Theme.accent)
                Button("handOver.button") { handsOver = task }.tint(.gray)
            }
        }
    }
}

struct TaskRow: View {
    let task: AblagoTask
    @Environment(Session.self) private var session

    var body: some View {
        NavigationLink(value: FolderLink(id: task.folderId, title: task.folderTitle ?? "")) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if task.date != nil { UrgencyDot(urgency: Urgency(date: task.date)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: task.text)
                    Text(verbatim: [task.folderTitle, session.due(task)].compactMap { $0?.nilIfEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .marked(session.marked.contains(task.id))
    }
}

/// Orange from three weeks before, red once it is over. The words next to it say the same, so nobody depends on the colour.
private struct UrgencyDot: View {
    let urgency: Urgency

    var body: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: 9))
            .foregroundStyle(colour)
            .accessibilityLabel(Text(label))
    }

    private var colour: Color {
        switch urgency {
        case .overdue: Color.red
        case .soon: Theme.leaf
        case .calm: Color.secondary.opacity(0.5)
        }
    }

    private var label: LocalizedStringKey {
        switch urgency {
        case .overdue: "task.overdue"
        case .soon: "task.soon"
        case .calm: "task.calm"
        }
    }
}

private struct HandedOverRow: View {
    let task: AblagoTask
    @Environment(Session.self) private var session

    var body: some View {
        NavigationLink(value: FolderLink(id: task.folderId, title: task.folderTitle ?? "")) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: task.text).strikethrough(task.done != nil).foregroundStyle(task.done == nil ? .primary : .secondary)
                    Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: task.done == nil ? "person" : "checkmark.circle.fill")
                    .foregroundStyle(task.done == nil ? Color.secondary : Theme.accent)
            }
        }
    }

    private var detail: String {
        let folder = task.folderTitle ?? ""
        if task.done != nil { return String(localized: "tasks.doneBy \(folder)") }
        // One name stands above the section already.
        return [session.onlyHolder == nil ? task.holder : nil, folder, session.due(task)].compactMap { $0?.nilIfEmpty }.joined(separator: " · ")
    }
}
