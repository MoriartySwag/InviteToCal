import SwiftUI
import AppKit
import InviteCore

/// No windows, no Dock icon, no menu bar item: the app is the panel opened from Spotlight.
@main
struct InviteToCalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // SwiftUI needs a scene; this one is never shown.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// True when macOS started the app as a login item; then it waits quietly for Spotlight.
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
        if !launchedAtLogin {
            QuickPanelController.shared.showPasteBox()
        }
    }

    /// Opening the running app again (from Spotlight or Finder): the unfinished meeting if it was left less
    /// than five minutes ago, otherwise an empty paste box.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        QuickPanelController.shared.reopen()
        return false
    }

    /// The panel hides when another app becomes active.
    func applicationDidResignActive(_ notification: Notification) {
        if QuickPanelController.shared.window != nil { QuickPanelController.shared.noteHidden() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
