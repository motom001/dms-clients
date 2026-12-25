import AblagoCore
import SwiftUI

/// In the user menu: which library is open, and what has come in the others. Only with more than one.
struct LibrariesSection: View {
    /// Closes the menu and does something afterwards.
    let leave: (@escaping () -> Void) -> Void
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session

    var body: some View {
        if model.sessions.count > 1 {
            Section {
                ForEach(model.sessions, id: \.library) { row($0) }
            } header: {
                Text("libraries.title")
            } footer: {
                Text("libraries.text")
            }
        }
    }

    private func row(_ library: Session) -> some View {
        let isOpen = library === session, news = library.news.new.count
        return Button {
            leave { if !isOpen { model.change(to: library) } }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: model.title(of: library)).fontWeight(isOpen ? .semibold : .regular)
                    if isOpen {
                        Text("libraries.here").font(.footnote).foregroundStyle(.secondary)
                    } else if let detail = detail(library) {
                        Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isOpen {
                    Image(systemName: "checkmark").foregroundStyle(Theme.accent).accessibilityHidden(true)
                } else if news > 0 {
                    NewsBadge(number: news)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityIdentifier("library-\(model.title(of: library))")
    }

    /// Why nothing can be said about it, or what is new there.
    private func detail(_ library: Session) -> String? {
        if library.isDisconnected { return String(localized: "libraries.disconnected") }
        return newsText(library, library.news.new)
    }
}

/// "1 new letter · 2 to do"
private func newsText(_ session: Session, _ ids: Set<String>) -> String? {
    let post = session.newPost.count { ids.contains($0.id) }, tasks = session.tasks.count { ids.contains($0.id) }
    return [post > 0 ? String(localized: "libraries.post \(post)") : nil, tasks > 0 ? String(localized: "libraries.tasks \(tasks)") : nil]
        .compactMap { $0 }.joined(separator: " · ").nilIfEmpty
}

struct NewsBadge: View {
    let number: Int

    var body: some View {
        Text(verbatim: number.formatted())
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(.red, in: .capsule)
    }
}

/// The own picture on the start screen, with a number for what has come in the other libraries.
struct MenuButton: View {
    let action: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let news = model.newsElsewhere
        Button(action: action) {
            Avatar(size: 32).overlay(alignment: .bottomTrailing) {
                if news > 0 { NewsBadge(number: news).offset(x: 6, y: 4) }
            }
        }
        .accessibilityLabel(Text("menu.title"))
        .accessibilityValue(news > 0 ? Text("libraries.elsewhere \(news)") : Text(verbatim: ""))
        .accessibilityIdentifier("userMenu")
    }
}

/// Small under the title: where the person is. Only with more than one library.
struct LibraryName: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session

    var body: some View {
        if model.sessions.count > 1 {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: model.title(of: session)).font(.subheadline.bold()).foregroundStyle(.secondary)
                        .accessibilityIdentifier("libraryName")
                    if let news = newsText(session, session.marked) { Text("libraries.why \(news)").font(.footnote) }
                }
                .padding(.leading, 4)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }
}

extension View {
    /// A red edge on what the number at the picture stood for.
    func marked(_ isNew: Bool) -> some View {
        listRowBackground(isNew ? HStack(spacing: 0) {
            Color.red.frame(width: 4)
            Color(uiColor: .secondarySystemGroupedBackground)
        } : nil)
    }
}
