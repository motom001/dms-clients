import AblagoCore
import Foundation

extension OutboxStore {
    /// The folder that app and share extension have in common (`Config/*.entitlements`); nil when iOS does not give it.
    nonisolated static func shared(movingFrom old: URL? = nil) -> OutboxStore? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.ablago.clients.ios").map {
            OutboxStore(folder: $0.appending(path: "Outbox", directoryHint: .isDirectory), movingFrom: old)
        }
    }
}
