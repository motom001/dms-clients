import AblagoCore
import SwiftUI

/// First start: whose Ablago is it, and may this iPhone in? The person scans the QR code from "My devices" and says yes in
/// the browser. With a typed address, or an Ablago older than invitations, it is a short code. Nobody types a password or a key.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var input = ""
    @State private var step = Step.address
    @State private var problem: String?
    @State private var isBusy = false
    @State private var showsScanner = false
    /// The address came from the QR code: the page for the code is already open in the browser.
    @State private var hasScanned = false
    /// Counts only for the address it came with.
    @State private var invited: ConnectLink?
    @State private var showsAddress = false
    @State private var showsKeyField = false
    @State private var key = ""
    @State private var attempt: Attempt?

    private enum Step: Equatable { case address, code(String), comparison(String) }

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
                case .comparison(let number): comparisonStep(number)
                }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
        .onChange(of: model.link, initial: true) { _, link in
            guard let link else { return }
            input = link.address
            invited = link
            showsAddress = true
            hasScanned = false
            attempt = nil
            step = .address
            problem = nil
            model.link = nil
        }
        .fullScreenCover(isPresented: $showsScanner) {
            CodeScanner { link in
                input = link.address
                invited = link
                hasScanned = true
                connect()
            }
        }
        .task(id: attempt) { await waitForPermission() }
        // The person looks at the browser meanwhile; a dark iPhone would have to be unlocked again.
        .onChange(of: attempt) { UIApplication.shared.isIdleTimerDisabled = attempt != nil }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private var addressStep: some View {
        VStack(spacing: 8) {
            Text(model.isAdding ? "libraries.add" : "welcome.title").font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text(model.isAdding ? "libraries.add.text" : "welcome.text").foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        if showsAddress { addressWay } else { scanWay }
        if model.isAdding {
            Button("action.cancel") { model.isAdding = false }.disabled(isBusy).accessibilityIdentifier("cancelAdding")
        } else {
            Button("welcome.demo") { model.startDemo() }.font(.subheadline).accessibilityIdentifier("demo")
        }
    }

    /// The quick way: nobody has to know an address.
    @ViewBuilder private var scanWay: some View {
        VStack(alignment: .leading, spacing: 14) {
            instruction(1, "welcome.step.open")
            instruction(2, "welcome.step.devices")
            instruction(3, "welcome.step.scan")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
        if let problem { ProblemText(problem) }
        Button { showsScanner = true } label: {
            if isBusy { ProgressView().tint(Theme.onAccent) } else { Label("welcome.scan", systemImage: "qrcode.viewfinder") }
        }
        .buttonStyle(MainButtonStyle())
        .disabled(isBusy)
        .accessibilityIdentifier("scan")
        Button("welcome.withAddress") {
            showsAddress = true
            problem = nil
        }
        .font(.subheadline)
        .disabled(isBusy)
        .accessibilityIdentifier("withAddress")
    }

    private func instruction(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: "\(number)").font(.headline).foregroundStyle(Theme.accent)
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var addressWay: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("welcome.address").font(.headline)
            TextField("welcome.address", text: $input, prompt: Text(verbatim: "ablago.example.org"))
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.continue)
                .onSubmit { connectByAddress() }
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
        Button { connectByAddress() } label: {
            if isBusy { ProgressView().tint(Theme.onAccent) } else { Text("welcome.connect") }
        }
        .buttonStyle(MainButtonStyle())
        .disabled(isBusy || input.trimmingCharacters(in: .whitespaces).isEmpty || (showsKeyField && key.isEmpty))
        VStack(spacing: 14) {
            Button("welcome.scan", systemImage: "qrcode.viewfinder") {
                showsKeyField = false
                key = ""
                showsScanner = true
            }
            .disabled(isBusy)
            Button(showsKeyField ? "welcome.withCode" : "welcome.withKey") {
                showsKeyField.toggle()
                key = ""
                problem = nil
            }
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
        Text(hasScanned ? "code.text.scanned" : "code.text").multilineTextAlignment(.center)
        waiting
    }

    @ViewBuilder private func comparisonStep(_ number: String) -> some View {
        Text("comparison.title").font(.title.bold()).multilineTextAlignment(.center)
        Text("comparison.text").multilineTextAlignment(.center)
        Text(verbatim: number)
            .font(.system(size: 64, weight: .bold, design: .rounded))
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
            .accessibilityIdentifier("comparison")
        waiting
    }

    @ViewBuilder private var waiting: some View {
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

    private func connectByAddress() {
        hasScanned = false
        connect()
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
                showsAddress = true
                showsKeyField = true
                problem = errorText(AblagoError.pairingUnknown)
            } catch {
                // The invitation counts once. After that the address alone still leads to a code.
                if [.invitationUsed, .invitationExpired].contains(error as? AblagoError) { invited = nil }
                problem = errorText(error)
            }
        }
    }

    private func pair(_ address: ServerAddress) async throws {
        let client = AblagoClient(address: address, key: nil)
        let invitation = invited?.address == input ? invited?.invitation : nil
        let pairing = try await client.requestPairing(invitation: invitation, device: Self.device)
        invited = nil
        step = pairing.comparison.map(Step.comparison) ?? .code(pairing.code)
        attempt = Attempt(client: client, pairing: pairing)
    }

    private static let device: String = {
        var system = utsname()
        uname(&system)
        let identifier = withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return DeviceName.model(identifier, kind: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")
    }()

    /// Checks the key before it is kept.
    private func connect(_ address: ServerAddress, key: String) async throws {
        guard try await AblagoClient(address: address, key: key).me().canWrite else {
            problem = String(localized: "error.keyTooWeak")
            return
        }
        try await model.connect(address, key: key)
    }

    private func waitForPermission() async {
        guard let attempt else { return }
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(max(attempt.pairing.interval, 1)))
                switch try await attempt.client.collectKey(attempt.pairing) {
                case .waiting: problem = nil
                case .allowed(let key):
                    try await model.connect(attempt.client.address, key: key)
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
