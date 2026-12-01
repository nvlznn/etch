import BackgroundTasks
import Combine
import CoreData
import SwiftData
import UIKit
import UserNotifications
import WidgetKit

extension Notification.Name {
    /// Posted when the user opens Etch from a reminder: `RootView` shows the start page.
    static let openStartPage = Notification.Name("openStartPage")
}

/// Keeps the pending habit reminders in step with the store, and answers taps on them.
///
/// Every change to the store (a check-in, an edit, an archive, a sync from iCloud) reschedules
/// reminders, so there's no need to remember to do it at each call site.
@MainActor
final class ReminderSync: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderSync()
    static let refreshTask = "dev.noky.etch.reminders"

    /// The app's store, set by `EtchApp` whenever it opens one.
    var container: ModelContainer?

    private var pending: Task<Void, Never>?
    private var observers: Set<AnyCancellable> = []

    private override init() {
        super.init()
        let center = NotificationCenter.default
        center.publisher(for: ModelContext.didSave)
            .merge(with: center.publisher(for: .NSPersistentStoreRemoteChange))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &observers)
    }

    /// Registers the Done button and takes over reminder taps. Call once at launch.
    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories(Reminders.categories)
    }

    /// Reschedules shortly, folding a burst of saves into one pass.
    func refresh() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await rescheduleNow()
        }
    }

    func rescheduleNow() async {
        guard let container else { return }
        await Reminders.reschedule(in: ModelContext(container))
    }

    /// Asks iOS to wake Etch now and then to top up reminders the user hasn't opened the app for.
    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = .now.addingTimeInterval(12 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Shows a reminder even while Etch is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let habitID = info[Reminders.habitKey] as? String
        let day = (info[Reminders.dayKey] as? Int).flatMap(Day.init(yyyyMMdd:))
        let action = response.actionIdentifier
        await MainActor.run {
            switch action {
            case Reminders.doneAction:
                if let habitID, let day { checkIn(habitID: habitID, on: day) }
            case UNNotificationDefaultActionIdentifier:
                NotificationCenter.default.post(name: .openStartPage, object: nil)
            default:
                break
            }
        }
    }

    /// Marks the habit done on the reminder's own day, even if Done is tapped after midnight.
    private func checkIn(habitID: String, on day: Day) {
        guard let id = HabitID.decode(habitID) else { return }
        // Launched in the background just for this tap, the app may not have opened its store yet.
        let usesAppStore = container != nil
        guard let container = container ?? (try? Store.makeContainer()) else { return }
        let context = usesAppStore ? container.mainContext : ModelContext(container)

        var match = FetchDescriptor<Habit>(predicate: #Predicate { $0.persistentModelID == id })
        match.fetchLimit = 1
        guard let habit = try? context.fetch(match).first, !habit.isArchived else { return }
        habit.setDone(true, on: day)
        try? context.save()
        if !usesAppStore { Store.noteWidgetEdit() }
        WidgetCenter.shared.reloadAllTimelines()
        Task { await Reminders.reschedule(in: context) }
    }
}

/// Hooks `ReminderSync` up as the notification delegate before any reminder response arrives.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        ReminderSync.shared.start()
        return true
    }
}
