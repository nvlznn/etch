import SwiftData
import SwiftUI
import WidgetKit

@main
struct EtchApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var container: ModelContainer
    /// The last widget edit this app has loaded; see `Store.widgetEdit`.
    @State private var seenWidgetEdit = Store.widgetEdit
    @State private var purchases = Purchases()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let container = EtchApp.makeContainer()
        _container = State(initialValue: container)
        ReminderSync.shared.container = container
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // A fresh container means fresh views: nothing may hold models from the old one.
                .id(ObjectIdentifier(container))
                .preferredColorScheme(.dark)
                .tint(.white)
                .environment(purchases)
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // A check-in made from a widget went straight to the store; reload to see it.
                if Store.widgetEdit != seenWidgetEdit {
                    seenWidgetEdit = Store.widgetEdit
                    container = EtchApp.makeContainer()
                    ReminderSync.shared.container = container
                }
                // Catch up on days that passed, a new time zone or a changed day-end hour.
                ReminderSync.shared.refresh()
            case .background:
                WidgetCenter.shared.reloadAllTimelines()
                ReminderSync.shared.scheduleBackgroundRefresh()
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(ReminderSync.refreshTask)) {
            // Tops up reminders for someone who hasn't opened Etch in a while.
            await ReminderSync.shared.rescheduleNow()
            await ReminderSync.shared.scheduleBackgroundRefresh()
        }
    }

    private static func makeContainer() -> ModelContainer {
        var inMemory = false
        #if DEBUG
        inMemory = DebugLaunch.inMemory || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #endif

        if !inMemory { Store.moveIntoAppGroupIfNeeded() }
        do {
            let container = try Store.makeContainer(inMemory: inMemory)
            #if DEBUG
            DebugLaunch.seedIfRequested(container.mainContext)
            #endif
            return container
        } catch {
            fatalError("Could not open the habit store: \(error)")
        }
    }
}
