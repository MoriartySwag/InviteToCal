import EventKit
import Foundation
import CoreGraphics

/// What the app writes into an event.
public struct EventDraft: Sendable, Equatable {
    public var title: String
    public var start: Date
    public var end: Date
    public var location: String
    public var link: String
    public var notes: String

    public init(title: String, start: Date, end: Date, location: String = "", link: String = "", notes: String = "") {
        self.title = title; self.start = start; self.end = end; self.location = location; self.link = link; self.notes = notes
    }

    /// Notes text from the meeting's details, one labelled line each.
    public static func notes(link: String, meetingID: String, passcode: String, organiser: String,
                             participants: String, agenda: String) -> String {
        [
            link.isEmpty ? nil : "Join: \(link)",
            meetingID.isEmpty ? nil : "Meeting ID: \(meetingID)",
            passcode.isEmpty ? nil : "Passcode: \(passcode)",
            organiser.isEmpty ? nil : "Organiser: \(organiser)",
            participants.isEmpty ? nil : "Participants: \(participants)",
            agenda.isEmpty ? nil : "Agenda:\n\(agenda)",
        ].compactMap { $0 }.joined(separator: "\n")
    }
}

public struct CalendarInfo: Sendable, Identifiable, Equatable, Hashable {
    public var id: String
    public var title: String
    public var color: RGB
    public var source: String

    public init(id: String, title: String, color: RGB, source: String) {
        self.id = id; self.title = title; self.color = color; self.source = source
    }
}

/// Everything needed to put an event back after a change.
public enum UndoRecord: Sendable {
    case added(EventSnapshot)
    case updated(before: EventSnapshot, after: EventSnapshot)
    case deleted(EventSnapshot, alarmOffsets: [TimeInterval])

    public var summary: String {
        switch self {
        case .added(let e): return "Added “\(e.title)”"
        case .updated(let b, _): return "Updated “\(b.title)”"
        case .deleted(let e, _): return "Deleted “\(e.title)”"
        }
    }
}

public enum CalendarError: LocalizedError {
    case noAccess, noCalendar, notFound, badTimes
    public var errorDescription: String? {
        switch self {
        case .noAccess: return "Calendar access is off. Allow InviteToCal in System Settings > Privacy & Security > Calendars."
        case .noCalendar: return "Choose a calendar first."
        case .notFound: return "That event is no longer in your calendar."
        case .badTimes: return "The end time must be after the start time."
        }
    }
}

/// EventKit wrapper. Changes only events you choose; every change returns an UndoRecord.
@MainActor
public final class CalendarStore {
    public let store = EKEventStore()
    public private(set) var hasAccess = false

    public init() {}

    public func requestAccess() async -> Bool {
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { hasAccess = true; return true }
        hasAccess = (try? await store.requestFullAccessToEvents()) ?? false
        return hasAccess
    }

    public var defaultCalendarID: String? { store.defaultCalendarForNewEvents?.calendarIdentifier }

    public func writableCalendars() -> [CalendarInfo] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event).filter(\.allowsContentModifications).map(Self.info)
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
    }

    /// Every event calendar, including read-only ones such as holidays and subscriptions.
    public func allCalendars() -> [CalendarInfo] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event).map(Self.info).sorted { ($0.source, $0.title) < ($1.source, $1.title) }
    }

    /// Timed and all-day events in the range, from all calendars.
    public func events(from start: Date, to end: Date) -> [EventSnapshot] {
        guard hasAccess, start < end else { return [] }
        let p = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: p).map(Self.snapshot).sorted { $0.start < $1.start }
    }

    public func events(onDay day: Date) -> [EventSnapshot] {
        let s = Calendar.current.startOfDay(for: day)
        return events(from: s, to: Calendar.current.date(byAdding: .day, value: 1, to: s)!)
    }

    /// Events whose title, venue or notes contain the text, in the window.
    public func search(_ text: String, from start: Date, to end: Date) -> [EventSnapshot] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        let all = events(from: start, to: end).filter { !$0.isAllDay }
        guard !q.isEmpty else { return all }
        return all.filter { e in
            [e.title, e.location, e.notes].contains { $0.lowercased().contains(q) }
                || EventMatcher.titleSimilarity(q, e.title) >= 0.5
        }
    }

    // MARK: Changes

    @discardableResult
    public func add(_ d: EventDraft, calendarID: String) throws -> UndoRecord {
        guard hasAccess else { throw CalendarError.noAccess }
        guard let cal = store.calendar(withIdentifier: calendarID) else { throw CalendarError.noCalendar }
        guard d.end > d.start else { throw CalendarError.badTimes }
        let e = EKEvent(eventStore: store)
        e.calendar = cal
        apply(d, to: e)
        e.notes = Tag.add(to: d.notes)
        e.addAlarm(EKAlarm(relativeOffset: -15 * 60))
        try store.save(e, span: .thisEvent, commit: true)
        return .added(Self.snapshot(e))
    }

    /// Changes title, times, venue and link. Keeps the event's own notes, adding new detail lines if given.
    @discardableResult
    public func update(_ target: EventSnapshot, with d: EventDraft) throws -> UndoRecord {
        guard hasAccess else { throw CalendarError.noAccess }
        guard d.end > d.start else { throw CalendarError.badTimes }
        guard let e = find(target) else { throw CalendarError.notFound }
        let before = Self.snapshot(e)
        e.title = d.title
        e.startDate = d.start
        e.endDate = d.end
        e.location = d.location.isEmpty ? e.location : d.location
        if !d.link.isEmpty { e.url = URL(string: d.link) }
        try store.save(e, span: .thisEvent, commit: true)
        return .updated(before: before, after: Self.snapshot(e))
    }

    @discardableResult
    public func delete(_ target: EventSnapshot) throws -> UndoRecord {
        guard hasAccess else { throw CalendarError.noAccess }
        guard let e = find(target) else { throw CalendarError.notFound }
        let before = Self.snapshot(e)
        let alarms = (e.alarms ?? []).map(\.relativeOffset)
        try store.remove(e, span: .thisEvent, commit: true)
        return .deleted(before, alarmOffsets: alarms)
    }

    /// Reverses a change. A deleted event comes back as a new single event with the same details.
    public func undo(_ record: UndoRecord) throws {
        guard hasAccess else { throw CalendarError.noAccess }
        switch record {
        case .added(let snap):
            guard let e = find(snap) else { throw CalendarError.notFound }
            try store.remove(e, span: .thisEvent, commit: true)
        case .updated(let before, let after):
            guard let e = find(after) else { throw CalendarError.notFound }
            e.title = before.title
            e.startDate = before.start
            e.endDate = before.end
            e.location = before.location.isEmpty ? nil : before.location
            e.url = before.url.isEmpty ? nil : URL(string: before.url)
            try store.save(e, span: .thisEvent, commit: true)
        case .deleted(let snap, let alarms):
            guard let cal = store.calendar(withIdentifier: snap.calendarID) else { throw CalendarError.noCalendar }
            let e = EKEvent(eventStore: store)
            e.calendar = cal
            e.title = snap.title
            e.startDate = snap.start
            e.endDate = snap.end
            e.isAllDay = snap.isAllDay
            e.location = snap.location.isEmpty ? nil : snap.location
            e.notes = snap.notes.isEmpty ? nil : snap.notes
            e.url = snap.url.isEmpty ? nil : URL(string: snap.url)
            for a in alarms { e.addAlarm(EKAlarm(relativeOffset: a)) }
            try store.save(e, span: .thisEvent, commit: true)
        }
    }

    // MARK: Helpers

    /// The exact occurrence a snapshot came from.
    private func find(_ s: EventSnapshot) -> EKEvent? {
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -1, to: s.start)!
        let to = cal.date(byAdding: .day, value: 1, to: s.end)!
        let p = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        let hits = store.events(matching: p).filter { $0.eventIdentifier == s.eventID }
        return hits.first { $0.startDate == s.start } ?? (hits.count == 1 ? hits.first : nil)
            ?? (s.isRecurring ? nil : store.event(withIdentifier: s.eventID))
    }

    private func apply(_ d: EventDraft, to e: EKEvent) {
        e.title = d.title
        e.startDate = d.start
        e.endDate = d.end
        e.location = d.location.isEmpty ? nil : d.location
        e.url = d.link.isEmpty ? nil : URL(string: d.link)
    }

    static func rgb(_ c: CGColor?) -> RGB {
        guard let c, let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let conv = c.converted(to: srgb, intent: .defaultIntent, options: nil),
              let comps = conv.components, comps.count >= 3 else { return RGB(r: 0.5, g: 0.5, b: 0.5) }
        return RGB(r: Double(comps[0]), g: Double(comps[1]), b: Double(comps[2]))
    }

    static func info(_ c: EKCalendar) -> CalendarInfo {
        CalendarInfo(id: c.calendarIdentifier, title: c.title, color: rgb(c.cgColor), source: c.source?.title ?? "")
    }

    static func snapshot(_ e: EKEvent) -> EventSnapshot {
        EventSnapshot(eventID: e.eventIdentifier ?? e.calendarItemIdentifier, title: e.title ?? "",
                      start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                      location: e.location ?? "", notes: e.notes ?? "", url: e.url?.absoluteString ?? "",
                      calendarID: e.calendar?.calendarIdentifier ?? "", calendarTitle: e.calendar?.title ?? "",
                      color: rgb(e.calendar?.cgColor), isRecurring: e.hasRecurrenceRules,
                      itemID: e.calendarItemIdentifier)
    }
}
