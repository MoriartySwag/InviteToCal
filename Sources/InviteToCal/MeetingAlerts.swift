import AppKit
import Combine
import SwiftUI
import InviteCore

/// One banner: "in 5 min" for every meeting, "starting now" for meetings with a video link.
struct MeetingAlert: Identifiable, Equatable {
    enum Kind: String { case soon, start }
    let event: EventSnapshot
    let kind: Kind
    let link: URL?
    let shownAt: Date
    var sample = false
    var id: String { event.id + "|" + kind.rawValue }
}

/// Watches the calendars shown in the menu bar and raises meeting alerts.
///
/// - 5 minutes before every timed meeting: a banner that hides itself after 20 seconds (longer while the
///   pointer is on it).
/// - At the start of a meeting with a Meet, Zoom, Teams or Webex link: a banner with Join that stays until
///   it is used, dismissed, or the meeting is 10 minutes in.
/// Each alert is raised once per event and start time, and that is remembered across relaunches, so a
/// moved meeting alerts again at its new time.
@MainActor
final class AlertCenter: ObservableObject {
    static let shared = AlertCenter()
    static let soonLead: TimeInterval = 5 * 60
    static let soonShownFor: TimeInterval = 20
    static let startKeptFor: TimeInterval = 10 * 60

    @Published private(set) var alerts: [MeetingAlert] = []
    @Published private(set) var now = Date()
    /// Debug snapshots only: a fixed "now".
    var frozenNow: Date?

    private var timer: Timer?
    private var watches: [AnyCancellable] = []
    private var fired: [String: Date] = [:]
    private let firedKey = "firedAlerts"

    func start() {
        guard timer == nil else { return }
        if let saved = UserDefaults.standard.dictionary(forKey: firedKey) as? [String: Date] {
            fired = saved.filter { Date().timeIntervalSince($0.value) < 2 * 86_400 }
        }
        // Every 5 seconds, so an alert is at most 5 seconds late.
        let t = Timer(timeInterval: 5, repeats: true) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { AlertCenter.shared.check() } }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let model = AppModel.shared
        watches = [
            model.$calendarVersion.receive(on: RunLoop.main).sink { _ in AlertCenter.shared.check() },
            model.$alertsOn.receive(on: RunLoop.main).sink { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { AlertCenter.shared.check() } }
            },
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
                .receive(on: RunLoop.main).sink { _ in AlertCenter.shared.check() },
        ]
        check()
    }

    func check() {
        now = frozenNow ?? Date()
        let model = AppModel.shared
        var raised = false

        let events: [EventSnapshot] = [now, Calendar.current.date(byAdding: .day, value: 1, to: now)!]
            .flatMap { model.shownEvents(on: $0) }
            .filter { !$0.isAllDay }
        let current = Set(events.map(\.id))

        if model.alertsOn {
            for e in events {
                let lead = e.start.timeIntervalSince(now)
                let link = joinLink(for: e)
                if lead > 0, lead <= Self.soonLead {
                    raised = raise(e, .soon, link) || raised
                } else if lead <= 0, lead > -Self.startKeptFor, let link {
                    raised = raise(e, .start, link) || raised
                }
            }
        }

        // Drop alerts that are over, for meetings that were deleted or moved, or when alerts are off.
        let mouse = NSEvent.mouseLocation
        let hovered = AlertPanelController.shared.frame?.contains(mouse) ?? false
        alerts.removeAll { a in
            if a.sample {
                let keep: TimeInterval = a.kind == .soon ? 30 : 60
                return now.timeIntervalSince(a.shownAt) > keep && !hovered
            }
            if !model.alertsOn || !current.contains(a.event.id) { return true }
            switch a.kind {
            case .soon:
                return now >= a.event.start || (now.timeIntervalSince(a.shownAt) > Self.soonShownFor && !hovered)
            case .start:
                return now.timeIntervalSince(a.event.start) > Self.startKeptFor
            }
        }
        if raised { NSSound(named: "Tink")?.play() }
        AlertPanelController.shared.update(showing: !alerts.isEmpty)
    }

    /// Adds the alert unless it was raised before. Returns true if it is new.
    private func raise(_ e: EventSnapshot, _ kind: MeetingAlert.Kind, _ link: URL?) -> Bool {
        let a = MeetingAlert(event: e, kind: kind, link: link, shownAt: now)
        guard fired[a.id] == nil else { return false }
        fired[a.id] = now
        if frozenNow == nil { UserDefaults.standard.set(fired, forKey: firedKey) }
        // "Starting now" replaces the "in 5 min" banner of the same meeting.
        alerts.removeAll { $0.event.id == e.id }
        alerts.append(a)
        return true
    }

    func dismiss(_ a: MeetingAlert) {
        alerts.removeAll { $0.id == a.id }
        AlertPanelController.shared.update(showing: !alerts.isEmpty)
    }

    func join(_ a: MeetingAlert) {
        if let link = a.link { NSWorkspace.shared.open(link) }
        dismiss(a)
    }

    func openInCalendar(_ a: MeetingAlert) {
        InviteToCal.openInCalendar(a.event)
        dismiss(a)
    }

    /// ⋯ › Meeting Alerts › Show Sample Alerts: both kinds with a made-up meeting. Nothing is saved.
    func showSamples() {
        let t = frozenNow ?? Date()
        let start = Calendar.current.date(bySetting: .second, value: 0, of: t.addingTimeInterval(5 * 60)) ?? t
        let soon = EventSnapshot(eventID: "sample-1", title: "Sample: Vendor demo", start: start, end: start.addingTimeInterval(3600),
                                 location: "Room 4", color: RGB(r: 0.2, g: 0.47, b: 0.96))
        let now = EventSnapshot(eventID: "sample-2", title: "Sample: Weekly review", start: t, end: t.addingTimeInterval(1800),
                                location: "https://meet.google.com/", color: RGB(r: 0.2, g: 0.7, b: 0.35))
        alerts.removeAll(where: \.sample)
        alerts.append(MeetingAlert(event: soon, kind: .soon, link: URL(string: "https://meet.google.com/"), shownAt: t, sample: true))
        alerts.append(MeetingAlert(event: now, kind: .start, link: URL(string: "https://meet.google.com/"), shownAt: t, sample: true))
        NSSound(named: "Tink")?.play()
        AlertPanelController.shared.update(showing: true)
    }
}

// MARK: - Panel

/// The banners' window: top right, under the menu bar, above other windows and in full-screen spaces.
/// It never activates the app or takes the keyboard by itself, so it does not interrupt typing; clicking
/// it makes it key, and then Return joins and Esc dismisses.
@MainActor
final class AlertPanelController {
    static let shared = AlertPanelController()
    static let width: CGFloat = 340

    private var panel: AlertPanel?
    private var wantedHeight: CGFloat = 0

    var window: NSWindow? { panel }
    var frame: NSRect? { panel?.isVisible == true ? panel?.frame : nil }

    func update(showing: Bool) {
        if !showing { panel?.orderOut(nil); return }
        makePanel()
        guard let p = panel else { return }
        if !p.isVisible, let screen = NSScreen.main?.visibleFrame {
            p.setFrameTopLeftPoint(NSPoint(x: screen.maxX - Self.width - 10, y: screen.maxY - 8))
        }
        p.orderFrontRegardless()
    }

    private func makePanel() {
        guard panel == nil else { return }
        let root = AlertStack(center: AlertCenter.shared)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { AlertPanelController.shared.fit(height: $0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        let host = FirstClickHostingView(rootView: root)
        host.sizingOptions = []
        let p = AlertPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 120),
                           styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        p.contentView = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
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

final class AlertPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) {
        MainActor.assumeIsolated {
            if let a = AlertCenter.shared.alerts.last { AlertCenter.shared.dismiss(a) }
        }
    }
}

/// A click on a button works straight away, even though the panel is not the key window.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Views

private struct AlertStack: View {
    @ObservedObject var center: AlertCenter

    var body: some View {
        VStack(spacing: 8) {
            ForEach(center.alerts) { a in AlertCard(alert: a, now: center.now) }
        }
        .padding(.bottom, 2)
        .frame(width: AlertPanelController.width)
        .background {
            Group {
                Button("") {
                    if let a = center.alerts.last(where: { $0.link != nil }) { center.join(a) }
                }
                .keyboardShortcut(.defaultAction)
            }
            .opacity(0)
        }
    }
}

private struct AlertCard: View {
    let alert: MeetingAlert
    let now: Date
    private var e: EventSnapshot { alert.event }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5).fill(e.color.color).frame(width: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .kerning(0.3)
                        .foregroundStyle(alert.kind == .soon ? Color.orange : Color.accentColor)
                    Text(e.title.isEmpty ? "Untitled" : e.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(2)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button { AlertCenter.shared.dismiss(alert) } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Dismiss")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            Divider()
            footer {
                Keycap("esc"); Text("dismiss")
                Spacer()
                if alert.kind == .start {
                    Button { AlertCenter.shared.openInCalendar(alert) } label: { Text("Open in Calendar").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                    Button { AlertCenter.shared.join(alert) } label: {
                        Text("Join")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 3)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 6)
                } else if alert.link != nil {
                    Keycap("↩"); Text("join now")
                    Spacer()
                    link("Join") { AlertCenter.shared.join(alert) }
                } else {
                    link("Open in Calendar") { AlertCenter.shared.openInCalendar(alert) }
                }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
    }

    /// A link-style button that stays blue: the panel is rarely the key window, and system link and
    /// prominent styles turn grey in a window that is not key.
    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.accentColor) }
            .buttonStyle(.plain)
    }

    private var label: String {
        let lead = e.start.timeIntervalSince(now)
        switch alert.kind {
        case .soon:
            let m = max(1, Int((lead / 60).rounded(.up)))
            return "IN \(m) MIN"
        case .start:
            let ago = Int((-lead / 60).rounded(.down))
            return ago < 1 ? "STARTING NOW" : "STARTED \(ago) MIN AGO"
        }
    }

    private var subtitle: String {
        var parts = [Fmt.times(e.start, e.end)]
        let place = e.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if !place.isEmpty, !place.lowercased().hasPrefix("http") { parts.append(place) }
        if let host = alert.link?.host { parts.append(host) }
        return parts.joined(separator: " · ")
    }
}
