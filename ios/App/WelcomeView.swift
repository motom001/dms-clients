import AblagoCore
import SwiftUI

/// First start: whose Ablago is it, and may this iPhone in? The person types the address or scans the QR code from
/// "My devices", then confirms a short code in the browser. Nobody types a password or a key.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var input = ""
    @State private var step = Step.address
    @State private var problem: String?
    @State private var isBusy = false
    @State private var showsKeyField = false
    @State private var key = ""
    @State private var attempt: Attempt?

    private enum Step: Equatable { case address, code(String) }

    private struct Attempt: Equatable {
        let id = UUID()
        let client: AblagoClient
        let pairing: Pairing
        static func == (a: Attempt, b: Attempt) -> Bool { a.id == b.id }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Logo().frame(width: 84).padding(.top, 48)
                switch step {
                case .address: addressStep
                case .code(let code): codeStep(code)
                }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
        .onChange(of: model.addressFromLink, initial: true) { _, address in
            guard let address else { return }
            input = address
            attempt = nil
            step = .address
            problem = nil
            model.addressFromLink = nil
        }
        .task(id: attempt) { await waitForPermission() }
    }

    @ViewBuilder private var addressStep: some View {
        VStack(spacing: 8) {
            Text("welcome.title").font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text("welcome.text").foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("welcome.address").font(.headline)
            TextField("welcome.address", text: $input, prompt: Text(verbatim: "ablago.example.org"))
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.continue)
                .onSubmit { connect() }
                .padding(12)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
                .accessibilityIdentifier("address")
            Text("welcome.address.hint").font(.footnote).foregroundStyle(.secondary)
            if showsKeyField {
                SecureField("welcome.key", text: $key, prompt: Text(verbatim: "dms_…"))
                    .padding(12)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
                Text("welcome.key.hint").font(.footnote).foregroundStyle(.secondary)
            }
        }
        if let problem { ProblemText(problem) }
        Button { connect() } label: {
            if isBusy { ProgressView().tint(Theme.onAccent) } else { Text("welcome.connect") }
        }
        .buttonStyle(MainButtonStyle())
        .disabled(isBusy || input.trimmingCharacters(in: .whitespaces).isEmpty || (showsKeyField && key.isEmpty))
        VStack(spacing: 14) {
            Button(showsKeyField ? "welcome.withCode" : "welcome.withKey") {
                showsKeyField.toggle()
                key = ""
                problem = nil
            }
            Button("welcome.demo") { model.startDemo() }.accessibilityIdentifier("demo")
        }
        .font(.subheadline)
    }

    @ViewBuilder private func codeStep(_ code: String) -> some View {
        Text("code.title").font(.title.bold()).multilineTextAlignment(.center)
        Text(verbatim: code)
            .font(.system(.largeTitle, design: .monospaced).bold())
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
            .accessibilityLabel(Text(verbatim: code.map(String.init).joined(separator: " ")))
            .textSelection(.enabled)
        Text("code.text").multilineTextAlignment(.center)
        HStack(spacing: 10) {
            ProgressView()
            Text("code.waiting").foregroundStyle(.secondary)
        }
        if let problem { ProblemText(problem) }
        Button("action.cancel") {
            attempt = nil
            step = .address
        }
    }

    private func connect() {
        guard !isBusy else { return }
        isBusy = true
        problem = nil
        Task {
            defer { isBusy = false }
            do {
                let candidates = try ServerAddress.candidates(for: input)
                for (index, address) in candidates.enumerated() {
                    do {
                        if showsKeyField { try await connect(address, key: key.trimmingCharacters(in: .whitespacesAndNewlines)) } else { try await pair(address) }
                        return
                    } catch let error as AblagoError where index < candidates.count - 1 && [.unreachable, .untrustedCertificate].contains(error) {
                        continue
                    }
                }
            } catch AblagoError.pairingUnknown {
                showsKeyField = true
                problem = errorText(AblagoError.pairingUnknown)
            } catch {
                problem = errorText(error)
            }
        }
    }

    private func pair(_ address: ServerAddress) async throws {
        let client = AblagoClient(address: address, key: nil)
        let pairing = try await client.requestPairing()
        step = .code(pairing.code)
        attempt = Attempt(client: client, pairing: pairing)
    }

    /// Checks the key before it is kept.
    private func connect(_ address: ServerAddress, key: String) async throws {
        guard try await AblagoClient(address: address, key: key).me().canWrite else {
            problem = String(localized: "error.keyTooWeak")
            return
        }
        try model.connect(Account(address: address, key: key))
    }

    private func waitForPermission() async {
        guard let attempt else { return }
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(max(attempt.pairing.interval, 1)))
                switch try await attempt.client.collectKey(attempt.pairing) {
                case .waiting: problem = nil
                case .allowed(let key):
                    try model.connect(Account(address: attempt.client.address, key: key))
                    return
                case .declined: return back(String(localized: "code.declined"))
                case .expired: return back(String(localized: "code.expired"))
                }
            } catch is CancellationError {
                return
            } catch let error as AblagoError where error.isTemporary {
                // The person is switching between browser and app; a short gap is normal.
                problem = errorText(error)
            } catch {
                return back(errorText(error))
            }
        }
    }

    private func back(_ text: String) {
        attempt = nil
        step = .address
        problem = text
    }
}

struct ProblemText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: "exclamationmark.triangle") }
            .font(.subheadline)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }
}
