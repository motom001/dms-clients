import AblagoCore
import SwiftUI

/// "Your task" on top of the folder: Done, Hand over, Later, and a note.
struct TaskCard: View {
    let task: AblagoTask
    /// Something about the folder has changed.
    let changed: () -> Void
    @Environment(Session.self) private var session
    @State private var sheet: Sheet?
    @State private var asksWhen = false
    @State private var problem: String?

    private enum Sheet: String, Identifiable {
        case handOver, note
        var id: String { rawValue }
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("task.yours").font(.footnote.bold()).foregroundStyle(Theme.taskText)
                Text(verbatim: task.text).font(.headline)
                if let due = session.due(task) { Text(verbatim: due).font(.subheadline).foregroundStyle(.secondary) }
                if session.isOffline {
                    Text("offline.readOnly").font(.footnote).foregroundStyle(.secondary)
                } else if task.canComplete {
                    // Large text: one below the other.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { buttons(isRow: true) }
                        VStack(spacing: 8) { buttons(isRow: false) }
                    }
                    .padding(.top, 4)
                }
                if !session.isOffline {
                    Button { sheet = .note } label: { Label("note.add", systemImage: "plus").font(.subheadline.bold()) }
                        .buttonStyle(.borderless)
                        .frame(minHeight: 36)
                        .accessibilityIdentifier("addNote")
                }
                if let problem { ProblemText(problem) }
            }
            .padding(.vertical, 4)
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .handOver: HandOverView(task: task, finished: changed)
                case .note: NoteView(folder: task.folderId, saved: changed)
                }
            }
            .confirmationDialog("later.title", isPresented: $asksWhen, titleVisibility: .visible) {
                Button("later.tomorrow") { remind(.tomorrow) }
                Button("later.weekend") { remind(.weekend) }
                Button("later.nextWeek") { remind(.nextWeek) }
            }
            .listRowBackground(Theme.taskGround)
        }
    }

    @ViewBuilder private func buttons(isRow: Bool) -> some View {
        Button("task.done") { session.complete(task) }
            .buttonStyle(CardButtonStyle(isMain: true, isRow: isRow))
        Button("handOver.button") { sheet = .handOver }
            .buttonStyle(CardButtonStyle(isRow: isRow)).accessibilityIdentifier("handOver")
        Button("later.button") { asksWhen = true }
            .buttonStyle(CardButtonStyle(isRow: isRow)).accessibilityIdentifier("later")
    }

    private func remind(_ later: Later) {
        problem = nil
        Task { do { try await session.remind(task, later) } catch { problem = errorText(error) } }
    }
}

/// The quiet card for a task that somebody else takes care of.
struct WithOthersCard: View {
    let task: AblagoTask
    @Environment(Session.self) private var session

    var body: some View {
        let name = task.holder ?? ""
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(name.isEmpty ? "tasks.withOthers" : "tasks.with \(name)").font(.footnote.bold()).foregroundStyle(.secondary)
                Text(verbatim: task.text).font(.headline)
                if let due = session.due(task) { Text(verbatim: due).font(.subheadline).foregroundStyle(.secondary) }
                if !name.isEmpty { Text("task.with.text \(name)").font(.subheadline).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }
}

/// To whom, and one sentence with it.
struct HandOverView: View {
    let task: AblagoTask
    var finished: () -> Void = {}
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var recipients: [Recipient]?
    @State private var choice: Recipient?
    @State private var sentence = ""
    @State private var problem: String?
    @State private var isSending = false
    /// The task is away already, only the sentence is missing: never hand it over twice.
    @State private var isHandedOver = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: task.text).font(.headline)
                        Text(verbatim: [session.due(task), task.folderTitle].compactMap { $0?.nilIfEmpty }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .listRowBackground(Theme.taskGround)
                }
                people
                Section {
                    TextField("handOver.sentence", text: $sentence, axis: .vertical).lineLimit(2...6).accessibilityIdentifier("sentence")
                } footer: {
                    Text("handOver.sentence.text")
                }
                Section {
                    if let problem { ProblemText(problem) }
                    Button { send() } label: {
                        if isSending { ProgressView().tint(Theme.onAccent) } else { buttonText }
                    }
                    .buttonStyle(MainButtonStyle())
                    .disabled(choice == nil || isSending || (isHandedOver && words.isEmpty))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("sendHandOver")
                } footer: {
                    Text("handOver.hint")
                }
            }
            .navigationTitle("handOver.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { close() } } }
            .interactiveDismissDisabled(isSending)
        }
        .task { await load() }
    }

    @ViewBuilder private var people: some View {
        Section("handOver.toWhom") {
            if let recipients {
                ForEach(recipients) { recipient in
                    Button { choice = recipient } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: recipient.name).foregroundStyle(recipient.canRead ? .primary : .secondary)
                                if let detail = detail(recipient) { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if choice == recipient { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!recipient.canRead || isHandedOver)
                    .accessibilityAddTraits(choice == recipient ? .isSelected : [])
                }
                if recipients.isEmpty { Text("handOver.nobody").foregroundStyle(.secondary) }
            } else if problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
    }

    private var words: String { sentence.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var buttonText: Text {
        if isHandedOver { return Text("handOver.sentenceAgain") }
        return choice.map { Text("handOver.button \($0.name)") } ?? Text("handOver.button")
    }

    private func detail(_ recipient: Recipient) -> LocalizedStringKey? {
        if !recipient.canRead { return "handOver.cannotRead" }
        return recipient.isAway ? "handOver.away" : nil
    }

    private func load() async {
        do {
            let all = try await session.client.recipients(ofTask: task.id)
            recipients = all
            // With only one it is clear who is meant.
            let possible = all.filter(\.canRead)
            if possible.count == 1 { choice = possible.first }
        } catch is CancellationError {
        } catch {
            problem = errorText(error)
        }
    }

    private func send() {
        guard let choice else { return }
        isSending = true
        problem = nil
        Task {
            defer { isSending = false }
            do {
                if !isHandedOver { try await session.handOver(task, to: choice) }
                isHandedOver = true
            } catch {
                problem = errorText(error)
                return
            }
            do {
                if !words.isEmpty { try await session.client.addNote(words, toFolder: task.folderId) }
                close()
            } catch {
                problem = String(localized: "handOver.sentenceFailed \(errorText(error))")
            }
        }
    }

    private func close() {
        if isHandedOver { finished() }
        dismiss()
    }
}

struct NoteView: View {
    let folder: String
    let saved: () -> Void
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var problem: String?
    @State private var isSaving = false
    @FocusState private var isWriting: Bool

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("note.prompt", text: $text, axis: .vertical).lineLimit(4...12).focused($isWriting).accessibilityIdentifier("note")
                if let problem { ProblemText(problem) }
            }
            .navigationTitle("note.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("note.save") { save() }.disabled(words.isEmpty || isSaving) }
            }
            .interactiveDismissDisabled(!words.isEmpty)
        }
        .presentationDetents([.medium, .large])
        .onAppear { isWriting = true }
    }

    private func save() {
        isSaving = true
        problem = nil
        Task {
            defer { isSaving = false }
            do {
                try await session.client.addNote(words, toFolder: folder)
                session.say(String(localized: "note.saved"))
                saved()
                dismiss()
            } catch { problem = errorText(error) }
        }
    }
}

/// What people wrote about the folder.
struct NotesSection: View {
    let notes: [Note]

    var body: some View {
        if !notes.isEmpty {
            Section("note.section") {
                ForEach(notes) { note in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(formatted(note.text)).textSelection(.enabled)
                        if let day = day(note) { Text(day, format: .dateTime.day().month().year()).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }

    private func formatted(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    private func day(_ note: Note) -> Date? {
        note.created.flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }
    }
}
