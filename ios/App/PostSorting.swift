import AblagoCore
import PDFKit
import SwiftUI

/// On top of a letter in "New post": its first page, what Ablago has read in it, and "Assign".
struct PostSorting: View {
    let post: Folder
    let documents: [Document]
    /// The letter has left "New post".
    let sorted: () -> Void
    @Environment(Session.self) private var session
    @State private var recognition: Recognition?
    @State private var page: UIImage?
    @State private var assigns = false

    var body: some View {
        Section {
            if let page {
                Image(uiImage: page)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 320)
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: 8))
                    .accessibilityLabel(Text("post.page"))
            }
            if let recognition, !lines(recognition).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("post.recognized").font(.footnote.bold()).foregroundStyle(.secondary)
                    ForEach(lines(recognition), id: \.self) { Text(verbatim: $0) }
                }
            }
            Button { assigns = true } label: { Label("post.assign", systemImage: "folder.fill") }
                .buttonStyle(MainButtonStyle())
                .disabled(session.isOffline)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("assign")
                .task(id: post.id) { await load() }
                .sheet(isPresented: $assigns) { AssignSheet(post: post, recognition: recognition, sorted: sorted) }
            if session.isOffline { Text("post.offline").font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("start.newPost")
        }
    }

    /// Sender, date, amount and numbers, each once.
    private func lines(_ recognition: Recognition) -> [String] {
        var lines: [String] = []
        if let sender = recognition.sender { lines.append(sender.title) }
        var facts: [String] = []
        if let date = recognition.date { facts.append(session.text.date(date)) }
        if let amount = recognition.amount {
            facts.append(amount.formatted(.currency(code: recognition.currency ?? "EUR").locale(session.text.locale)))
        }
        if !facts.isEmpty { lines.append(facts.joined(separator: " · ")) }
        lines += recognition.numbers.prefix(3).map { "\($0.label) \($0.value)" }
        return lines
    }

    private func load() async {
        if !session.isOffline { recognition = try? await session.client.recognition(ofPost: post.id) }
        guard page == nil, let first = documents.first(where: { $0.enclosureOf == nil }) ?? documents.first,
              let data = try? await session.reader.content(of: first.id) else { return }
        if first.mime == "application/pdf" {
            page = PDFDocument(data: data)?.page(at: 0)?.thumbnail(of: CGSize(width: 600, height: 850), for: .mediaBox)
        } else {
            page = UIImage(data: data)
        }
    }
}

/// Where the letter goes: Ablago's suggestion with its reason first, then any other folder, or just done.
struct AssignSheet: View {
    let post: Folder
    let recognition: Recognition?
    let sorted: () -> Void
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: FolderLink?
    @State private var words = ""
    @State private var found: [Folder] = []
    @State private var problem: String?
    @State private var isBusy = false

    private var suggestions: [Recognition.Target] { recognition?.choices() ?? [] }

    var body: some View {
        NavigationStack {
            List {
                if let problem { ProblemText(problem) }
                if !suggestions.isEmpty, words.isEmpty {
                    Section("assign.suggested") {
                        ForEach(suggestions) { target in
                            choice(FolderLink(id: target.folderId, title: target.title), reason: target.reasons.first)
                        }
                    }
                }
                Section(words.isEmpty ? "assign.favourites" : "assign.found") {
                    ForEach(others) { folder in choice(FolderLink(id: folder.id, title: folder.title), reason: session.typeName(folder)) }
                    if others.isEmpty { Text(words.isEmpty ? "assign.searchHint" : "assign.nothing").foregroundStyle(.secondary) }
                }
                Section {
                    Button("assign.justDone", systemImage: "checkmark.circle") { finish() }
                        .disabled(isBusy)
                        .accessibilityIdentifier("justDone")
                } footer: {
                    Text("assign.newInBrowser")
                }
            }
            .searchable(text: $words, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("assign.search"))
            .task(id: words) { await search() }
            .navigationTitle("post.assign")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if let chosen {
                    Button { assign(to: chosen) } label: {
                        if isBusy { ProgressView().tint(Theme.onAccent) } else { Text("assign.put \(chosen.title)") }
                    }
                    .buttonStyle(MainButtonStyle())
                    .disabled(isBusy)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .background(.bar)
                    .accessibilityIdentifier("put")
                }
            }
        }
        .onAppear {
            if chosen == nil, let first = suggestions.first { chosen = FolderLink(id: first.folderId, title: first.title) }
        }
    }

    /// Found folders, or the favourites while nothing is typed; no other letters and none already suggested.
    private var others: [Folder] {
        let suggested = Set(words.isEmpty ? suggestions.map(\.folderId) : [])
        return (words.isEmpty ? session.favourites : found).filter { !session.isPost($0) && !suggested.contains($0.id) && $0.id != post.id }
    }

    private func choice(_ link: FolderLink, reason: String?) -> some View {
        Button { chosen = link } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: link.title).foregroundStyle(Color.primary)
                    if let reason = reason?.nilIfEmpty { Text(verbatim: reason).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                if chosen?.id == link.id { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen?.id == link.id ? .isSelected : [])
    }

    private func search() async {
        let text = words.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return found = [] }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        if let page = try? await session.client.search(text) { found = page.folders }
    }

    private func assign(to target: FolderLink) {
        run(String(localized: "assign.done \(target.title)")) { try await session.assign(post, to: target) }
    }

    private func finish() {
        run(String(localized: "assign.finished")) { try await session.finish(post) }
    }

    /// The sentence comes when the sheet goes: under it, nobody would read it.
    private func run(_ sentence: String, _ step: @escaping () async throws -> Void) {
        isBusy = true
        problem = nil
        Task {
            defer { isBusy = false }
            do {
                try await step()
                dismiss()
                sorted()
                session.say(sentence)
            } catch {
                problem = errorText(error)
            }
        }
    }
}

/// "New post" in "To do" too: a letter that nobody has assigned is something to do.
struct NewPostSection: View {
    @Environment(Session.self) private var session

    var body: some View {
        if !session.newPost.isEmpty {
            Section {
                ForEach(session.newPost.prefix(3)) { NewPostRow(folder: $0) }
                if session.newPost.count > 3 {
                    NavigationLink { NewPostView() } label: { Text("start.newPost.all \(session.newPost.count)").foregroundStyle(Theme.accent) }
                }
            } header: {
                HStack {
                    Text("start.newPost")
                    Spacer()
                    Text(verbatim: session.newPost.count.formatted())
                }
            }
        }
    }
}
