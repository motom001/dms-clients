import AblagoCore
@preconcurrency import AVFoundation
import SwiftUI

/// Reads QR codes with the camera. Everything about the session happens on `queue`.
private nonisolated final class CodeCamera: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private(set) var device: AVCaptureDevice?
    private let queue = DispatchQueue(label: "app.ablago.code")
    private let seen: @Sendable (String) -> Void

    init(seen: @escaping @Sendable (String) -> Void) { self.seen = seen }

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Camera.Problem.notAllowed }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            queue.async {
                do {
                    if self.device == nil { try self.setUp() }
                    self.session.startRunning()
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    private func setUp() throws {
        guard let device = AVCaptureDevice.default(for: .video) else { throw Camera.Problem.notWorking }
        let input = try AVCaptureDeviceInput(device: device)
        let codes = AVCaptureMetadataOutput()
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input) else { throw Camera.Problem.notWorking }
        session.addInput(input)
        guard session.canAddOutput(codes) else {
            session.removeInput(input)
            throw Camera.Problem.notWorking
        }
        session.addOutput(codes)
        codes.setMetadataObjectsDelegate(self, queue: queue)
        codes.metadataObjectTypes = [.qr]
        self.device = device
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        for case let code as AVMetadataMachineReadableCodeObject in objects {
            if let text = code.stringValue { seen(text) }
        }
    }
}

/// Looks for the QR code under "My devices" in Ablago.
@Observable
private final class CodeScannerModel {
    private(set) var state = CameraModel.State.starting
    /// The address in the right code.
    private(set) var address: String?
    /// There is a QR code, but not one from Ablago.
    private(set) var isForeign = false
    private(set) var camera: CodeCamera?

    func start() async {
        #if DEBUG
        // The simulator has no camera: "-sample-code ablago://verbinden?adresse=…" is what it sees.
        if let text = UserDefaults.standard.string(forKey: "sample-code") {
            try? await Task.sleep(for: .seconds(1))
            look(text)
            return
        }
        #endif
        let camera = camera ?? CodeCamera { [weak self] text in Task { @MainActor in self?.look(text) } }
        self.camera = camera
        do {
            try await camera.start()
            state = .running
        } catch Camera.Problem.notAllowed {
            state = .notAllowed
        } catch {
            state = .notWorking
        }
    }

    func stop() { camera?.stop() }

    private func look(_ text: String) {
        guard address == nil else { return }
        if let found = URL(string: text).flatMap(ConnectLink.address) { address = found } else { isForeign = true }
    }
}

struct CodeScanner: View {
    let found: (String) -> Void
    @State private var model = CodeScannerModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("action.cancel") { dismiss() }.frame(minHeight: 44)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            viewfinder.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.black)
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .task { await model.start() }
        .onDisappear { model.stop() }
        .onChange(of: phase) { _, phase in
            if phase == .active { Task { await model.start() } }
            if phase == .background { model.stop() }
        }
        .onChange(of: model.address) { _, address in
            guard let address else { return }
            found(address)
            dismiss()
        }
        .onChange(of: model.isForeign) {
            AccessibilityNotification.Announcement(String(localized: "scanner.foreign")).post()
        }
        .sensoryFeedback(.success, trigger: model.address)
        .sensoryFeedback(.warning, trigger: model.isForeign)
    }

    @ViewBuilder private var viewfinder: some View {
        if model.state == .running, let camera = model.camera {
            ZStack(alignment: .bottom) {
                Viewfinder(session: camera.session, device: camera.device, fills: true)
                    .accessibilityElement()
                    .accessibilityLabel(Text("camera.viewfinder"))
                Text(model.isForeign ? "scanner.foreign" : "scanner.hint")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.black.opacity(0.65), in: .rect(cornerRadius: 20))
                    .foregroundStyle(.white)
                    .padding(20)
            }
        } else {
            CameraProblem(state: model.state)
        }
    }
}
