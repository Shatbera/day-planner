import OSLog
import SwiftData
import SwiftUI

@main
struct DayPlannerApp: App {
    @State private var container: ModelContainer?
    @State private var couldNotOpenStore = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let container {
                    PlannerView(referenceDate: testReferenceDate)
                        .modelContainer(container)
                } else if couldNotOpenStore {
                    ContentUnavailableView {
                        Label("Couldn’t Open Your Plan", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text("Your saved data hasn’t been removed. Try opening it again.")
                    } actions: {
                        Button("Try Again", action: openStore)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ProgressView("Opening your plan…")
                }
            }
            #if DEBUG
            .preferredColorScheme(testColorScheme)
            #endif
            .tint(PlannerTheme.accent)
            .task { openStore() }
        }
    }

    private var testReferenceDate: Date? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing"),
           let value = ProcessInfo.processInfo.environment["DAY_PLANNER_TEST_DATE"],
           let timestamp = TimeInterval(value) {
            return Date(timeIntervalSince1970: timestamp)
        }
        #endif
        return nil
    }

    #if DEBUG
    private var testColorScheme: ColorScheme? {
        switch ProcessInfo.processInfo.environment["DAY_PLANNER_TEST_APPEARANCE"] {
        case "Dark": .dark
        case "Light": .light
        default: nil
        }
    }
    #endif

    private func openStore() {
        guard container == nil else { return }
        do {
            #if DEBUG
            let inMemory = ProcessInfo.processInfo.arguments.contains("-ui-testing")
            #else
            let inMemory = false
            #endif
            container = try PlannerPersistence.makeContainer(inMemory: inMemory)
            couldNotOpenStore = false
        } catch {
            Logger(subsystem: "com.shatbera.dayplanner", category: "Persistence")
                .error("Could not open planner store: \(error.localizedDescription)")
            couldNotOpenStore = true
        }
    }
}

