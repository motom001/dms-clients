import SwiftUI

/// All pages of the letter before it goes out. A tap on one leads to what can be done with it.
struct ScanPagesView: View {
    let desk: ScanDesk
    let scan: UUID
    let send: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Chosen?

    private struct Chosen: Identifiable { let id: UUID }

    private var pages: [Scan.Page] { desk.scan(scan)?.pages ?? [] }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text("pages.tip").font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .top])
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 18) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in tile(page, number: index + 1) }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .safeAreaInset(edge: .bottom) {
                Button("pages.send", action: send)
                    .buttonStyle(MainButtonStyle())
                    .accessibilityIdentifier("send")
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(.bar)
            }
            .navigationTitle(Text("arrival.pages \(pages.count)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("pages.more") { dismiss() }.accessibilityIdentifier("more") }
            }
        }
        .tint(Theme.accent)
        .sheet(item: $chosen) { chosen in ScanPageView(desk: desk, scan: scan, id: chosen.id) }
        .onChange(of: pages.isEmpty) { _, isEmpty in if isEmpty { dismiss() } }
    }

    private func tile(_ page: Scan.Page, number: Int) -> some View {
        Button { chosen = Chosen(id: page.id) } label: {
            VStack(spacing: 6) {
                PagePicture(desk: desk, page: page)
                    .frame(height: 210)
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                Text(verbatim: ([String(number)] + notes(page)).joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(verbatim: ([String(localized: "pages.number \(number)")] + notes(page)).joined(separator: ", ")))
        .accessibilityIdentifier("tile\(number)")
    }

    /// What is different about this page.
    private func notes(_ page: Scan.Page) -> [String] {
        var notes: [String] = []
        if page.isBlurred == true { notes.append(String(localized: "pages.note.blurred")) }
        if page.isWhole { notes.append(String(localized: "pages.note.whole")) }
        if page.isPlain, page.hasBright { notes.append(String(localized: "pages.note.plain")) }
        return notes
    }
}

/// One page, large, to turn it, throw it away or take it as it was photographed.
private struct ScanPageView: View {
    let desk: ScanDesk
    let scan: UUID
    let id: UUID
    @Environment(\.dismiss) private var dismiss

    private var number: Int { (desk.scan(scan)?.pages.firstIndex { $0.id == id } ?? 0) + 1 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let page = desk.scan(scan)?.pages.first(where: { $0.id == id }) {
                    PagePicture(desk: desk, page: page).accessibilityIdentifier("page").frame(maxHeight: 380).padding(.top, 8)
                    List {
                        Section {
                            Button("pages.turn", systemImage: "rotate.right") { develop { $0.turns = ($0.turns + 1) % 4 } }
                            if page.corners != nil {
                                Toggle("pages.cut", isOn: Binding(get: { !page.isWhole }, set: { on in develop { $0.isWhole = !on } }))
                            }
                            if page.isReady, page.hasBright {
                                Toggle("pages.light", isOn: Binding(
                                    get: { !page.isPlain }, set: { on in desk.update(id, in: scan) { $0.isPlain = !on } }))
                            }
                            Button("pages.remove", systemImage: "trash", role: .destructive) {
                                dismiss()
                                desk.removePage(id, from: scan)
                            }
                        } footer: {
                            Text("pages.light.text")
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(Text("pages.number \(number)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("action.done") { dismiss() } } }
        }
        .tint(Theme.accent)
    }

    private func develop(_ body: @escaping (inout Scan.Page) -> Void) {
        desk.update(id, in: scan) {
            body(&$0)
            $0.isReady = false
        }
    }
}

/// One page as it would go out, or that it is still being made ready.
struct PagePicture: View {
    let desk: ScanDesk
    let page: Scan.Page
    @State private var image: UIImage?

    /// Everything that changes the picture.
    private var version: String { "\(page.id)\(page.isReady)\(page.isPlain)\(page.turns)\(page.isWhole)" }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().opacity(page.isReady ? 1 : 0.4)
            } else {
                Color.gray.opacity(0.3)
            }
            if !page.isReady { ProgressView() }
        }
        .task(id: version) {
            guard let data = desk.picture(page) else { return }
            image = await UIImage(data: data)?.byPreparingThumbnail(ofSize: Self.size(data))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text(page.isReady ? "pages.picture" : "pages.working"))
    }

    /// Small enough for the screen, in the proportions of the page.
    private static func size(_ data: Data) -> CGSize {
        let full = UIImage(data: data)?.size ?? CGSize(width: 1, height: 1)
        let factor = min(1, 1600 / max(full.width, full.height, 1))
        return CGSize(width: full.width * factor, height: full.height * factor)
    }
}
