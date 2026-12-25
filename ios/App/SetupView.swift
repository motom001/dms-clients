import AVFoundation
import SwiftUI

/// Right after connecting: the lock, the camera and the offline folders, one after the other. What is already decided is not asked again.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var hasLock = false
    @State private var hasCamera = AVCaptureDevice.authorizationStatus(for: .video) != .notDetermined
    @State private var isBusy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: asksForLock ? "lock.shield" : hasCamera ? "arrow.down.circle" : "camera")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 64)
                    .accessibilityHidden(true)
                Text("setup.title").font(.largeTitle.bold()).multilineTextAlignment(.center)
                if asksForLock { lock } else if !hasCamera { camera } else { offline }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .disabled(isBusy)
        .onAppear { doneIfNothingLeft() }
    }

    /// Without a code on the iPhone there is nothing to lock with. With a further library it is already decided.
    private var asksForLock: Bool { !hasLock && model.sessions.count < 2 && model.lock.isPossible }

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
                hasCamera = true
                doneIfNothingLeft()
            }
        }
        .buttonStyle(MainButtonStyle())
        .accessibilityIdentifier("next")
    }

    /// Off unless the person wants it: then folders lie on this iPhone.
    @ViewBuilder private var offline: some View {
        Text("setup.offline.text").multilineTextAlignment(.center)
        Button("setup.offline") {
            model.session?.turnOffline(true)
            model.isSettingUp = false
        }
        .buttonStyle(MainButtonStyle())
        Button("setup.offline.no") { model.isSettingUp = false }.accessibilityIdentifier("withoutOffline")
        Text("setup.later").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }

    private func decideLock(_ on: Bool) {
        model.lock.isEnabled = on
        hasLock = true
        doneIfNothingLeft()
    }

    /// Whoever scanned the QR code in the app has already answered for the camera; offline needs a code on the iPhone.
    private func doneIfNothingLeft() {
        if !asksForLock, hasCamera, !model.lock.isPossible { model.isSettingUp = false }
    }
}
