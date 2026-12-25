import SwiftUI

/// A symbol, a line and a sentence.
private struct Thought: Identifiable {
    let symbol: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    var id: String { symbol }
}

/// "Discover Ablago": the short tour, and what is easily missed in the app.
struct DiscoverView: View {
    @State private var showsTour = false

    private static let tips: [Thought] = [
        Thought(symbol: "camera.viewfinder", title: "tip.scan", text: "tip.scan.text"),
        Thought(symbol: "square.and.arrow.up", title: "tip.share", text: "tip.share.text"),
        Thought(symbol: "barcode.viewfinder", title: "tip.code", text: "tip.code.text"),
        Thought(symbol: "sun.max", title: "tip.show", text: "tip.show.text"),
        Thought(symbol: "star", title: "tip.star", text: "tip.star.text"),
        Thought(symbol: "hand.draw", title: "tip.swipe", text: "tip.swipe.text"),
    ]

    var body: some View {
        List {
            Section {
                Button("tour.start", systemImage: "play.circle") { showsTour = true }.accessibilityIdentifier("tour")
            } footer: {
                Text("tour.length")
            }
            Section("discover.tips") {
                ForEach(Self.tips) { tip in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tip.title).font(.headline)
                            Text(tip.text).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: tip.symbol).foregroundStyle(Theme.accent)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle("discover.title")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsTour) { TourView() }
    }
}

/// Four pages, one thought each.
struct TourView: View {
    /// Offered once on the start screen after connecting.
    static let key = "tourOffered"
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private static let pages: [Thought] = [
        Thought(symbol: "camera", title: "tour.scan", text: "tour.scan.text"),
        Thought(symbol: "magnifyingglass", title: "tour.find", text: "tour.find.text"),
        Thought(symbol: "checklist", title: "tour.tasks", text: "tour.tasks.text"),
        Thought(symbol: "star", title: "tour.favourites", text: "tour.favourites.text"),
    ]

    var body: some View {
        VStack(spacing: 16) {
            TabView(selection: $page) {
                ForEach(Self.pages.indices, id: \.self) { index in
                    ScrollView {
                        VStack(spacing: 18) {
                            Image(systemName: Self.pages[index].symbol)
                                .font(.system(size: 64))
                                .foregroundStyle(Theme.accent)
                                .frame(height: 120)
                                .accessibilityHidden(true)
                            Text(Self.pages[index].title).font(.title.bold())
                            Text(Self.pages[index].text).foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .padding(.top, 40)
                        .padding(.bottom, 60)
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page)
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            Button(page == Self.pages.count - 1 ? "action.done" : "setup.next") {
                if page == Self.pages.count - 1 { dismiss() } else { withAnimation { page += 1 } }
            }
            .buttonStyle(MainButtonStyle())
            .accessibilityIdentifier("tourNext")
            Button("tour.skip") { dismiss() }.opacity(page == Self.pages.count - 1 ? 0 : 1).disabled(page == Self.pages.count - 1)
        }
        .padding(24)
    }
}
