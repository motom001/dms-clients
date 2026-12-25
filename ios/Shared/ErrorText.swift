import AblagoCore
import Foundation

/// Every error as a sentence that says why and what to do. Never contains the key.
func errorText(_ error: any Error) -> String {
    switch error {
    case ServerAddress.Problem.insecure: String(localized: "error.insecure")
    case is ServerAddress.Problem: String(localized: "error.address")
    case let error as AblagoError:
        switch error {
        case .offline: String(localized: "error.offline")
        case .unreachable: String(localized: "error.unreachable")
        case .untrustedCertificate: String(localized: "error.certificate")
        case .redirected: String(localized: "error.redirected")
        case .notAblago: String(localized: "error.notAblago")
        case .disconnected: String(localized: "error.disconnected")
        case .forbidden(let message): message ?? String(localized: "error.forbidden")
        case .notFound: String(localized: "error.notFound")
        case .tooLarge: String(localized: "error.tooLarge")
        case .tooMany: String(localized: "error.tooMany")
        case .pairingUnknown: String(localized: "error.pairingUnknown")
        case .invitationUsed: String(localized: "error.invitationUsed")
        case .invitationExpired: String(localized: "error.invitationExpired")
        case .tooOld: String(localized: "error.tooOld")
        case .server(_, let message): message ?? String(localized: "error.server")
        }
    default: String(localized: "error.other")
    }
}
