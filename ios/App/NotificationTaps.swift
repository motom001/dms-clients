import SwiftUI
@preconcurrency import UserNotifications

/// A tapped reminder of a deadline opens its folder in "To do", in the library it belongs to.
/// iOS may hand over the tap before the libraries are open, so it waits here until someone takes it.
final class NotificationTaps: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationTaps()
    nonisolated static let libraryKey = "library", folderKey = "folder"

    struct Tap: Equatable {
        let library: String
        let folder: String
    }

    /// Set by the app once it can open folders; a tap that came earlier is handed over right then.
    var onTap: ((Tap) -> Void)? {
        didSet {
            guard let pending, let onTap else { return }
            self.pending = nil
            onTap(pending)
        }
    }
    private var pending: Tap?

    /// Before the app has finished starting, or the first tap is lost.
    func listen() { UNUserNotificationCenter.current().delegate = self }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let folder = info[Self.folderKey] as? String else { return }
        let library = info[Self.libraryKey] as? String ?? ""
        await MainActor.run { self.hand(Tap(library: library, folder: folder)) }
    }

    /// While the app is open the reminder shows as a banner too.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    private func hand(_ tap: Tap) {
        if let onTap { onTap(tap) } else { pending = tap }
    }
}
