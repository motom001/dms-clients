import SwiftUI

/// The pages photographed so far, large, to look at, turn or throw away.
struct ScanPagesView: View {
    let desk: ScanDesk
    let scan: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var shown: UUID?

    private var pages: [Scan.Page] { desk.scan(scan)?.pages ?? [] }
    private var page: Scan.Page? { pages.first { $0.id == shown } ?? pages.last }

    /// "2/3"
    private var position: String { "\((pages.firstIndex { $0.id == page?.id } ?? 0) + 1)/\(pages.count)" }

    var body: some View {
        NavigationStack {
            TabView(selection: Binding(get: { page?.id }, set: { shown = $0 })) {
                ForEach(pages) { page in
                    PagePicture(desk: desk, page: page).accessibilityIdentifier("page").padding().tag(Optional(page.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(Color(uiColor: .systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { if let page { tools(page) } }
            .navigationTitle(Text("pages.title \(position)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("action.done") { dismiss() } } }
        }
        .tint(Theme.accent)
        // A page that is still on its way must not push the shown one aside.
        .onAppear { if shown == nil { shown = pages.last?.id } }
    }

    private func tools(_ page: Scan.Page) -> some View {
        VStack(spacing: 10) {
            if page.isReady, page.hasBright {
                Toggle("pages.light", isOn: Binding(
                    get: { !page.isPlain }, set: { on in desk.update(page.id, in: scan) { $0.isPlain = !on } }))
            }
            if page.corners != nil {
                Toggle("pages.cut", isOn: Binding(
                    get: { !page.isWhole }, set: { on in develop(page) { $0.isWhole = !on } }))
            }
            HStack {
                Button("pages.turn", systemImage: "rotate.right") { develop(page) { $0.turns = ($0.turns + 1) % 4 } }
                Spacer()
                Button("pages.remove", systemImage: "trash", role: .destructive) { remove(page) }
            }
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func develop(_ page: Scan.Page, _ body: @escaping (inout Scan.Page) -> Void) {
        desk.update(page.id, in: scan) {
            body(&$0)
            $0.isReady = false
        }
    }

    private func remove(_ page: Scan.Page) {
        let index = pages.firstIndex { $0.id == page.id } ?? 0
        desk.removePage(page.id, from: scan)
        shown = pages.isEmpty ? nil : pages[min(index, pages.count - 1)].id
        if pages.isEmpty { dismiss() }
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
