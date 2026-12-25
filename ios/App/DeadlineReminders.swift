import AblagoCore
import SwiftUI
@preconcurrency import UserNotifications

/// What the app says outside of itself: reminders of deadlines, planned on this iPhone, and the number on its icon.
/// Neither Apple nor anybody else learns of them. Unless the person wants the titles, they say only "A deadline is coming
/// up", without the letter or the amount, because they also show on the locked iPhone.
@Observable
final class DeadlineReminders {
    let isDemo: Bool
    /// Asked once. In the demo nothing is kept and iOS is never asked.
    private(set) var choice: Reminders.Choice {
        didSet { if !isDemo { UserDefaults.standard.set(choice.rawValue, forKey: Self.key) } }
    }
    /// Switched off for Ablago in the settings of iOS: the app cannot ask again, only lead there.
    private(set) var isDenied = false

    static let key = "reminders", titlesKey = "outsideTitles", badgeKey = "badge"

    /// "What Ablago shows outside the app": hints only, or with titles.
    var showsTitles: Bool { didSet { if !isDemo { UserDefaults.standard.set(showsTitles, forKey: Self.titlesKey) } } }
    private(set) var isCounting: Bool { didSet { if !isDemo { UserDefaults.standard.set(isCounting, forKey: Self.badgeKey) } } }
    var isOn: Bool { choice == .yes && !isDenied }

    init(isDemo: Bool) {
        self.isDemo = isDemo
        showsTitles = !isDemo && UserDefaults.standard.bool(forKey: Self.titlesKey)
        isCounting = !isDemo && UserDefaults.standard.bool(forKey: Self.badgeKey)
        choice = isDemo ? .open : UserDefaults.standard.string(forKey: Self.key).flatMap { Reminders.Choice(rawValue: $0) } ?? .open
    }

    private var center: UNUserNotificationCenter { .current() }

    /// "Yes, remind me": only now iOS asks for permission.
    func agree(_ tasks: [AblagoTask]) async {
        guard !isDemo else {
            choice = .yes
            return
        }
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        choice = allowed ? .yes : .no
        await plan(tasks)
    }

    /// "No thanks": never asked again; the settings of the app can still switch it on.
    func decline() {
        choice = .no
        Task { await plan([]) }
    }

    /// Each time the tasks are loaded: what was ticked off or moved goes away, the rest is planned afresh.
    func plan(_ tasks: [AblagoTask]) async {
        guard !isDemo else { return }
        let planned = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Reminders.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: planned)
        let status = await center.notificationSettings().authorizationStatus
        isDenied = status == .denied
        guard choice == .yes, status == .authorized || status == .provisional else { return }
        let text = FieldText(locale: .current, yes: "", no: "")
        let named = Dictionary(tasks.map { ($0.id, $0) }) { first, _ in first }
        for reminder in Reminders.plan(tasks) {
            let content = UNMutableNotificationContent()
            content.body = String(localized: "reminder.text")
            if showsTitles, let task = named[reminder.taskId], let date = task.date {
                content.title = content.body
                content.body = "\(task.text) · \(text.date(date))"
            }
            content.sound = .default
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
    }

    /// A task was ticked off: its reminder is no longer needed.
    func forget(_ taskId: String) {
        guard !isDemo else { return }
        center.removePendingNotificationRequests(withIdentifiers: [Reminders.prefix + taskId])
    }

    /// The iPhone is disconnected from this Ablago.
    func removeAll() {
        guard !isDemo else { return }
        Task {
            await plan([])
            await count(0)
        }
    }

    // MARK: The number on the icon

    /// The switch in the settings; iOS asks the first time.
    func count(_ on: Bool, _ number: Int) async {
        guard !isDemo else { return isCounting = on }
        isCounting = on ? (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false : false
        isDenied = await center.notificationSettings().authorizationStatus == .denied
        try? await center.setBadgeCount(isCounting ? number : 0)
    }

    func count(_ number: Int) async {
        guard !isDemo, isCounting else { return }
        try? await center.setBadgeCount(number)
    }
}

/// Asked once, on the start screen, when the first deadline is there. iOS asks only after "Yes".
struct ReminderQuestion: View {
    @Environment(Session.self) private var session

    var body: some View {
        if let task = Reminders.question(session.reminders.choice, session.tasks) {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label("reminder.found", systemImage: "bell").font(.footnote.bold()).foregroundStyle(Theme.taskText)
                    Text(verbatim: [task.text, session.due(task)].compactMap { $0 }.joined(separator: " · ")).font(.headline)
                    Text("reminder.ask").font(.subheadline)
                    Button("reminder.yes") { Task { await session.reminders.agree(session.tasks) } }
                        .buttonStyle(MainButtonStyle())
                        .accessibilityIdentifier("remind")
                    Button("reminder.no") { session.reminders.decline() }
                        .buttonStyle(.borderless)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(.vertical, 4)
                .listRowBackground(Theme.taskGround)
            }
        }
    }
}
