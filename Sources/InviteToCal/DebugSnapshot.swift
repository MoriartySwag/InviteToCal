#if DEBUG
import SwiftUI
import AppKit
import InviteCore

/// Debug builds only. Renders the panel to a PNG with made-up calendar events (no calendar access, no
/// clipboard), then quits.
///   INVITETOCAL_SNAPSHOT=/path/out.png   where to write
///   INVITETOCAL_SAMPLE=/path/sample.txt  message to read (omit for the empty paste box)
///   INVITETOCAL_DETAILS=1                show all details (⌘E)
///   INVITETOCAL_FIND=text                Find Event with this text, first result opened
///   INVITETOCAL_TOGGLE=n                 press ⌘E n times (animated, like the key)
///   INVITETOCAL_TOP=points               move the panel's top edge this high above the screen bottom
///   INVITETOCAL_REOPEN=1                 close and reopen the panel after reading
///   INVITETOCAL_CALENDAR=1               the menu bar calendar, "now" = Mon 28 Dec 2026 2:48 PM
///   INVITETOCAL_ICONS=/dir               also write the menu bar icons (normal, soon) as PNGs
///   INVITETOCAL_ALERT=1                  the meeting alerts: "now" = Mon 28 Dec 2026 2:56 PM, so the 3 PM
///                                        meeting (Meet link) is in 4 min and the 2:55 one is starting
///   INVITETOCAL_APPEARANCE=light|dark
enum DebugSnapshot {
    static var output: String? { env("INVITETOCAL_SNAPSHOT") }
    private static func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k] }

    @MainActor
    static func run(_ model: AppModel) async {
        guard let out = output else { exit(2) }
        switch env("INVITETOCAL_APPEARANCE") {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        model.accessAsked = true
        model.hasAccess = true   // the made-up events stand in for the calendar; nothing is saved
        model.calendars = [CalendarInfo(id: "work", title: "Work", color: RGB(r: 0.2, g: 0.5, b: 0.9), source: "iCloud"),
                           CalendarInfo(id: "home", title: "Home", color: RGB(r: 0.9, g: 0.6, b: 0.1), source: "iCloud")]
        model.calendarID = "work"
        model.fakeEvents = fakeEvents()
        model.allCalendars = model.calendars
        model.shownCalendarIDs = ["work", "home"]
        if let dir = env("INVITETOCAL_ICONS") {
            for (name, soon, dark) in [("icon-normal", false, false), ("icon-soon-light", true, false), ("icon-soon-dark", true, true)] {
                let img = MenuBarController.icon(date: Slot.date("2026-12-29", "09:00")!, soon: soon, dark: dark)
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 102, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                rep.size = img.size
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.9, alpha: 1)).setFill()
                NSRect(origin: .zero, size: img.size).fill()
                img.draw(in: NSRect(origin: .zero, size: img.size))
                NSGraphicsContext.restoreGraphicsState()
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
            }
        }
        if env("INVITETOCAL_ALERT") != nil {
            model.fakeEvents?.append(EventSnapshot(eventID: "12", title: "Weekly review with Northwind", start: Slot.date("2026-12-28", "14:55")!,
                                                   end: Slot.date("2026-12-28", "15:25")!, location: "https://zoom.us/j/84522319087",
                                                   calendarID: "work", calendarTitle: "Work", color: RGB(r: 0.2, g: 0.7, b: 0.35)))
            let center = AlertCenter.shared
            if env("INVITETOCAL_ALERT") == "timeline" {
                // Steps a fake clock through the afternoon and prints the banners at each step.
                let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
                for t in ["13:54:00", "13:55:05", "13:55:30", "13:59:00", "14:00:00", "14:30:00", "14:50:00",
                          "14:54:59", "14:55:00", "14:56:00", "14:58:00", "15:00:00", "15:04:00", "15:05:30", "15:10:30"] {
                    let p = t.split(separator: ":").map { Int($0)! }
                    center.frozenNow = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: p[2], of: Slot.date("2026-12-28", "00:00")!)
                    center.check()
                    let list = center.alerts.map { "\($0.kind.rawValue):\($0.event.title)" }.joined(separator: " + ")
                    print(t, list.isEmpty ? "-" : list)
                }
                model.fakeEvents?.append(EventSnapshot(eventID: "13", title: "Late call", start: Slot.date("2026-12-28", "15:30")!,
                                                       end: Slot.date("2026-12-28", "16:00")!, location: "https://meet.google.com/x",
                                                       calendarID: "work", calendarTitle: "Work"))
                model.calendarVersion += 1
                center.frozenNow = Slot.date("2026-12-28", "15:31")
                center.check()
                print("15:31 before deleting:", center.alerts.map(\.event.title))
                if let i = model.fakeEvents?.firstIndex(where: { $0.eventID == "13" }) { model.fakeEvents?.remove(at: i) }
                model.calendarVersion += 1
                center.check()
                print("after deleting it:", center.alerts.map(\.event.title))
                model.alertsOn = false
                center.check()
                print("alerts off:", center.alerts.count)
                exit(0)
            }
            center.frozenNow = Slot.date("2026-12-28", "14:56")
            center.check()
            try? await Task.sleep(for: .seconds(1))
            guard let view = AlertPanelController.shared.window?.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(3) }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            exit(0)
        }
        if env("INVITETOCAL_CALENDAR") != nil {
            let state = MenuBarController.shared.state
            state.frozenNow = Slot.date("2026-12-28", "14:48")
            state.now = state.frozenNow!
            CalendarPanelController.shared.show(below: nil)
            state.goToday()
            try? await Task.sleep(for: .seconds(1))
            guard let view = CalendarPanelController.shared.window?.contentView?.superview,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(3) }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            exit(0)
        }
        let panel = QuickPanelController.shared
        if let sample = env("INVITETOCAL_SAMPLE"), let text = try? String(contentsOfFile: sample, encoding: .utf8) {
            panel.read(text: text)
            try? await Task.sleep(for: .milliseconds(300))
            while model.reading { try? await Task.sleep(for: .milliseconds(200)) }
            if env("INVITETOCAL_DETAILS") != nil { panel.state.details = true }
            if env("INVITETOCAL_REOPEN") != nil {
                // Close, then open again as Spotlight would: the unfinished meeting should come back.
                panel.close()
                try? await Task.sleep(for: .milliseconds(300))
                panel.reopen()
            }
            if let y = env("INVITETOCAL_TOP").flatMap(Double.init), let w = panel.window {
                // Moves the panel's top edge to this height above the bottom of the screen, as a drag would.
                w.setFrameTopLeftPoint(NSPoint(x: w.frame.minX, y: (w.screen?.visibleFrame.minY ?? 0) + y))
            }
            if let n = env("INVITETOCAL_TOGGLE").flatMap(Int.init) {
                // Presses ⌘E n times, as the key does, with the panel on screen.
                for _ in 0..<n {
                    try? await Task.sleep(for: .milliseconds(600))
                    panel.state.toggleDetails()
                }
            }
        } else {
            panel.showPasteBox()
        }
        if let find = env("INVITETOCAL_FIND") {
            panel.showFind()
            panel.state.findQuery = find
            if let first = model.searchResults.first { model.openEditor(first) }
        }
        try? await Task.sleep(for: .seconds(1))
        guard let view = panel.window?.contentView?.superview,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(3) }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
        exit(0)
    }

    static func fakeEvents() -> [EventSnapshot] {
        func at(_ iso: String, _ t: String) -> Date { Slot.date(iso, t)! }
        let blue = RGB(r: 0.2, g: 0.5, b: 0.9)
        return [
            EventSnapshot(eventID: "1", title: "Team standup", start: at("2026-12-28", "09:30"), end: at("2026-12-28", "10:00"), calendarID: "work", calendarTitle: "Work", color: blue),
            EventSnapshot(eventID: "2", title: "Lunch with Asha", start: at("2026-12-28", "13:00"), end: at("2026-12-28", "14:00"), calendarID: "home", calendarTitle: "Home", color: RGB(r: 0.95, g: 0.55, b: 0.1)),
            EventSnapshot(eventID: "3", title: "Vendor demo", start: at("2026-12-28", "14:00"), end: at("2026-12-28", "15:00"), calendarID: "work", calendarTitle: "Work", color: blue),
            EventSnapshot(eventID: "10", title: "Office holiday (half day)", start: at("2026-12-28", "00:00"), end: at("2026-12-29", "00:00"), isAllDay: true, calendarID: "home", calendarTitle: "Home", color: RGB(r: 0.95, g: 0.55, b: 0.1)),
            EventSnapshot(eventID: "11", title: "Contoso – document wallet", start: at("2026-12-29", "14:30"), end: at("2026-12-29", "15:30"), location: "Room 201, Central Tower", calendarID: "work", calendarTitle: "Work", color: RGB(r: 0.2, g: 0.7, b: 0.35)),
            EventSnapshot(eventID: "4", title: "Review of Privacy Rules implementation", start: at("2026-12-28", "15:00"), end: at("2026-12-28", "16:00"), location: "https://meet.google.com/abc-defg-hij", notes: Tag.line, calendarID: "work", calendarTitle: "Work", color: blue),
            EventSnapshot(eventID: "5", title: "Privacy rules – internal prep", start: at("2026-12-28", "11:00"), end: at("2026-12-28", "12:00"), calendarID: "work", calendarTitle: "Work", color: blue),
            EventSnapshot(eventID: "6", title: "Budget sync", start: at("2026-12-30", "12:30"), end: at("2026-12-30", "13:30"), location: "Conference Room 2", calendarID: "work", calendarTitle: "Work", color: RGB(r: 0.65, g: 0.35, b: 0.85)),
            EventSnapshot(eventID: "7", title: "Cyber Security Audit – e-Services", start: at("2026-12-29", "11:00"), end: at("2026-12-29", "12:00"), notes: Tag.line, calendarID: "work", calendarTitle: "Work", color: blue),
            EventSnapshot(eventID: "8", title: "Weekly review", start: at("2027-01-04", "15:30"), end: at("2027-01-04", "16:30"), calendarID: "work", calendarTitle: "Work", color: blue),
        ]
    }
}
#endif
