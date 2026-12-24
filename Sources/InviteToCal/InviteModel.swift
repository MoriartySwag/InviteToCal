import SwiftUI
import EventKit
import Foundation
import InviteCore

@MainActor
final class Draft: ObservableObject, Identifiable {
    let id = UUID()
    @Published var title: String
    @Published var date: String
    @Published var startTime: String
    @Published var endTime: String
    @Published var location: String
    @Published var link: String
    @Published var notes: String
    @Published var added = false
    let kind: MeetingKind

    init(_ m: ReadMeeting) {
        kind = m.kind
        title = m.title
        date = m.date
        startTime = m.start
        endTime = m.end
        location = m.venue
        link = m.link
        notes = [
            m.meetingID.isEmpty ? nil : "Meeting ID: \(m.meetingID)",
            m.passcode.isEmpty ? nil : "Passcode: \(m.passcode)",
            m.organiser.isEmpty ? nil : "Organiser: \(m.organiser)",
            m.participants.isEmpty ? nil : "Participants: \(m.participants)",
            m.agenda.isEmpty ? nil : "Agenda:\n\(m.agenda)",
        ].compactMap { $0 }.joined(separator: "\n")
    }

    var start: Date? { Draft.date(date, time: startTime) }

    var end: Date? {
        guard let s = start, let e = Draft.date(date, time: endTime), e > s else { return nil }
        return e
    }

    private static func date(_ day: String, time: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: "\(day.trimmingCharacters(in: .whitespaces)) \(time.trimmingCharacters(in: .whitespaces))")
    }
}

@MainActor
final class InviteModel: ObservableObject {
    @Published var pasted = ""
    @Published var drafts: [Draft] = []
    @Published var status = ""
    @Published var busy = false
    @Published var calendars: [EKCalendar] = []
    @Published var selectedCalendarID = ""

    private let store = EKEventStore()

    func setUp() async {
        do {
            guard try await store.requestFullAccessToEvents() else {
                status = "Calendar access is off. Allow InviteToCal in System Settings > Privacy & Security > Calendars."
                return
            }
        } catch {
            status = "Could not ask for calendar access: \(error.localizedDescription)"
            return
        }
        calendars = store.calendars(for: .event).filter(\.allowsContentModifications)
        selectedCalendarID = store.defaultCalendarForNewEvents?.calendarIdentifier ?? calendars.first?.calendarIdentifier ?? ""
    }

    func read() async {
        if let problem = InviteReader.problem {
            status = problem
            return
        }
        busy = true
        defer { busy = false }
        status = "Reading…"
        do {
            let result = try await InviteReader.read(pasted)
            drafts = result.meetings.filter { $0.kind == .new }.map(Draft.init)
            switch result.kind {
            case .none: status = "No meeting invite found in this text."
            case .reschedule, .cancel: status = "This message is a \(result.kind.rawValue). Changing events comes in a later version."
            case .new: status = "Found \(drafts.count) meeting(s). Check the details, then add."
            }
        } catch {
            status = "Could not read the message: \(error.localizedDescription)"
        }
    }

    func add(_ d: Draft) {
        guard let calendar = store.calendar(withIdentifier: selectedCalendarID) else {
            status = "Choose a calendar first."
            return
        }
        guard let start = d.start else {
            status = "Check the date (YYYY-MM-DD) and start time (HH:mm) for “\(d.title)”."
            return
        }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = d.title
        event.startDate = start
        event.endDate = d.end ?? start.addingTimeInterval(60 * 60)
        event.location = d.location.isEmpty ? nil : d.location
        if !d.link.isEmpty { event.url = URL(string: d.link) }
        event.notes = [d.link.isEmpty ? nil : "Join: \(d.link)", d.notes.isEmpty ? nil : d.notes]
            .compactMap { $0 }
            .joined(separator: "\n")
        event.addAlarm(EKAlarm(relativeOffset: -15 * 60))
        do {
            try store.save(event, span: .thisEvent)
            d.added = true
            status = "Added “\(d.title)” to \(calendar.title)."
        } catch {
            status = "Could not save “\(d.title)”: \(error.localizedDescription)"
        }
    }

    func clear() {
        pasted = ""
        drafts = []
        status = ""
    }
}
