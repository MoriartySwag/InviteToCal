// core-check: fast checks of the pure logic in InviteCore. No model and no calendar access needed.
//   swift run core-check
import Foundation
import InviteCore

var failures = 0
var count = 0
func check(_ ok: Bool, _ what: String, file: String = #file, line: Int = #line) {
    count += 1
    if !ok { failures += 1; print("✗ line \(line): \(what)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ what: String, line: Int = #line) {
    check(a == b, "\(what): got \(a), expected \(b)", line: line)
}

let today = DateResolver.parse("2026-12-24")!.addingTimeInterval(9 * 3600)

// MARK: TimeParser
func t(_ s: String, _ hint: String = "") -> String {
    guard let p = TimeParser.parse(s, endHint: hint) else { return "nil" }
    return TimeParser.hhmm(p.start) + (p.end.map { "-" + TimeParser.hhmm($0) } ?? "")
}
eq(t("3.30pm"), "15:30", "3.30pm")
eq(t("12 PM"), "12:00", "12 PM")
eq(t("12:00pm – 1:00pm"), "12:00-13:00", "range with dash")
eq(t("1530 hrs"), "15:30", "1530 hrs")
eq(t("15:30"), "15:30", "24h")
eq(t("10 AM"), "10:00", "10 AM")
eq(t("12 noon"), "12:00", "12 noon")
eq(t("3"), "15:00", "bare 3 is afternoon")
eq(t("9"), "09:00", "bare 9 is morning")
eq(t("11", "12:30 pm"), "11:00", "11 to 12:30 pm")
eq(t("3", "4 pm"), "15:00", "3 to 4 pm")
eq(t("10:00-11:00"), "10:00-11:00", "10:00-11:00")
eq(t("4:00 PM-5:00 PM"), "16:00-17:00", "4:00 PM-5:00 PM")
eq(t("11 am to 12 noon"), "11:00-12:00", "11 am to 12 noon")
eq(t("10.30 a.m."), "10:30", "a.m. with dots")
check(TimeParser.tokens(in: "Date: 12.01.2027").isEmpty, "12.01.2027 is a date, not a time")
check(TimeParser.tokens(in: "Meeting ID 123 456 789, Room 4").isEmpty, "IDs and room numbers are not times")
check(TimeParser.mentioned(in: "at 3 to 4 pm").contains(15 * 60), "3 in '3 to 4 pm' is a time")

// MARK: DateResolver
eq(DateResolver.iso(from: "Wednesday, December 30", today: today), "2026-12-30", "weekday month day")
eq(DateResolver.iso(from: "25/12/2026", today: today), "2026-12-25", "dd/mm/yyyy")
eq(DateResolver.iso(from: "12/01/2027", today: today), "2027-01-12", "dd/mm is Indian order")
eq(DateResolver.iso(from: "tomorrow", today: today), "2026-12-25", "tomorrow")
eq(DateResolver.iso(from: "4 January", today: today), "2027-01-04", "January without year is next year")
eq(DateResolver.iso(from: "Mon 28 Dec", today: today), "2026-12-28", "Mon 28 Dec")
eq(DateResolver.iso(from: "Monday", today: today), "2026-12-28", "bare weekday")
check(!DateResolver.mentioned(in: "send the file by 5 pm", today: today).contains("2026-12-24"), "a bare time is not a date")

// MARK: MessageText
let c = MessageText.clean("[24/12/2026, 10:12] Anand (IT): *Meeting*\n[24/12/2026, 10:13] Anand (IT): Room 4")
eq(c.text, "*Meeting*\nRoom 4", "WhatsApp prefixes removed")
eq(c.lastStamp.flatMap { DateResolver.format($0) }, "2026-12-24", "timestamp kept as reference")

// MARK: Titles
check(Checks.isWeakTitle(""), "empty title is weak")
check(Checks.isWeakTitle("Meeting on 12/01/2027"), "date-only title is weak")
check(Checks.isWeakTitle("Meeting on Wednesday, December 30 at 3 pm"), "weekday date title is weak")
check(!Checks.isWeakTitle("Budget review"), "real title is fine")
check(!Checks.isWeakTitle("Meeting with Acme.AI"), "meeting with someone is fine")
check(!Checks.isTitleGrounded("Review of data policy draft", in: "The review meeting on Privacy Rules implementation is postponed."),
      "prompt example title for an unrelated message is not grounded")
check(Checks.isTitleGrounded("Review of Privacy Rules implementation", in: "The review meeting on Privacy Rules implementation is postponed."),
      "title from the message is grounded")
check(Checks.isTitleGrounded("Call with Northwind", in: "today's 4 pm call with the Northwind team"), "short grounded title")
check(Checks.subjectPart("The review meeting on Privacy Rules implementation scheduled for has been postponed") == "The review meeting on Privacy Rules implementation",
      "sentence title is cut before the verb")
check(Checks.subjectPart("Budget review") == "Budget review", "short title is kept")
check(Checks.isTitleGrounded("Quarterly reviews", in: "Quarterly reviewing of rollout"), "word stems count as found")

// Title polish removes times and "today's".
do {
    let msg = "Sir, today's 4 pm call with the Northwind team is moved to 5:30 pm. Same Teams link."
    var m = rm("4 pm call with the Northwind team", "", "5:30 pm"); m.oldStartText = "4 pm"; m.link = "same Teams link"
    let r = Checks.apply(raw("reschedule", [m]), message: msg, today: today)
    eq(r.meetings.first?.title, "Call with the Northwind team", "time taken out of title")
    eq(r.meetings.first?.link, "", "a phrase is not a link")
    eq(r.meetings.first?.date, "2026-12-24", "time-only move stays on the one date written")
}

// MARK: Checks on fixed model answers (no model call)
func raw(_ type: String, _ ms: [RawMeeting]) -> RawRead { RawRead(messageType: type, meetings: ms) }
func rm(_ title: String, _ date: String, _ start: String, _ end: String = "", agenda: String = "") -> RawMeeting {
    var m = RawMeeting(); m.title = title; m.dateText = date; m.startText = start; m.endText = end; m.agenda = agenda; return m
}

// Invented time in casual chat is dropped.
do {
    let msg = "Let's catch up tomorrow over coffee?"
    let r = Checks.apply(raw("invite", [rm("Coffee", "tomorrow", "5 pm")]), message: msg, today: today)
    eq(r.meetings.count, 0, "invented time dropped")
    eq(r.kind, .none, "kind none when nothing is left")
}
// Invented date is dropped.
do {
    let msg = "Review at 3 pm please."
    let r = Checks.apply(raw("invite", [rm("Review", "Monday, 28 December", "3 pm")]), message: msg, today: today)
    eq(r.meetings.count, 0, "invented date dropped")
}
// No date from the model, but the message says "today": that date.
do {
    let msg = "Quick sync on the onboarding plan today at 12:34 PM to 1:34 PM.\nVenue: Room 311"
    let r = Checks.apply(raw("invite", [rm("Quick sync on the onboarding plan", "", "12:34 PM", "1:34 PM")]), message: msg, today: today)
    eq(r.meetings.count, 1, "missing date filled from the only date in the message")
    eq(r.meetings.first?.date, DateResolver.format(today), "filled date is today")
}
// An agenda that is not in the message (the model echoed its instructions) is cleared.
do {
    let msg = "Quick sync today at 12:34 PM.\nVenue: Room 311"
    let r = Checks.apply(raw("invite", [rm("Quick sync", "today", "12:34 PM", "", agenda: "Respond using the following JSON format: {\"type\": \"object\"}")]),
                         message: msg, today: today)
    eq(r.meetings.first?.agenda ?? "x", "", "echoed instructions are not an agenda")
}
// …but not for a reschedule whose new date is not given.
do {
    let msg = "The steering committee meeting scheduled for tomorrow at 11:30 AM is postponed. New date to follow."
    var m = rm("Steering committee", "", "")
    m.oldDateText = "tomorrow"; m.oldStartText = "11:30 AM"
    let r = Checks.apply(raw("reschedule", [m]), message: msg, today: today)
    eq(r.meetings.first?.date ?? "", "", "reschedule keeps an unknown new date empty")
}
// Agenda items split into meetings at the same time are merged.
do {
    let msg = "Subject: Migration review\nDate: 05/01/2027\nTime: 11:00 AM to 1:00 PM\nAgenda:\n1. Status\n2. Costing\n3. Audit"
    let r = Checks.apply(raw("invite", [rm("Status", "05/01/2027", "11:00 AM", "1:00 PM"),
                                        rm("Costing", "05/01/2027", "11:00 AM", "1:00 PM"),
                                        rm("Audit", "05/01/2027", "11:00 AM", "1:00 PM")]), message: msg, today: today)
    eq(r.meetings.count, 1, "same-slot entries merged")
    check(r.meetings.first?.agenda.contains("Costing") == true, "merged titles kept in agenda")
}
// Agenda time slots inside the meeting are merged.
do {
    let msg = "Workshop on 28/12/2026 from 10:00 AM to 12:30 PM\nAgenda\n10:00 – 10:15 Welcome\n10:15 – 11:00 Demo"
    let r = Checks.apply(raw("invite", [rm("Workshop", "28/12/2026", "10:00 AM", "12:30 PM"),
                                        rm("Welcome", "28/12/2026", "10:00", "10:15"),
                                        rm("Demo", "28/12/2026", "10:15", "11:00")]), message: msg, today: today)
    eq(r.meetings.count, 1, "agenda time slots merged")
    eq(r.meetings.first?.end, "12:30", "kept the main end time")
}
// Two real meetings stay apart.
do {
    let msg = "1. Kickoff on 25 Dec 2026 from 10 AM to 11 AM\n2. Budget review on 25 Dec 2026, 4 pm - 5 pm"
    let r = Checks.apply(raw("invite", [rm("Kickoff", "25 Dec 2026", "10 AM", "11 AM"), rm("Budget review", "25 Dec 2026", "4 pm", "5 pm")]),
                         message: msg, today: today)
    eq(r.meetings.count, 2, "two meetings kept")
}
// Weak title replaced by the Topic line; missing end is start + 1 hour.
do {
    let msg = "Meeting on 12/01/2027 at 10.30 am\nVenue: Committee Room\nTopic: identity API onboarding"
    let r = Checks.apply(raw("invite", [rm("Meeting on 12/01/2027", "12/01/2027", "10.30 am")]), message: msg, today: today)
    eq(r.meetings.first?.title, "identity API onboarding", "title from Topic line")
    eq(r.meetings.first?.end, "11:30", "default one hour")
    eq(r.meetings.first?.endGuessed, true, "end marked as guessed")
}
// Wording overrides the model's type.
do {
    let msg = "The meeting on 29/12/2026 at 11:00 AM stands cancelled."
    let r = Checks.apply(raw("invite", [rm("Audit meeting", "29/12/2026", "11:00 AM")]), message: msg, today: today)
    eq(r.kind, .cancel, "stands cancelled is a cancellation")
}
// A venue not in the message is cleared.
do {
    let msg = "Review on 29/12/2026 at 11:00 AM in Room 5"
    var m = rm("Review", "29/12/2026", "11:00 AM"); m.venue = "Board Room"
    let r = Checks.apply(raw("invite", [m]), message: msg, today: today)
    eq(r.meetings.first?.venue, "", "invented venue cleared")
}

// MARK: Calendar logic (plain data, no EventKit)
func at(_ iso: String, _ hhmm: String) -> Date { Slot.date(iso, hhmm)! }
let events = [
    EventSnapshot(eventID: "a", title: "Review of Privacy Rules implementation", start: at("2026-12-28", "15:00"), end: at("2026-12-28", "16:00"), notes: Tag.line),
    EventSnapshot(eventID: "b", title: "Privacy rules – internal prep", start: at("2026-12-28", "11:00"), end: at("2026-12-28", "12:00")),
    EventSnapshot(eventID: "c", title: "Lunch", start: at("2026-12-28", "13:00"), end: at("2026-12-28", "14:00")),
    EventSnapshot(eventID: "d", title: "Holiday", start: at("2026-12-28", "00:00"), end: at("2026-12-29", "00:00"), isAllDay: true),
    EventSnapshot(eventID: "e", title: "Steering Committee", start: at("2027-01-20", "11:30"), end: at("2027-01-20", "12:30")),
]
do {
    let m = EventMatcher.candidates(title: "Review meeting on Privacy Rules", date: at("2026-12-28", "00:00"), time: 15 * 60, among: events)
    eq(m.first?.event.eventID, "a", "best match: similar title, same day and time, tagged")
    check(m.contains { $0.event.eventID == "b" }, "similar title on the same day is also offered")
    check(!m.contains { $0.event.eventID == "c" }, "unrelated event not offered")
    check(!m.contains { $0.event.eventID == "d" }, "all-day event not offered")
    let s = EventMatcher.candidates(title: "Steering Committee meeting", date: nil, time: nil, among: events)
    eq(s.first?.event.eventID, "e", "title alone finds an event with no date given")
    let slotOnly = EventMatcher.candidates(title: "Something else", date: at("2026-12-28", "00:00"), time: 13 * 60, among: events)
    eq(slotOnly.first?.event.eventID, "c", "exact slot matches even with a different title")
}
do {
    let c = Clash.find(start: at("2026-12-28", "15:30"), end: at("2026-12-28", "16:30"), among: events)
    eq(c.map(\.eventID), ["a"], "overlap found, all-day ignored")
    eq(Clash.find(start: at("2026-12-28", "12:00"), end: at("2026-12-28", "13:00"), among: events).count, 0, "touching edges do not clash")
    eq(Clash.find(start: at("2026-12-28", "15:30"), end: at("2026-12-28", "16:30"), among: events, ignoring: events[0].id).count, 0, "the event being moved does not clash with itself")
}
do {
    eq(Tag.add(to: ""), Tag.line, "tag on empty notes")
    eq(Tag.add(to: "Join: x"), "Join: x\n\n" + Tag.line, "tag after notes")
    eq(Tag.add(to: Tag.add(to: "x")), Tag.add(to: "x"), "tag added once")
}
do {
    var m = ReadMeeting(kind: .reschedule); m.date = "2027-01-04"; m.start = ""
    let r = Slot.rescheduled(m, from: events[0])
    eq(r.map { Slot.hhmm($0.start) }, "15:00", "date-only move keeps the time")
    eq(r.map { $0.end.timeIntervalSince($0.start) }, 3600, "keeps the length")
    m.date = ""; m.start = "17:30"
    eq(Slot.rescheduled(m, from: events[0]).flatMap { DateResolver.format($0.start) }, "2026-12-28", "time-only move keeps the day")
    m.date = ""; m.start = ""
    check(Slot.rescheduled(m, from: events[0]) == nil, "no new slot when the message gives none")
}

print(failures == 0 ? "core-check: all \(count) checks passed" : "core-check: \(failures) of \(count) checks failed")
exit(failures == 0 ? 0 : 1)
