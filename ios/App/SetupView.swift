import AVFoundation
import SwiftUI

/// Right after connecting: the lock and the camera, one after the other. What is already decided is not asked again.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var hasLock = false
    @State private var isBusy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: asksForLock ? "lock.shield" : "camera")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 64)
                    .accessibilityHidden(true)
                Text("setup.title").font(.largeTitle.bold()).multilineTextAlignment(.center)
                if asksForLock { lock } else { camera }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .disabled(isBusy)
        .onAppear { if !asksForLock { cameraOrDone() } }
    }

    /// Without a code on the iPhone there is nothing to lock with.
    private var asksForLock: Bool { !hasLock && model.lock.isPossible }

    @ViewBuilder private var lock: some View {
        Text("setup.lock.text").multilineTextAlignment(.center)
        Button("setup.lock") {
            Task {
                isBusy = true
                defer { isBusy = false }
                // iOS asks for Face ID here. After "Cancel" the choice is still open.
                if await model.lock.confirm() { decideLock(true) }
            }
        }
        .buttonStyle(MainButtonStyle())
        Button("setup.lock.no") { decideLock(false) }.accessibilityIdentifier("withoutLock")
        Text("setup.later").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }

    @ViewBuilder private var camera: some View {
        Text("setup.camera.text").multilineTextAlignment(.center)
        Button("setup.next") {
            Task {
                isBusy = true
                defer { isBusy = false }
                _ = await AVCaptureDevice.requestAccess(for: .video)
                model.isSettingUp = false
            }
        }
        .buttonStyle(MainButtonStyle())
        .accessibilityIdentifier("next")
    }

    private func decideLock(_ on: Bool) {
        model.lock.isEnabled = on
        hasLock = true
        cameraOrDone()
    }

    /// Whoever scanned the QR code in the app has already answered for the camera.
    private func cameraOrDone() {
        if AVCaptureDevice.authorizationStatus(for: .video) != .notDetermined { model.isSettingUp = false }
    }
}
