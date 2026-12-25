import AblagoCore
import SwiftUI

/// A protected PDF chosen in the app: the password first, then it goes to New post.
struct ProtectedImport: Identifiable {
    let id = UUID()
    let pdf: ProtectedPDF
    let delivery: Delivery
}

struct ProtectedImportView: View {
    let item: ProtectedImport
    /// What the person sees in the same sheet once the file arrived or waits on this iPhone.
    let result: (Arrival) -> ArrivalView
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var delivery: Delivery?
    @State private var arrival: Arrival?
    @State private var isSending = false
    @State private var problem: String?

    var body: some View {
        if let arrival { result(arrival) } else { form }
    }

    private var form: some View {
        NavigationStack {
            Form {
                Section { Label { Text(verbatim: item.delivery.name) } icon: { Image(systemName: "doc.text").foregroundStyle(Theme.accent) } }
                PasswordForm(pdf: item.pdf)
                if let problem { ProblemText(problem) }
                Button { send() } label: {
                    if isSending { ProgressView().tint(Theme.onAccent) } else { Text("share.send") }
                }
                .buttonStyle(MainButtonStyle())
                .disabled(isSending || (!item.pdf.password.isEmpty && !item.pdf.isRight))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("sendProtected")
            }
            .navigationTitle("share.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { cancel() }.disabled(isSending) } }
        }
        .interactiveDismissDisabled(isSending)
    }

    private func send() {
        isSending = true
        problem = nil
        Task {
            defer { isSending = false }
            var delivery = self.delivery ?? item.delivery
            do {
                do {
                    try await delivery.send(item.pdf.file, with: session.client)
                } catch let error as AblagoError where error.isTemporary {
                    let outcome = try await session.outbox.deliver(item.pdf.file, delivery, waits: false)
                    return end(outcome, String(localized: "password.later"))
                }
                let answer = item.pdf.answer
                let opened = await session.client.open(delivery, with: answer)
                end(.arrived, passwordOutcome(opened, answer), post: delivery.postId)
            } catch {
                self.delivery = delivery
                problem = errorText(error)
            }
        }
    }

    /// The sentence says what became of the password.
    private func end(_ outcome: Outbox.Outcome, _ sentence: String, post: String? = nil) {
        arrival = Arrival(outcome: outcome, subject: item.delivery.subject ?? item.delivery.name, pages: nil, note: sentence, post: post)
        Task { await session.refresh() }
    }

    private func cancel() {
        // A post whose file never arrived would only puzzle people.
        if let post = delivery?.postId { Task { [client = session.client] in try? await client.discardPost(post) } }
        dismiss()
    }
}
