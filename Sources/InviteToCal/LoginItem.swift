import ServiceManagement
import SwiftUI

/// Launch at login, using SMAppService (shows up in System Settings > General > Login Items).
@MainActor
final class LoginItem: ObservableObject {
    static let shared = LoginItem()

    @Published private(set) var isOn = false
    @Published private(set) var problem: String?

    private let firstRunKey = "loginItemConfigured"

    init() { refresh() }

    func refresh() {
        switch SMAppService.mainApp.status {
        case .enabled: isOn = true; problem = nil
        case .requiresApproval: isOn = false; problem = "Approve InviteToCal in System Settings > General > Login Items."
        default: isOn = false
        }
    }

    /// Turns launch at login on the first time the app runs (chosen during setup). The ⋯ menu can turn it off.
    func configureOnFirstRun() {
        guard !UserDefaults.standard.bool(forKey: firstRunKey) else { refresh(); return }
        UserDefaults.standard.set(true, forKey: firstRunKey)
        set(true)
    }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch {
            problem = "Could not change launch at login: \(error.localizedDescription)"
        }
        refresh()
    }
}
