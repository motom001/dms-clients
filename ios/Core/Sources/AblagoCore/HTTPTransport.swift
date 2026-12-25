import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The real connection. Keeps nothing on disk and never follows a redirect: letters and key go to the confirmed address only.
public final class HTTPTransport: NSObject, Transport, URLSessionTaskDelegate, @unchecked Sendable {
    public static let shared = HTTPTransport()

    // Set once in init and only read afterwards.
    private var session: URLSession!

    override private init() {
        super.init()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AblagoError.notAblago }
            return (data, http.statusCode)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw Self.meaning(of: error.code)
        }
    }

    public func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    public static func meaning(of code: URLError.Code) -> AblagoError {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff: .offline
        case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .secureConnectionFailed: .untrustedCertificate
        default: .unreachable
        }
    }
}
