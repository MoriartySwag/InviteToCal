import SwiftUI
import Combine
import EventKit
import InviteCore

/// App state behind the panel.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // Message and reading
    @Published var pasted = ""
    @Published var reading = false
    @Published var showingResult = false
    @Published var drafts: [MeetingDraft] = []
    @Published var selected = 0
    @Published var checkNotes: [String] = []
    @Published var messageKind: MessageKind = .none
    @Published var modelProblem: String? = InviteReader.problem

    // Calendar
    @Published var hasAccess = false
    @Published var accessAsked = false
    @Published var calendars: [CalendarInfo] = []
    /// All event calendars, for choosing what the menu bar calendar shows.
    @Published var allCalendars: [CalendarInfo] = []
    /// Calendars the menu bar calendar shows. Saved; the first time, the iCloud calendar named "Work".
    /// Meeting alerts: 5 minutes before, and at the start of an online meeting. On unless turned off.
    @Published var alertsOn = UserDefaults.standard.object(forKey: "alertsOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(alertsOn, forKey: "alertsOn") }
    }
    @Published var shownCalendarIDs: Set<String> = [] {
        didSet { UserDefaults.standard.set(Array(shownCalendarIDs), forKey: "shownCalendarIDs") }
    }
    @Published var calendarID = UserDefaults.standard.string(forKey: "calendarID") ?? "" {
        didSet { UserDefaults.standard.set(calendarID, forKey: "calendarID") }
    }
    /// Bumped whenever the calendar changes, so views re-read events.
    @Published var calendarVersion = 0

    // Status line and undo
    @Published var status = ""
    @Published var lastUndo: UndoRecord?

    // Find event
    @Published var searchText = "" { didSet { runSearch() } }
    @Published var searchResults: [EventSnapshot] = []
    @Published var editor: EventEditor?

    let calendar = CalendarStore()
    private var dayCache: [String: [EventSnapshot]] = [:]
    private var storeWatch: AnyCancellable?

    var draft: MeetingDraft? { drafts.indices.contains(selected) ? drafts[selected] : nil }

    // MARK: Setup

    func setUp() async {
        if modelProblem == nil && !reading { InviteReader.prewarm() }
        guard !accessAsked else { return }
        accessAsked = true
        hasAccess = await calendar.requestAccess()
        guard hasAccess else {
            status = CalendarError.noAccess.localizedDescription
            return
        }
        loadCalendars()
        storeWatch = NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.calendarChanged() }
    }

    private func loadCalendars() {
        calendars = calendar.writableCalendars()
        if !calendars.contains(where: { $0.id == calendarID }) {
            calendarID = calendar.defaultCalendarID ?? calendars.first?.id ?? ""
        }
        allCalendars = calendar.allCalendars()
        if let saved = UserDefaults.standard.stringArray(forKey: "shownCalendarIDs") {
            shownCalendarIDs = Set(saved)
        } else {
            shownCalendarIDs = Self.defaultShown(allCalendars)
        }
    }

    /// The iCloud calendar(s) with "work" in the name; else any "work" calendar; else all of them.
    static func defaultShown(_ all: [CalendarInfo]) -> Set<String> {
        let work = all.filter { $0.title.lowercased().contains("work") }
        let icloud = work.filter { $0.source.lowercased().contains("icloud") }
        return Set((icloud.isEmpty ? (work.isEmpty ? all : work) : icloud).map(\.id))
    }

    func toggleShown(_ id: String) {
        if shownCalendarIDs.contains(id) { shownCalendarIDs.remove(id) } else { shownCalendarIDs.insert(id) }
    }

    /// Events on that day from the calendars shown in the menu bar.
    func shownEvents(on day: Date) -> [EventSnapshot] {
        events(on: day).filter { shownCalendarIDs.contains($0.calendarID) }
    }

    func calendarChanged() {
        dayCache.removeAll()
        calendarVersion += 1
        if !searchText.isEmpty { runSearch() }
    }

    func color(ofCalendar id: String) -> RGB? { calendars.first { $0.id == id }?.color }

    // MARK: Reading

    func pasteFromClipboard() {
        if let s = NSPasteboard.general.string(forType: .string) { pasted = s }
    }

    func read() async {
        modelProblem = InviteReader.problem
        if let p = modelProblem { status = p; return }
        let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        reading = true
        defer { reading = false }
        status = "Reading on this Mac…"
        do {
            let result = try await InviteReader.read(text)
            checkNotes = result.notes
            messageKind = result.kind
            drafts = result.meetings.map { MeetingDraft($0) }
            for d in drafts where d.kind != .new { findMatches(for: d) }
            showingResult = true
            selected = 0
            switch result.kind {
            case .none: status = "No meeting found in this message."
            case .new: status = drafts.count == 1 ? "Found 1 meeting. Check the details, then add it." : "Found \(drafts.count) meetings. Check each one, then add it."
            case .reschedule: status = "This message moves a meeting. Pick the event to update."
            case .cancel: status = "This message cancels a meeting. Pick the event to delete."
            }
        } catch {
            status = InviteReader.describe(error)
        }
    }

    func editMessage() {
        showingResult = false
    }

    func clear() {
        pasted = ""
        drafts = []
        checkNotes = []
        messageKind = .none
        showingResult = false
        status = ""
    }

    // MARK: Events

    /// Debug snapshots only: events to show instead of the real calendar.
    var fakeEvents: [EventSnapshot]?

    func events(on day: Date) -> [EventSnapshot] {
        if let fake = fakeEvents {
            return fake.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
        }
        guard hasAccess else { return [] }
        let key = DateResolver.format(day) ?? ""
        if let hit = dayCache[key] { return hit }
        let list = calendar.events(onDay: day)
        dayCache[key] = list
        return list
    }

    /// Existing events the reschedule or cancellation most likely means.
    func findMatches(for d: MeetingDraft) {
        guard hasAccess || fakeEvents != nil else { return }
        let r = d.read
        let iso = d.kind == .reschedule ? (r.oldDate.isEmpty ? r.date : r.oldDate) : r.date
        let hhmm = d.kind == .reschedule ? (r.oldStart.isEmpty ? (r.oldDate.isEmpty ? "" : r.start) : r.oldStart) : r.start
        let day = DateResolver.parse(iso)
        let w = EventMatcher.window(around: day)
        let pool = fakeEvents ?? calendar.events(from: w.start, to: w.end)
        d.matches = EventMatcher.candidates(title: r.title, date: day, time: TimeParser.minutes(fromHHMM: hhmm), among: pool)
        d.chosenID = d.matches.first?.id
        d.choose(d.target)
    }

    func choose(_ match: EventMatch, for d: MeetingDraft) {
        d.picked = nil
        d.chosenID = match.id
        d.choose(match.event)
    }

    // MARK: Changes

    func add(_ d: MeetingDraft) {
        guard d.done == nil else { return }
        do {
            let rec = try calendar.add(d.eventDraft, calendarID: calendarID)
            d.done = rec
            lastUndo = rec
            let calName = calendars.first { $0.id == calendarID }?.title ?? "your calendar"
            status = "Added “\(d.title)” to \(calName)."
            calendarChanged()
        } catch {
            status = "Could not add “\(d.title)”: \(error.localizedDescription)"
        }
    }

    func update(_ d: MeetingDraft) {
        guard d.done == nil else { return }
        guard let target = d.target else { status = "Pick the event to update first."; return }
        var draft = d.eventDraft
        // A reschedule changes when and where; it keeps the event's own notes and link unless new ones were given.
        if draft.link == target.url { draft.link = "" }
        do {
            let rec = try calendar.update(target, with: draft)
            d.done = rec
            lastUndo = rec
            status = "Updated “\(draft.title)” to \(Fmt.slot(draft.start, draft.end))."
            calendarChanged()
        } catch {
            status = "Could not update “\(target.title)”: \(error.localizedDescription)"
        }
    }

    /// Deletes after the user has confirmed.
    func delete(_ event: EventSnapshot, for d: MeetingDraft?) {
        do {
            let rec = try calendar.delete(event)
            d?.done = rec
            lastUndo = rec
            if editor?.event.id == event.id { editor = nil }
            status = "Deleted “\(event.title)” (\(Fmt.slot(event.start, event.end)))."
            calendarChanged()
        } catch {
            status = "Could not delete “\(event.title)”: \(error.localizedDescription)"
        }
    }

    func undo() {
        guard let rec = lastUndo else { return }
        do {
            try calendar.undo(rec)
            lastUndo = nil
            for d in drafts where d.done.map({ $0.summary }) == rec.summary { d.done = nil }
            status = "Undone: \(rec.summary.prefix(1).lowercased() + rec.summary.dropFirst())."
            calendarChanged()
            // Matches point at events that may have moved or come back with a new identifier.
            for d in drafts where d.kind != .new { findMatches(for: d) }
        } catch {
            status = "Could not undo: \(error.localizedDescription)"
        }
    }

    // MARK: Find event

    private func runSearch() {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if let fake = fakeEvents {
            searchResults = q.isEmpty ? [] : fake.filter { $0.title.lowercased().contains(q.lowercased()) }
            return
        }
        guard hasAccess, !q.isEmpty else { searchResults = []; return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        searchResults = calendar.search(q, from: cal.date(byAdding: .day, value: -30, to: today)!,
                                        to: cal.date(byAdding: .day, value: 180, to: today)!)
    }

    func openEditor(_ e: EventSnapshot) {
        editor = EventEditor(e)
    }

    func saveEditor() {
        guard let ed = editor else { return }
        let d = EventDraft(title: ed.title, start: ed.start, end: ed.end, location: ed.location)
        do {
            let rec = try calendar.update(ed.event, with: d)
            lastUndo = rec
            if case .updated(_, let after) = rec { editor = EventEditor(after) }
            status = "Updated “\(d.title)”."
            calendarChanged()
        } catch {
            status = "Could not update: \(error.localizedDescription)"
        }
    }
}

/// Edits any event found with Find event.
@MainActor
final class EventEditor: ObservableObject, Identifiable {
    nonisolated var id: String { event.id }
    let event: EventSnapshot
    @Published var title: String
    @Published var start: Date
    @Published var end: Date
    @Published var location: String

    init(_ e: EventSnapshot) {
        event = e
        title = e.title
        start = e.start
        end = e.end
        location = e.location
    }

    var changed: Bool { title != event.title || start != event.start || end != event.end || location != event.location }
}
