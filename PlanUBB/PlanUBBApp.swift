import SwiftUI

@main
struct PlanUBBApp: App {
    @StateObject private var store = ScheduleStore()

    var body: some Scene {
        WindowGroup("Plan UBB", id: "main") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 900, minHeight: 560)
        }
        .defaultSize(width: 1280, height: 780)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Odśwież") { Task { await store.refresh() } }.keyboardShortcut("r")
                Button("Dziś") { store.goToToday() }.keyboardShortcut("t")
                Button("Poprzedni tydzień") { store.shiftWeek(-1) }.keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Następny tydzień") { store.shiftWeek(1) }.keyboardShortcut(.rightArrow, modifiers: .command)
            }
        }

        MenuBarExtra {
            MenuBarView().environmentObject(store)
        } label: {
            MenuBarLabel().environmentObject(store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environmentObject(store)
        }
    }
}
