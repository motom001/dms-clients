import AblagoCore
import Foundation

/// Hands files to iOS, which carries on sending them when the app is left or the iPhone is locked. When one is through,
/// iOS wakes the app for a moment. That works without the key and without a `Session`: all it changes is the store.
///
/// Such an upload would follow a redirect, unlike `HTTPTransport`. Right before it, the same address has answered without
/// one, and an answer from another address does not count as arrived.
final class Uploads {
    static let shared = Uploads()
    static let identifier = "app.ablago.clients.ios.uploads"

    nonisolated enum Outcome: Sendable {
        case arrived
        /// nil: iOS stopped it, for example because the person closed the app in the app switcher.
        case stopped(AblagoError?)
    }

    /// Where letters wait. Without the common folder they stay in the one of the app.
    let store: OutboxStore
    /// One for each library. Each knows its own letters and passes over the others.
    var onOutcome: [String: (UUID, Outcome) -> Void] = [:]

    private let session: URLSession
    private var hasDeliveredEvents = false

    private init() {
        let own = URL.applicationSupportDirectory.appending(path: "Outbox", directoryHint: .isDirectory)
        store = OutboxStore.shared(movingFrom: own) ?? OutboxStore(folder: own)

        let configuration = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        // iOS itself waits and tries again for this long. After that the letter waits in the app like any other.
        configuration.timeoutIntervalForResource = 4 * 60 * 60
        let listener = UploadListener()
        session = URLSession(configuration: configuration, delegate: listener, delegateQueue: .main)
        listener.onEnd = { [weak self] id, outcome in self?.ended(id, outcome) }
        listener.onAllDelivered = { [weak self] in self?.hasDeliveredEvents = true }
    }

    func start(_ request: URLRequest, file: URL, for id: UUID) {
        let task = session.uploadTask(with: request, fromFile: file)
        task.taskDescription = id.uuidString
        task.resume()
    }

    /// Letters iOS is still sending, also from before the app was started.
    func running() async -> Set<UUID> {
        Set(await session.allTasks.filter { $0.state != .completed }.compactMap { $0.taskDescription.flatMap(UUID.init) })
    }

    func cancel(_ id: UUID) async {
        for task in await session.allTasks where task.taskDescription == id.uuidString { task.cancel() }
    }

    /// iOS has started the app because uploads have ended: stay awake until all of them are noted.
    func deliverEvents() async {
        for _ in 0..<100 where !hasDeliveredEvents { try? await Task.sleep(for: .milliseconds(200)) }
        hasDeliveredEvents = false
    }

    private func ended(_ id: UUID, _ outcome: Outcome) {
        switch outcome {
        case .arrived: store.remove(id)
        case .stopped(let problem):
            if let problem, var delivery = store.delivery(id) {
                delivery.failed(with: problem)
                try? store.update(delivery)
            }
        }
        onOutcome.values.forEach { $0(id, outcome) }
    }
}

/// The delegate, called on the main queue.
private nonisolated final class UploadListener: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    // Set once right after creating and only used on the main queue, like `answers`.
    var onEnd: (@MainActor (UUID, Uploads.Outcome) -> Void)?
    var onAllDelivered: (@MainActor () -> Void)?
    private var answers: [Int: Data] = [:]

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        // Only the sentence of an error is of interest.
        if answers[dataTask.taskIdentifier, default: Data()].count < 64 * 1024 { answers[dataTask.taskIdentifier, default: Data()].append(data) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let answer = answers.removeValue(forKey: task.taskIdentifier) ?? Data()
        guard let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        let outcome: Uploads.Outcome
        if let error {
            let code = (error as? URLError)?.code
            outcome = .stopped(code == .cancelled ? nil : HTTPTransport.meaning(of: code ?? .unknown))
        } else if let response = task.response as? HTTPURLResponse, response.url?.host == task.originalRequest?.url?.host {
            if let problem = AblagoClient.uploadProblem(response.statusCode, answer) { outcome = .stopped(problem) } else { outcome = .arrived }
        } else {
            outcome = .stopped(.redirected)
        }
        MainActor.assumeIsolated { onEnd?(id, outcome) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated { onAllDelivered?() }
    }
}
