#if DEBUG
import SwiftUI
import AppKit
import InviteCore

/// Debug builds only. With INVITETOCAL_SNAPSHOT=/path/out.png and INVITETOCAL_SAMPLE=/path/sample.txt,
/// reads the sample with made-up calendar events (no calendar access), saves a PNG of the window, and quits.
enum DebugSnapshot {
    static var output: String? { ProcessInfo.processInfo.environment["INVITETOCAL_SNAPSHOT"] }

    /// INVITETOCAL_PANEL=1 snapshots the panel instead of the main window; INVITETOCAL_PANEL=paste shows the empty paste box.
    static var panel: Bool { ProcessInfo.processInfo.environment["INVITETOCAL_PANEL"] != nil }

    @MainActor
    static func run(_ model: AppModel) async {
        guard let out = output, let sample = ProcessInfo.processInfo.environment["INVITETOCAL_SAMPLE"],
              let text = try? String(contentsOfFile: sample, encoding: .utf8) else { exit(2) }
        switch ProcessInfo.processInfo.environment["INVITETOCAL_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        model.accessAsked = true
        model.hasAccess = false
        model.calendars = [CalendarInfo(id: "work", title: "Work", color: RGB(r: 0.2, g: 0.5, b: 0.9), source: "iCloud"),
                           CalendarInfo(id: "home", title: "Home", color: RGB(r: 0.9, g: 0.6, b: 0.1), source: "iCloud")]
        model.calendarID = "work"
        model.fakeEvents = fakeEvents()
        if panel {
            // Uses the sample text, not the real clipboard.
            if ProcessInfo.processInfo.environment["INVITETOCAL_PANEL"] == "paste" {
                QuickPanelController.shared.showPasteBox()
                try? await Task.sleep(for: .seconds(0.8))
                let target = QuickPanelController.shared.window
                guard let view = target?.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(3) }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                exit(0)
            }
            QuickPanelController.shared.read(text: text)
            while model.reading || model.drafts.isEmpty && model.status.hasPrefix("Reading") { try? await Task.sleep(for: .milliseconds(200)) }
            try? await Task.sleep(for: .seconds(0.5))
            while model.reading { try? await Task.sleep(for: .milliseconds(200)) }
        } else {
            MainWindowController.shared.show()
            model.pasted = text
            await model.read()
        }
        if ProcessInfo.processInfo.environment["INVITETOCAL_EDIT"] != nil { model.draft?.editing = true }
        if ProcessInfo.processInfo.environment["INVITETOCAL_EMPTY"] != nil { model.clear() }
        if let find = ProcessInfo.processInfo.environment["INVITETOCAL_FIND"] {
            model.searchResults = model.fakeEvents!.filter { $0.title.lowercased().contains(find.lowercased()) }
            model.searchText = find
            model.searchResults = model.fakeEvents!.filter { $0.title.lowercased().contains(find.lowercased()) }
            if let first = model.searchResults.first { model.openEditor(first) }
        }
        try? await Task.sleep(for: .seconds(1.5))
        let target = panel ? QuickPanelController.shared.window : MainWindowController.shared.nsWindow
        guard let window = target, let view = window.contentView?.superview else { exit(3) }
        let rect = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { exit(3) }
        view.cacheDisplay(in: rect, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
        exit(0)
    }

    static func fakeEvents() -> [EventSnapshot] {
        func at(_ iso: String, _ t: String) -> Date { Slot.date(iso, t)! }
        let grey = RGB(r: 0.4, g: 0.6, b: 0.9)
        return [
            EventSnapshot(eventID: "1", title: "Team standup", start: at("2026-12-28", "09:30"), end: at("2026-12-28", "10:00"), calendarID: "work", calendarTitle: "Work", color: grey),
            EventSnapshot(eventID: "2", title: "Lunch with Asha", start: at("2026-12-28", "13:00"), end: at("2026-12-28", "14:00"), calendarID: "home", calendarTitle: "Home", color: grey),
            EventSnapshot(eventID: "3", title: "Vendor demo", start: at("2026-12-28", "14:00"), end: at("2026-12-28", "15:00"), calendarID: "work", calendarTitle: "Work", color: grey),
            EventSnapshot(eventID: "4", title: "Review of Privacy Rules implementation", start: at("2026-12-28", "15:00"), end: at("2026-12-28", "16:00"), notes: Tag.line, calendarID: "work", calendarTitle: "Work", color: grey),
            EventSnapshot(eventID: "5", title: "Privacy rules – internal prep", start: at("2026-12-28", "11:00"), end: at("2026-12-28", "12:00"), calendarID: "work", calendarTitle: "Work", color: grey),
            EventSnapshot(eventID: "6", title: "Budget sync", start: at("2026-12-30", "12:30"), end: at("2026-12-30", "13:30"), calendarID: "work", calendarTitle: "Work", color: grey),
            EventSnapshot(eventID: "7", title: "Cyber Security Audit – e-Services", start: at("2026-12-29", "11:00"), end: at("2026-12-29", "12:00"), notes: Tag.line, calendarID: "work", calendarTitle: "Work", color: grey),
            EventSnapshot(eventID: "8", title: "Weekly review", start: at("2027-01-04", "15:30"), end: at("2027-01-04", "16:30"), calendarID: "work", calendarTitle: "Work", color: grey),
            EventSnapshot(eventID: "9", title: "Holiday", start: at("2027-01-04", "00:00"), end: at("2027-01-05", "00:00"), isAllDay: true, calendarID: "home", calendarTitle: "Home", color: grey),
        ]
    }
}
#endif
