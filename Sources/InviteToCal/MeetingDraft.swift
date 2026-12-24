import SwiftUI
import InviteCore

/// One meeting from the message, as the user edits it before it touches the calendar.
@MainActor
final class MeetingDraft: ObservableObject, Identifiable {
    let id = UUID()
    let read: ReadMeeting

    @Published var kind: MeetingKind
    @Published var title: String
    @Published var start: Date { didSet { if !settingSlot { slotEdited = true } } }
    @Published var end: Date { didSet { if !settingSlot { slotEdited = true } } }
    /// False when the message gives no new slot (for example "postponed, new date to follow").
    @Published var hasSlot: Bool
    @Published var venue: String
    @Published var link: String
    @Published var meetingID: String
    @Published var passcode: String
    @Published var organiser: String
    @Published var participants: String
    @Published var agenda: String

    /// Reschedule and cancel: existing events that may be the one meant, and the chosen one.
    @Published var matches: [EventMatch] = []
    @Published var chosenID: String?
    /// An event picked by hand with Find event.
    @Published var picked: EventSnapshot?

    /// Set after the change is saved, with the record that undoes it.
    @Published var done: UndoRecord?
    /// The main window's summary card shows editable fields while this is on.
    @Published var editing = false

    private(set) var slotEdited = false
    private var settingSlot = false
    private var titleFromEvent = false

    init(_ m: ReadMeeting, today: Date = .now) {
        read = m
        kind = m.kind
        title = m.title
        venue = m.venue
        link = m.link
        meetingID = m.meetingID
        passcode = m.passcode
        organiser = m.organiser
        participants = m.participants
        agenda = m.agenda

        let cal = Calendar.current
        let fallbackStart = cal.nextDate(after: today, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? today
        let day = m.date
        let s = Slot.date(day.isEmpty ? (DateResolver.format(fallbackStart) ?? "") : day,
                          m.start.isEmpty ? Slot.hhmm(fallbackStart) : m.start) ?? fallbackStart
        start = s
        end = Slot.date(DateResolver.format(s) ?? "", m.end).flatMap { $0 > s ? $0 : nil } ?? s.addingTimeInterval(3600)
        hasSlot = m.kind == .new || !m.date.isEmpty || !m.start.isEmpty
    }

    /// The existing event this draft changes: picked by hand, or chosen from the matches.
    var target: EventSnapshot? {
        if let picked { return picked }
        return matches.first { $0.id == chosenID }?.event
    }

    func choose(_ event: EventSnapshot?) {
        guard let event else { return }
        if kind == .reschedule {
            // Fill in whatever the message left out from the event: day, time, length.
            if !slotEdited, let slot = Slot.rescheduled(read, from: event) {
                setSlot(slot.start, slot.end)
            } else if !hasSlot {
                setSlot(event.start, event.end)
            }
        }
        if title == read.title || titleFromEvent {
            title = event.title
            titleFromEvent = true
        }
    }

    func setSlot(_ s: Date, _ e: Date) {
        settingSlot = true
        start = s
        end = e > s ? e : s.addingTimeInterval(3600)
        settingSlot = false
    }

    /// Keeps the meeting's length when the start moves, as Calendar does.
    func moveStart(to newStart: Date) {
        let length = max(end.timeIntervalSince(start), 15 * 60)
        start = newStart
        end = newStart.addingTimeInterval(length)
    }

    /// Changes the day of start and end, keeping the times.
    func moveDay(to day: Date) {
        let cal = Calendar.current
        func onDay(_ t: Date) -> Date {
            let hm = cal.dateComponents([.hour, .minute], from: t)
            return cal.date(bySettingHour: hm.hour ?? 0, minute: hm.minute ?? 0, second: 0, of: day) ?? t
        }
        let length = end.timeIntervalSince(start)
        start = onDay(start)
        end = start.addingTimeInterval(length)
    }

    var eventDraft: EventDraft {
        EventDraft(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                   start: start, end: end,
                   location: venue.trimmingCharacters(in: .whitespacesAndNewlines),
                   link: link.trimmingCharacters(in: .whitespacesAndNewlines),
                   notes: EventDraft.notes(link: link, meetingID: meetingID, passcode: passcode,
                                           organiser: organiser, participants: participants, agenda: agenda))
    }
}
