import SwiftUI
import AppKit
import InviteCore

@main
struct InviteToCalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @StateObject private var loginItem = LoginItem.shared

    var body: some Scene {
        MenuBarExtra("InviteToCal", systemImage: "calendar.badge.plus") {
            MenuBarMenu(model: model, loginItem: loginItem)
        }
    }
}

struct MenuBarMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject var loginItem: LoginItem

    var body: some View {
        Button("Add from Clipboard") { QuickPanelController.shared.show() }
            .keyboardShortcut(.space, modifiers: [.control, .option])
        Button("Open InviteToCal") { MainWindowController.shared.show() }
            .keyboardShortcut("e", modifiers: .command)
        if let u = model.lastUndo {
            Button("Undo: \(u.summary)") { model.undo() }
        }
        Divider()
        Toggle("Launch at Login", isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
        if let p = loginItem.problem { Text(p) }
        if !HotKey.shared.isRegistered { Text("\(HotKey.display) is used by another app") }
        Divider()
        Button("Quit InviteToCal") { NSApp.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        #if DEBUG
        if DebugSnapshot.output != nil {
            Task { await DebugSnapshot.run(AppModel.shared) }
            return
        }
        #endif
        HotKey.shared.action = { QuickPanelController.shared.show() }
        HotKey.shared.register()
        LoginItem.shared.configureOnFirstRun()
        Task { await AppModel.shared.setUp() }

        // First run: show the main window so the app is easy to find. Later launches stay in the menu bar.
        let key = "hasLaunchedBefore"
        if !UserDefaults.standard.bool(forKey: key) {
            UserDefaults.standard.set(true, forKey: key)
            MainWindowController.shared.show()
        }
    }

    /// Opening the app again (from Spotlight, Finder or the Dock) brings up the paste panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if MainWindowController.shared.isVisible && NSApp.isActive {
            MainWindowController.shared.show()
        } else {
            QuickPanelController.shared.show()
        }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
