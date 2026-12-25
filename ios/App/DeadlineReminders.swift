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

    static let key = "reminders", titlesKey = "outsideTitles", badgeKey = "badge", othersKey = "remindsOfOthers"

    /// The library that is open.
    @ObservationIgnored var active = ""
    /// What the libraries are called.
    @ObservationIgnored var names: [String: String] = [:]
    @ObservationIgnored private var tasks: [String: [AblagoTask]] = [:]
    @ObservationIgnored private var counts: [String: Int] = [:]

    /// "What Ablago shows outside the app": hints only, or with titles.
    var showsTitles: Bool { didSet { if !isDemo { UserDefaults.standard.set(showsTitles, forKey: Self.titlesKey) } } }
    private(set) var isCounting: Bool { didSet { if !isDemo { UserDefaults.standard.set(isCounting, forKey: Self.badgeKey) } } }
    /// Reminders and the number on the icon also count for the libraries that are not open.
    private(set) var remindsOfOthers: Bool { didSet { if !isDemo { UserDefaults.standard.set(remindsOfOthers, forKey: Self.othersKey) } } }
    var isOn: Bool { choice == .yes && !isDenied }

    init(isDemo: Bool) {
        self.isDemo = isDemo
        showsTitles = !isDemo && UserDefaults.standard.bool(forKey: Self.titlesKey)
        isCounting = !isDemo && UserDefaults.standard.bool(forKey: Self.badgeKey)
        remindsOfOthers = UserDefaults.standard.object(forKey: Self.othersKey) as? Bool ?? true
        choice = isDemo ? .open : UserDefaults.standard.string(forKey: Self.key).flatMap { Reminders.Choice(rawValue: $0) } ?? .open
    }

    private var center: UNUserNotificationCenter { .current() }

    /// "Yes, remind me": only now iOS asks for permission.
    func agree() async {
        guard !isDemo else {
            choice = .yes
            return
        }
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        choice = allowed ? .yes : .no
        await replan()
    }

    /// "No thanks": never asked again; the settings of the app can still switch it on.
    func decline() {
        choice = .no
        Task { await replan() }
    }

    /// Each time the tasks of a library are loaded: what was ticked off or moved goes away, the rest is planned afresh.
    func plan(_ tasks: [AblagoTask], of library: String) async {
        self.tasks[library] = tasks
        await replan()
    }

    /// What is planned for a library whose tasks are not loaded yet stays as it is.
    func replan() async {
        guard !isDemo else { return }
        let status = await center.notificationSettings().authorizationStatus
        isDenied = status == .denied
        let isWanted = choice == .yes && (status == .authorized || status == .provisional)
        let planned = await center.pendingNotificationRequests().map(\.identifier).filter { id in
            id.hasPrefix(Reminders.prefix) && (!isWanted || tasks.keys.contains { Reminders.belongs(id, to: $0) })
        }
        center.removePendingNotificationRequests(withIdentifiers: planned)
        guard isWanted else { return }
        for (library, tasks) in tasks where library == active || remindsOfOthers {
            await plan(tasks, in: library, most: Reminders.most / self.tasks.count)
        }
    }

    private func plan(_ tasks: [AblagoTask], in library: String, most: Int) async {
        let text = FieldText(locale: .current, yes: "", no: "")
        let named = Dictionary(tasks.map { ($0.id, $0) }) { first, _ in first }
        for reminder in Reminders.plan(tasks, in: library, most: most) {
            let content = UNMutableNotificationContent()
            content.body = String(localized: "reminder.text")
            if showsTitles, let task = named[reminder.taskId], let date = task.date {
                content.title = content.body
                if self.tasks.count > 1, let name = names[library] { content.subtitle = name }
                content.body = "\(task.text) · \(text.date(date))"
            }
            content.sound = .default
            // Only ids: what a tap opens. The text stays as chosen above.
            content.userInfo = [NotificationTaps.libraryKey: library]
            if let task = named[reminder.taskId] {
                content.userInfo[NotificationTaps.folderKey] = task.folderId
                content.threadIdentifier = library
            }
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
    }

    /// A task was ticked off: its reminder is no longer needed.
    func forget(_ taskId: String, of library: String) {
        tasks[library]?.removeAll { $0.id == taskId }
        guard !isDemo else { return }
        center.removePendingNotificationRequests(withIdentifiers: [Reminders.id(of: taskId, in: library)])
    }

    /// The iPhone is disconnected from this library.
    func forget(library: String) {
        guard !isDemo else { return }
        counts[library] = nil
        names[library] = nil
        Task {
            await plan([], of: library)
            tasks[library] = nil
            await showCount()
        }
    }

    // MARK: The number on the icon

    /// The switch in the settings; iOS asks the first time.
    func count(_ on: Bool) async {
        guard !isDemo else { return isCounting = on }
        isCounting = on ? (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false : false
        isDenied = await center.notificationSettings().authorizationStatus == .denied
        if isCounting { await showCount() } else { try? await center.setBadgeCount(0) }
    }

    func count(_ number: Int, of library: String) async {
        counts[library] = number
        await showCount()
    }

    private func showCount() async {
        guard !isDemo, isCounting else { return }
        try? await center.setBadgeCount(counts.reduce(0) { $0 + ($1.key == active || remindsOfOthers ? $1.value : 0) })
    }

    /// "Also from the other library".
    func remindOfOthers(_ on: Bool) async {
        remindsOfOthers = on
        await replan()
        await showCount()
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
                    Button("reminder.yes") { Task { await session.reminders.agree() } }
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
