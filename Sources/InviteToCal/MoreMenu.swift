import AppKit
import SwiftUI
import InviteCore

/// The ⋯ menu, shared by the paste box and the menu bar calendar.
struct MoreMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject var login: LoginItem

    var body: some View {
        Menu {
            Button("Add Meeting from Clipboard") { QuickPanelController.shared.hotkey() }
                .keyboardShortcut(.space, modifiers: [.control, .option])
            Button("Paste a Message") { QuickPanelController.shared.showPasteBox() }
                .keyboardShortcut("n", modifiers: .command)
            Button("Find Event…") { QuickPanelController.shared.showFind() }
                .keyboardShortcut("f", modifiers: .command)
            if let u = model.lastUndo {
                Button("Undo: \(u.summary)") { model.undo() }
            }
            Divider()
            Menu("Add New Meetings To") {
                ForEach(model.calendars) { c in
                    Button { model.calendarID = c.id } label: {
                        Label { Text(c.title + (c.id == model.calendarID ? "  ✓" : "")) } icon: { colorDot(c.color, size: 10) }
                    }
                }
            }
            .disabled(model.calendars.isEmpty)
            Menu("Calendars in Menu Bar") {
                ForEach(model.allCalendars) { c in
                    Toggle(isOn: Binding(get: { model.shownCalendarIDs.contains(c.id) }, set: { _ in model.toggleShown(c.id) })) {
                        Text(c.source.isEmpty ? c.title : "\(c.title) (\(c.source))")
                    }
                }
            }
            .disabled(model.allCalendars.isEmpty)
            Menu("Meeting Alerts") {
                Toggle("On", isOn: $model.alertsOn)
                Button("Show Sample Alerts") { AlertCenter.shared.showSamples() }
            }
            Toggle("Launch at Login", isOn: Binding(get: { login.isOn }, set: { login.set($0) }))
            if !HotKey.shared.isRegistered {
                Text("\(HotKey.display) is used by another app")
            }
            Divider()
            Button("Quit InviteToCal") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(login.problem ?? model.modelProblem ?? "More")
    }
}
