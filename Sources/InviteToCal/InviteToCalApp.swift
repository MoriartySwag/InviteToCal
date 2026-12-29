import SwiftUI
import AppKit
import InviteCore

/// No windows and no Dock icon. Ways in: ⌃⌥Space (reads the clipboard), Spotlight (the paste box), and the
/// menu bar calendar.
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
    /// True when macOS started the app as a login item; then only the menu bar item appears.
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
        HotKey.shared.action = { QuickPanelController.shared.hotkey() }
        let ok = HotKey.shared.register()
        NSLog("InviteToCal: %@ %@", HotKey.display, ok ? "registered" : "is used by another app")
        MenuBarController.shared.install()
        Task {
            await AppModel.shared.setUp()
            MenuBarController.shared.refresh()
            AlertCenter.shared.start()
        }
        #if DEBUG
        if ProcessInfo.processInfo.environment["INVITETOCAL_CLICKTEST"] != nil {
            Task {
                try? await Task.sleep(for: .seconds(2))
                MenuBarController.shared.debugClick()
                for i in 1...4 {
                    try? await Task.sleep(for: .milliseconds(500))
                    let w = CalendarPanelController.shared.window
                    NSLog("clicktest %d: visible=%d frame=%@ active=%d key=%d", i, w?.isVisible == true ? 1 : 0,
                          NSStringFromRect(w?.frame ?? .zero), NSApp.isActive ? 1 : 0, w?.isKeyWindow == true ? 1 : 0)
                    if i == 3, let path = ProcessInfo.processInfo.environment["INVITETOCAL_CLICKTEST_PNG"],
                       let v = w?.contentView?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    }
                }
                exit(0)
            }
        }
        #endif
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
