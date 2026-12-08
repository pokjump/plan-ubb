import SwiftUI
import AppKit

@main
struct PlanUBBApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ScheduleStore()

    var body: some Scene {
        Window("Plan UBB", id: WindowOpener.mainID) {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 900, minHeight: 560)
                .registerWindowOpener()
                .onAppear { WindowOpener.shared.windowDidShow() }
                .onDisappear { WindowOpener.shared.windowDidClose() }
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
            MenuBarView().environmentObject(store).registerWindowOpener()
        } label: {
            MenuBarLabel().environmentObject(store).registerWindowOpener()
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().environmentObject(store)
        }
    }
}

@MainActor
final class WindowOpener {
    static let shared = WindowOpener()
    static let mainID = "main"

    var open: (() -> Void)?

    func showMain() {
        NSApp.setActivationPolicy(.regular)
        open?()
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidShow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidClose() {
        NSApp.setActivationPolicy(.accessory)
    }
}

private struct WindowOpenerRegistration: ViewModifier {
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            let action = openWindow
            WindowOpener.shared.open = { action(id: WindowOpener.mainID) }
        }
    }
}

extension View {
    func registerWindowOpener() -> some View { modifier(WindowOpenerRegistration()) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        Task { @MainActor in WindowOpener.shared.showMain() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { Task { @MainActor in WindowOpener.shared.showMain() } }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
