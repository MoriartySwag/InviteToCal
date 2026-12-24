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
        Button("Paste a Message…") { QuickPanelController.shared.showPasteBox() }
        Button("Open InviteToCal") { MainWindowController.shared.show() }
            .keyboardShortcut("e", modifiers: .command)
        if let u = model.lastUndo {
            Button("Undo: \(u.summary)") { model.undo() }
        }
        Divider()
        Toggle("Launch at Login", isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
        if let p = loginItem.problem { Text(p) }
        Divider()
        Button("Quit InviteToCal") { NSApp.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// True when macOS started the app as a login item; then it stays quietly in the menu bar.
    private var launchedAtLogin = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The launch Apple event says whether this is a login-item launch.
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        #if DEBUG
        if DebugSnapshot.output != nil {
            Task { await DebugSnapshot.run(AppModel.shared) }
            return
        }
        #endif
        LoginItem.shared.configureOnFirstRun()
        Task { await AppModel.shared.setUp() }

        // First run: the main window, so the app is easy to find. At login: nothing.
        // Any other launch (from Spotlight, Finder, Launchpad): the paste box.
        let key = "hasLaunchedBefore"
        if !UserDefaults.standard.bool(forKey: key) {
            UserDefaults.standard.set(true, forKey: key)
            MainWindowController.shared.show()
        } else if !launchedAtLogin {
            QuickPanelController.shared.showPasteBox()
        }
    }

    /// Opening the running app again (from Spotlight, Finder or the Dock) brings up the paste box.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if MainWindowController.shared.isVisible && NSApp.isActive {
            MainWindowController.shared.show()
        } else {
            QuickPanelController.shared.showPasteBox()
        }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
