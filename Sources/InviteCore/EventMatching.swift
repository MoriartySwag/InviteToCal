import Foundation

/// A calendar event as plain data, so matching and clash logic can be tested without EventKit.
public struct EventSnapshot: Sendable, Identifiable, Equatable, Hashable {
    /// eventIdentifier plus the occurrence start, so each occurrence of a repeating event is distinct.
    public var id: String { "\(eventID)@\(Int(start.timeIntervalSince1970))" }
    public var eventID: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String
    public var notes: String
    public var url: String
    public var calendarID: String
    public var calendarTitle: String
    /// sRGB 0...1
    public var color: RGB
    public var isRecurring: Bool
    /// EKEvent.calendarItemIdentifier: what Calendar's ical://ekevent/ link accepts.
    public var itemID: String

    public var isTagged: Bool { Tag.isTagged(notes) }

    public init(eventID: String, title: String, start: Date, end: Date, isAllDay: Bool = false, location: String = "",
                notes: String = "", url: String = "", calendarID: String = "", calendarTitle: String = "",
                color: RGB = RGB(r: 0.5, g: 0.5, b: 0.5), isRecurring: Bool = false, itemID: String = "") {
        self.eventID = eventID; self.title = title; self.start = start; self.end = end; self.isAllDay = isAllDay
        self.location = location; self.notes = notes; self.url = url; self.calendarID = calendarID
        self.calendarTitle = calendarTitle; self.color = color; self.isRecurring = isRecurring; self.itemID = itemID
    }
}

public struct RGB: Sendable, Equatable, Hashable {
    public var r: Double, g: Double, b: Double
    public init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
}

/// The line the app writes into the notes of every event it creates.
public enum Tag {
    public static let line = "Added by InviteToCal"

    public static func isTagged(_ notes: String) -> Bool { notes.contains(line) }

    public static func add(to notes: String) -> String {
        if isTagged(notes) { return notes }
        return notes.isEmpty ? line : notes + "\n\n" + line
    }
}

public struct EventMatch: Sendable, Identifiable, Equatable {
    public var id: String { event.id }
    public var event: EventSnapshot
    /// 0...100, higher is better.
    public var score: Int
    /// Short reasons, e.g. "similar title", "same day", "added by InviteToCal".
    public var reasons: [String]
}

public enum EventMatcher {
    /// The window searched around a mentioned date (or today): 7 days back, 60 days ahead.
    public static func window(around date: Date?, today: Date = .now) -> (start: Date, end: Date) {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: date ?? today)
        return (cal.date(byAdding: .day, value: -7, to: anchor)!, cal.date(byAdding: .day, value: 61, to: anchor)!)
    }

    /// Existing events that the message most likely refers to, best first.
    /// - title: the meeting's title from the message
    /// - date/time: the slot the message names for the existing meeting (the old slot for a reschedule)
    public static func candidates(title: String, date: Date?, time: Int?, among events: [EventSnapshot],
                                  limit: Int = 5) -> [EventMatch] {
        let cal = Calendar.current
        var out: [EventMatch] = []
        for e in events where !e.isAllDay {
            var score = 0.0
            var reasons: [String] = []
            let sim = titleSimilarity(title, e.title)
            if sim > 0 { score += 50 * sim }
            if sim >= 0.5 { reasons.append("similar title") }

            var sameDay = false
            if let date {
                let days = abs(cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: e.start)).day ?? 99)
                if days == 0 { score += 30; reasons.append("same day"); sameDay = true }
                else if days <= 2 { score += 12; reasons.append("\(days) day\(days == 1 ? "" : "s") away") }
                else if days <= 7 { score += 5 }
            }
            if let time {
                let c = cal.dateComponents([.hour, .minute], from: e.start)
                let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                if m == time { score += 15; reasons.append("same time") }
                else if abs(m - time) <= 30 { score += 6 }
            }
            if e.isTagged { score += 10; reasons.append("added by InviteToCal") }

            // Needs a title in common, or the exact slot.
            let exactSlot = sameDay && reasons.contains("same time")
            guard sim >= 0.25 || exactSlot else { continue }
            out.append(EventMatch(event: e, score: min(100, Int(score.rounded())), reasons: reasons))
        }
        return Array(out.sorted { ($0.score, -$0.event.start.timeIntervalSince1970) > ($1.score, -$1.event.start.timeIntervalSince1970) }.prefix(limit))
    }

    private static let stop: Set<String> = [
        "the", "a", "an", "of", "on", "for", "with", "and", "to", "in", "at", "by", "re", "meeting", "meet", "call",
        "invite", "invitation", "session", "discussion", "regarding", "about", "team", "vc", "online", "is", "be",
    ]

    static func words(_ s: String) -> Set<String> {
        Set(s.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { w -> String in
                var w = String(w)
                if w.count > 4, w.hasSuffix("s") { w.removeLast() }
                return w
            }
            .filter { $0.count >= 2 && !stop.contains($0) })
    }

    /// Overlap of significant words, 0...1. Words that share their first 5 letters count as the same.
    public static func titleSimilarity(_ a: String, _ b: String) -> Double {
        let wa = words(a), wb = words(b)
        guard !wa.isEmpty, !wb.isEmpty else { return 0 }
        var common = 0
        for x in wa where wb.contains(where: { $0 == x || ($0.count >= 5 && x.count >= 5 && $0.prefix(5) == x.prefix(5)) }) {
            common += 1
        }
        return Double(common) / Double(min(wa.count, wb.count))
    }
}

public enum Clash {
    /// Timed events that overlap start..<end. Touching edges (one ends at 11:00, the next starts at 11:00) do not clash.
    public static func find(start: Date, end: Date, among events: [EventSnapshot], ignoring: String? = nil) -> [EventSnapshot] {
        events.filter { e in
            !e.isAllDay && e.id != ignoring && e.start < end && e.end > start
        }
    }
}

public enum Slot {
    /// "2026-12-30" + "12:00" in the current time zone.
    public static func date(_ iso: String, _ hhmm: String) -> Date? {
        guard let day = DateResolver.parse(iso), let m = TimeParser.minutes(fromHHMM: hhmm) else { return nil }
        return Calendar.current.date(byAdding: .minute, value: m, to: day)
    }

    public static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return TimeParser.hhmm((c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// Where a rescheduled meeting goes. Anything the message leaves out comes from the existing event:
    /// the date if only the time moved, the time if only the date moved, and the length if no end was given.
    public static func rescheduled(_ m: ReadMeeting, from e: EventSnapshot) -> (start: Date, end: Date)? {
        guard !m.date.isEmpty || !m.start.isEmpty else { return nil }
        let day = m.date.isEmpty ? (DateResolver.format(e.start) ?? "") : m.date
        let time = m.start.isEmpty ? hhmm(e.start) : m.start
        guard let start = date(day, time) else { return nil }
        let length = e.end.timeIntervalSince(e.start)
        if !m.end.isEmpty, !m.endGuessed, let end = date(day, m.end), end > start { return (start, end) }
        return (start, start.addingTimeInterval(length > 0 ? length : 3600))
    }
}
