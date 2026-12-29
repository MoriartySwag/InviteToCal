import AppKit
import Combine
import SwiftUI
import InviteCore

/// What the menu bar calendar shows: the selected day (and the day after) and the time used for
/// "in 12 min", past and upcoming.
@MainActor
final class CalendarState: ObservableObject {
    @Published var now = Date()
    @Published var selected = Calendar.current.startOfDay(for: .now)
    @Published var agendaHeight: CGFloat = 0
    /// Debug snapshots only: a fixed "now".
    var frozenNow: Date?

    var today: Date { Calendar.current.startOfDay(for: now) }

    func move(days: Int) {
        selected = Calendar.current.date(byAdding: .day, value: days, to: selected) ?? selected
    }

    func goToday() { selected = today }
}

/// The menu bar item: a small calendar showing today's date. It turns orange from 15 minutes before
/// an event in the shown calendars until it starts. Clicking it opens the calendar panel.
@MainActor
final class MenuBarController: NSObject {
    static let shared = MenuBarController()
    static let soonWindow: TimeInterval = 15 * 60

    let state = CalendarState()
    private var item: NSStatusItem?
    private var timer: Timer?
    private var watches: [AnyCancellable] = []
    private var shownDay = -1
    private var shownSoon: Bool?
    private var shownDark: Bool?

    func install() {
        guard item == nil else { return }
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        it.button?.target = self
        it.button?.action = #selector(toggle)
        it.button?.setAccessibilityLabel("InviteToCal calendar")
        item = it
        refresh()

        // Every 15 seconds: the icon changes colour at most 15 s after the 15-minute mark.
        let t = Timer(timeInterval: 15, repeats: true) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { MenuBarController.shared.refresh() } }
        }
        t.tolerance = 3
        RunLoop.main.add(t, forMode: .common)
        timer = t

        let model = AppModel.shared
        watches = [
            model.$calendarVersion.receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() },
            model.$shownCalendarIDs.receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() },
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
                .receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() },
        ]
    }

    /// Updates the time, the date in the icon and its colour.
    func refresh() {
        let previousToday = state.today
        state.now = state.frozenNow ?? Date()
        // A new day while the panel is closed: show the new today next time.
        if state.today != previousToday && !CalendarPanelController.shared.isVisible { state.goToday() }

        let next = soonEvent()
        let day = Calendar.current.component(.day, from: state.now)
        let soon = next != nil
        let dark = item?.button?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // Redraw only when something in the icon changes; the 15-second refresh also catches a switch
        // between a light and a dark menu bar.
        if day != shownDay || soon != shownSoon || (soon && dark != shownDark) {
            item?.button?.image = Self.icon(date: state.now, soon: soon, dark: dark)
            shownDay = day
            shownSoon = soon
            shownDark = dark
        }
        if let next {
            let mins = max(1, Int((next.start.timeIntervalSince(state.now) / 60).rounded(.up)))
            item?.button?.toolTip = "\(next.title) in \(mins) min"
        } else {
            item?.button?.toolTip = state.now.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }

    /// The first timed event in the shown calendars that starts within 15 minutes.
    func soonEvent() -> EventSnapshot? {
        let now = state.now
        let days = [now, Calendar.current.date(byAdding: .day, value: 1, to: now)!]
        return days.flatMap { AppModel.shared.shownEvents(on: $0) }
            .filter { !$0.isAllDay }
            .first { let d = $0.start.timeIntervalSince(now); return d > 0 && d <= Self.soonWindow }
    }

    #if DEBUG
    func debugClick() {
        NSLog("clicktest: item=%d button=%d action=%@ window=%@", item == nil ? 0 : 1, item?.button == nil ? 0 : 1,
              item?.button?.action.map(NSStringFromSelector) ?? "nil", NSStringFromRect(item?.button?.window?.frame ?? .zero))
        item?.button?.performClick(nil)
    }
    #endif

    @objc private func toggle() {
        refresh()
        CalendarPanelController.shared.toggle(below: item?.button)
    }

    /// The weekday ("TUE") above the day number, no frame. Normal: a template image, so macOS colours it
    /// for the menu bar. Soon: the weekday is orange, so the image carries its own colours and the number is
    /// drawn for the menu bar's appearance (`dark`).
    static func icon(date: Date, soon: Bool, dark: Bool) -> NSImage {
        let day = "\(Calendar.current.component(.day, from: date))" as NSString
        let f = DateFormatter()
        f.dateFormat = "EEE"
        let weekday = f.string(from: date).uppercased() as NSString
        let size = NSSize(width: 20, height: 17)
        let img = NSImage(size: size, flipped: false) { _ in
            let ink: NSColor = soon ? (dark ? .white : NSColor(white: 0.1, alpha: 1)) : .black
            let top: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 5.6, weight: .bold),
                .kern: 0.35,
                .foregroundColor: soon ? NSColor.systemOrange : ink.withAlphaComponent(0.75),
            ]
            let num: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: ink,
            ]
            let ws = weekday.size(withAttributes: top)
            weekday.draw(at: NSPoint(x: (size.width - ws.width) / 2 + 0.2, y: size.height - ws.height + 0.6), withAttributes: top)
            let ns = day.size(withAttributes: num)
            day.draw(at: NSPoint(x: (size.width - ns.width) / 2, y: -1.2), withAttributes: num)
            return true
        }
        img.isTemplate = !soon
        return img
    }
}

// MARK: - Panel

@MainActor
final class CalendarPanelController: NSObject {
    static let shared = CalendarPanelController()
    static let width: CGFloat = 320

    private var panel: CalendarPanel?
    private var wantedHeight: CGFloat = 0
    private var outsideClicks: Any?

    var window: NSWindow? { panel }
    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle(below button: NSStatusBarButton?) {
        if isVisible { close() } else { show(below: button) }
    }

    func show(below button: NSStatusBarButton?) {
        makePanel()
        QuickPanelController.shared.closeForOtherPanel()
        let state = MenuBarController.shared.state
        state.goToday()
        guard let p = panel else { return }
        if let b = button, let w = b.window {
            // Under the menu bar item, kept on screen.
            let f = w.frame
            let screen = w.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
            let x = min(max(f.midX - Self.width / 2, screen.minX + 8), screen.maxX - Self.width - 8)
            p.setFrameTopLeftPoint(NSPoint(x: x, y: f.minY - 6))
        } else if let screen = NSScreen.main?.visibleFrame {
            p.setFrameTopLeftPoint(NSPoint(x: screen.midX - Self.width / 2, y: screen.maxY - 6))
        }
        // Shown without activating the app: macOS may refuse to activate an app from a menu bar click, and
        // the panel would then hide at once. A non-activating panel can still be key, so the keys work.
        p.orderFrontRegardless()
        p.makeKey()
        // Close on a click anywhere outside the app, like a menu.
        if outsideClicks == nil {
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { CalendarPanelController.shared.close() } }
            }
        }
    }

    func close() {
        panel?.orderOut(nil)
        if let m = outsideClicks { NSEvent.removeMonitor(m) }
        outsideClicks = nil
    }

    private func makePanel() {
        guard panel == nil else { return }
        let root = CalendarRoot(model: AppModel.shared, state: MenuBarController.shared.state, login: LoginItem.shared)
        let host = NSHostingController(rootView: root)
        // As with the paste box, SwiftUI does not size the window; fit(height:) does, outside layout.
        host.sizingOptions = []
        let p = CalendarPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300),
                              styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        p.contentViewController = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        panel = p
    }

    func fit(height: CGFloat) {
        wantedHeight = ceil(height)
        DispatchQueue.main.async { [weak self] in
            guard let self, let p = self.panel, self.wantedHeight > 0,
                  abs(p.frame.height - self.wantedHeight) > 0.5 else { return }
            let top = p.frame.maxY
            p.setFrame(NSRect(x: p.frame.minX, y: top - self.wantedHeight, width: p.frame.width, height: self.wantedHeight),
                       display: true)
            p.invalidateShadow()
        }
    }
}

final class CalendarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { CalendarPanelController.shared.close() }
    /// Losing key (another of our panels opened, or Calendar took over) closes it too.
    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { MainActor.assumeIsolated { CalendarPanelController.shared.close() } }
    }
}

struct CalendarRoot: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: CalendarState
    @ObservedObject var login: LoginItem

    var body: some View {
        CalendarPanelView(model: model, state: state, login: login)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { CalendarPanelController.shared.fit(height: $0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Layout B: week strip + agenda

struct CalendarPanelView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: CalendarState
    @ObservedObject var login: LoginItem

    private var cal: Calendar { Calendar.current }
    /// The agenda scrolls beyond this height instead of making the panel taller.
    static let maxAgenda: CGFloat = 330

    var body: some View {
        let _ = model.calendarVersion
        VStack(spacing: 0) {
            header
            weekStrip
            Divider()
            agenda
            Divider()
            footer {
                Keycap("⌃⌥Space"); Text("add meeting")
                Spacer()
                Keycap("⌘F"); Text("find")
                Spacer()
                MoreMenu(model: model, login: login)
            }
        }
        .frame(width: CalendarPanelController.width)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
        .background {
            Group {
                Button("") { state.move(days: -1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("") { state.move(days: 1) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { state.move(days: -7) }.keyboardShortcut(.upArrow, modifiers: [])
                Button("") { state.move(days: 7) }.keyboardShortcut(.downArrow, modifiers: [])
                Button("") { state.goToday() }.keyboardShortcut("t", modifiers: [])
                Button("") { QuickPanelController.shared.showFind() }.keyboardShortcut("f", modifiers: .command)
                Button("") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
            }
            .opacity(0)
        }
    }

    // MARK: Header and week

    private var header: some View {
        HStack(spacing: 8) {
            Text(state.selected.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            if state.selected != state.today {
                Button("Today") { state.goToday() }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button { state.move(days: -7) } label: { Image(systemName: "chevron.left") }
                .help("Previous week (↑)")
            Button { state.move(days: 7) } label: { Image(systemName: "chevron.right") }
                .help("Next week (↓)")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .frame(height: 42)
    }

    private var week: [Date] {
        let start = cal.dateInterval(of: .weekOfYear, for: state.selected)?.start ?? state.selected
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private var weekStrip: some View {
        HStack(spacing: 2) {
            ForEach(week, id: \.self) { d in dayCell(d) }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private func dayCell(_ d: Date) -> some View {
        let selected = cal.isDate(d, inSameDayAs: state.selected)
        let isToday = cal.isDate(d, inSameDayAs: state.now)
        let count = model.shownEvents(on: d).count
        return Button { state.selected = cal.startOfDay(for: d) } label: {
            VStack(spacing: 2) {
                Text(cal.veryShortWeekdaySymbols[cal.component(.weekday, from: d) - 1])
                    .font(.system(size: 10))
                    .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary)
                Text("\(cal.component(.day, from: d))")
                    .font(.system(size: 12.5, weight: isToday || selected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(selected ? Color.white : (isToday ? Color.accentColor : Color.primary))
                HStack(spacing: 2) {
                    ForEach(0..<min(count, 3), id: \.self) { _ in
                        Circle().frame(width: 4, height: 4)
                    }
                }
                .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary.opacity(0.7))
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Agenda

    @ViewBuilder
    private var agenda: some View {
        if !model.hasAccess && model.fakeEvents == nil {
            note("Calendar access is off. Allow InviteToCal in System Settings › Privacy & Security › Calendars.")
        } else if model.shownCalendarIDs.isEmpty {
            note("No calendars chosen. Pick them in ⋯ › Calendars in Menu Bar.")
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    section(state.selected)
                    section(cal.date(byAdding: .day, value: 1, to: state.selected)!)
                }
                .padding(.bottom, 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { state.agendaHeight = $0 }
            }
            .frame(height: min(max(state.agendaHeight, 60), Self.maxAgenda))
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
    }

    private func label(_ d: Date) -> String {
        let short = d.formatted(.dateTime.weekday(.abbreviated).day())
        if cal.isDate(d, inSameDayAs: state.now) { return "Today · \(short)" }
        if let t = cal.date(byAdding: .day, value: 1, to: state.now), cal.isDate(d, inSameDayAs: t) { return "Tomorrow · \(short)" }
        if let y = cal.date(byAdding: .day, value: -1, to: state.now), cal.isDate(d, inSameDayAs: y) { return "Yesterday · \(short)" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private func section(_ d: Date) -> some View {
        let all = model.shownEvents(on: d)
        let allDay = all.filter(\.isAllDay)
        let timed = all.filter { !$0.isAllDay }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(label(d).uppercased())
                Spacer()
                if !timed.isEmpty { Text(timed.count == 1 ? "1 event" : "\(timed.count) events") }
            }
            .font(.system(size: 10.5, weight: .semibold))
            .kerning(0.3)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 4)

            if !allDay.isEmpty {
                HStack(spacing: 6) {
                    HStack(spacing: 3) { ForEach(allDay) { e in colorDot(e.color, size: 6) } }
                    Text("All day · " + allDay.map(\.title).joined(separator: ", "))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
                .help(allDay.map(\.title).joined(separator: "\n"))
            }
            if timed.isEmpty {
                Text("No events")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
            ForEach(timed) { e in EventRow(event: e, now: state.now) }
        }
    }
}

private struct EventRow: View {
    let event: EventSnapshot
    let now: Date

    private var past: Bool { event.end <= now }
    private var ongoing: Bool { event.start <= now && now < event.end }
    private var minutesToStart: Double { event.start.timeIntervalSince(now) / 60 }
    private var soon: Bool { minutesToStart > 0 && minutesToStart <= MenuBarController.soonWindow / 60 }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(event.color.color)
                .frame(width: 3)
                .frame(minHeight: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(Fmt.time(event.start))
                Text(Fmt.time(event.end)).opacity(0.7)
            }
            .font(.system(size: 11.5).monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                (Text(event.title.isEmpty ? "Untitled" : event.title)
                 + (soon ? Text("  in \(Int(minutesToStart.rounded(.up))) min").font(.system(size: 11, weight: .semibold)).foregroundColor(.orange) : Text(""))
                 + (ongoing ? Text("  now").font(.system(size: 11, weight: .semibold)).foregroundColor(.accentColor) : Text("")))
                    .lineLimit(2)
                if !place.isEmpty {
                    Text(place).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let link = joinLink, soon || ongoing {
                Button("Join") { NSWorkspace.shared.open(link) }
                    .controlSize(.small)
                    .help(link.absoluteString)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(soon ? Color.orange.opacity(0.12) : .clear)
        .opacity(past ? 0.45 : 1)
        .contentShape(Rectangle())
        .onTapGesture { openInCalendar(event) }
        .help("Open in Calendar")
    }

    /// The venue, or just the host for a venue that is a link.
    private var place: String {
        let l = event.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if l.lowercased().hasPrefix("http"), let host = URL(string: l)?.host { return host }
        return l
    }

    private var joinLink: URL? { InviteToCal.joinLink(for: event) }
}

/// A video-call link from the event's URL, venue or notes: Meet, Zoom, Teams, Webex, GoToMeeting, Whereby.
func joinLink(for event: EventSnapshot) -> URL? {
    let hosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com", "gotomeeting.com", "whereby.com"]
    let candidates = [event.url] + MessageText.links(in: event.location) + MessageText.links(in: event.notes)
    for c in candidates where !c.isEmpty {
        if let u = URL(string: c), let h = u.host?.lowercased(), hosts.contains(where: { h == $0 || h.hasSuffix("." + $0) }) {
            return u
        }
    }
    return nil
}

/// Opens the event in Calendar. Calendar accepts its calendarItemIdentifier in an ical://ekevent/ link;
/// a repeating event also needs the occurrence's start (UTC) to open that occurrence.
@MainActor
func openInCalendar(_ e: EventSnapshot) {
    CalendarPanelController.shared.close()
    if !e.itemID.isEmpty, let id = e.itemID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
        var path = id
        if e.isRecurring {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(identifier: "UTC")
            f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            path = f.string(from: e.start) + "/" + id
        }
        if let url = URL(string: "ical://ekevent/\(path)?method=show&options=more"), NSWorkspace.shared.open(url) { return }
    }
    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
}
