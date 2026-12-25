import Foundation

/// The code checks that run on the model's answer. Pure functions: no model, no calendar.
///
/// The model is good at deciding which words belong to which field, but it can invent, convert or
/// split things. These checks keep only what is really written in the message:
///  1. Message type: the model's answer, overridden by clear wording ("stands cancelled", "postponed to").
///  2. Grounding: a new meeting is kept only if its date and start time are written in the message.
///     Venue, link, meeting ID, passcode, organiser and participant names must appear too, or are cleared.
///  3. Merging: meetings on the same date at the same time, or inside another meeting's time, are one meeting.
///     Times listed under an "Agenda" heading belong to the meeting above it.
///  4. Titles: an empty title, one that is only a date ("Meeting on 12/01/2027"), or one whose words are
///     mostly not in the message (the model copied its prompt example), is replaced by the Subject/Topic
///     line or the first meaningful line of the message.
///  5. A missing end time becomes start + 1 hour.
public enum Checks {
    public static func apply(_ raw: RawRead, message: String, today: Date) -> ReadResult {
        let cleaned = MessageText.clean(message)
        let text = cleaned.text
        let ref = MessageText.referenceDay(stamp: cleaned.lastStamp, today: today)
        var notes: [String] = []

        // 1. Message type.
        var kind = kindFromModel(raw.messageType)
        if let k = kindFromWording(text), k != kind {
            // Clear wording wins: "postponed" is a reschedule, "stands cancelled" a cancellation.
            notes.append("Wording says \(k.rawValue); the model said \(raw.messageType).")
            kind = k
        }
        guard kind != .none else {
            if !raw.meetings.isEmpty { notes.append("Not a meeting message; ignored \(raw.meetings.count) meeting(s) from the model.") }
            return ReadResult(kind: .none, meetings: [], notes: notes, raw: raw)
        }

        let datesInText = DateResolver.mentioned(in: text, today: ref)
        let timesInText = TimeParser.mentioned(in: text)

        // 2. Grounding, per meeting.
        var meetings: [ReadMeeting] = []
        for r in raw.meetings {
            var m = ReadMeeting(kind: MeetingKind(kind))
            m.title = clean(r.title)
            m.evidence.title = r.title

            var date = groundedDate(r.dateText, text: text, dates: datesInText, ref: ref)
            var dateWord = r.dateText
            // A new meeting with a time but no date from the model, in a message that names exactly one date
            // ("today at 12:34 PM"): that date. Not for reschedules, where an empty new date means "to be
            // announced".
            if date == nil, kind == .new, !r.startText.isEmpty, datesInText.count == 1, let only = datesInText.first {
                date = only
                dateWord = ["day after tomorrow", "tomorrow", "today", "tonight"].first { text.lowercased().contains($0) } ?? ""
                notes.append("No date from the model for “\(clean(r.title))”; used the only date in the message.")
            }
            let oldDate = groundedDate(r.oldDateText, text: text, dates: datesInText, ref: ref)
            let time = groundedTime(r.startText, end: r.endText, times: timesInText)
            let oldTime = groundedTime(r.oldStartText, end: "", times: timesInText)

            m.date = date ?? ""
            if date != nil { m.evidence.date = dateWord }
            if let time {
                m.start = TimeParser.hhmm(time.start)
                m.evidence.start = r.startText
                if let e = time.end {
                    m.end = TimeParser.hhmm(e)
                    m.evidence.end = r.endText.isEmpty ? r.startText : r.endText
                }
            }
            m.oldDate = oldDate ?? ""
            if oldDate != nil { m.evidence.oldDate = r.oldDateText }
            if let oldTime { m.oldStart = TimeParser.hhmm(oldTime.start); m.evidence.oldStart = r.oldStartText }

            let label = m.title.isEmpty ? "a meeting" : "“\(m.title)”"
            switch m.kind {
            case .new:
                if date == nil {
                    notes.append(r.dateText.isEmpty ? "Skipped \(label): no date in the message."
                                                    : "Skipped \(label): the date “\(r.dateText)” is not in the message.")
                    continue
                }
                if time == nil {
                    notes.append(r.startText.isEmpty ? "Skipped \(label): no start time in the message."
                                                     : "Skipped \(label): the time “\(r.startText)” is not in the message.")
                    continue
                }
            case .reschedule:
                // A moved meeting keeps its date when only the time changes, and its time when only the date changes.
                if m.date.isEmpty, m.oldDate.isEmpty, datesInText.count == 1, let only = datesInText.first,
                   !m.start.isEmpty || !m.oldStart.isEmpty {
                    // "today's 4 pm call is moved to 5:30 pm": one date in the message, so both slots are on it.
                    m.date = only
                    m.oldDate = only
                }
                if m.date.isEmpty, !m.start.isEmpty, !m.oldDate.isEmpty { m.date = m.oldDate }
                if m.oldDate.isEmpty, !m.oldStart.isEmpty, m.oldStart != m.start, !m.date.isEmpty { m.oldDate = m.date }
                if m.oldDate.isEmpty && m.oldStart.isEmpty && !m.date.isEmpty {
                    // Only one slot given. If it is the only date and time written, it is the slot being
                    // moved, and the new one is unknown ("postponed, new date will be informed").
                    let times = TimeParser.tokens(in: text)
                    if datesInText.count <= 1 && times.count <= 1 {
                        m.oldDate = m.date; m.oldStart = m.start
                        m.evidence.oldDate = m.evidence.date; m.evidence.oldStart = m.evidence.start
                        m.date = ""; m.start = ""; m.end = ""
                        m.evidence.date = ""; m.evidence.start = ""; m.evidence.end = ""
                    }
                }
                if m.date == m.oldDate && m.start == m.oldStart && !m.oldDate.isEmpty {
                    // The model copied the same slot twice: the new slot is unknown.
                    m.date = ""; m.start = ""; m.end = ""
                    m.evidence.date = ""; m.evidence.start = ""; m.evidence.end = ""
                }
                if m.date.isEmpty && m.oldDate.isEmpty && m.start.isEmpty && m.oldStart.isEmpty && m.title.isEmpty { continue }
            case .cancel:
                if m.date.isEmpty && m.start.isEmpty && m.title.isEmpty { continue }
            }

            m.venue = grounded(r.venue, in: text, field: "venue", notes: &notes)
            if isTimeZoneLabel(m.venue, in: text) {
                notes.append("Cleared the venue “\(m.venue)”: it is a time zone label.")
                m.venue = ""
            }
            if !m.venue.isEmpty { m.evidence.venue = r.venue }
            let link = r.link.trimmingCharacters(in: .whitespaces)
            let linkOK = !link.contains(" ") && link.contains(".") && text.range(of: link, options: .caseInsensitive) != nil
            m.link = linkOK ? link : ""
            if !link.isEmpty && !linkOK { notes.append("Cleared the link “\(link)”: not a web address in the message.") }
            m.meetingID = digitsGrounded(r.meetingID, in: text) ? clean(r.meetingID) : ""
            m.passcode = grounded(r.passcode, in: text, field: "passcode", notes: &notes)
            m.organiser = grounded(r.organiser, in: text, field: "organiser", notes: &notes)
            m.participants = groundedNames(r.participants, in: text)
            m.agenda = r.agenda.trimmingCharacters(in: .whitespacesAndNewlines)
            if !m.agenda.isEmpty && !isTitleGrounded(m.agenda, in: text) {
                // The model sometimes fills the agenda with its own instructions ("Respond using the
                // following JSON format…"). An agenda is copied from the message; one that mostly is not, goes.
                notes.append("Cleared the agenda: it is mostly not in the message.")
                m.agenda = ""
            }
            meetings.append(m)
        }

        // A cancellation or reschedule the model returned no meeting for: build one from the dates written.
        if meetings.isEmpty, kind == .cancel || kind == .reschedule {
            var m = ReadMeeting(kind: MeetingKind(kind))
            let ordered = orderedDates(in: text, ref: ref)
            let times = TimeParser.tokens(in: text).map { TimeParser.hhmm(TimeParser.minutes($0)) }
            if kind == .cancel {
                m.date = ordered.first ?? ""
                m.start = times.first ?? ""
            } else {
                m.oldDate = ordered.first ?? ""
                m.oldStart = times.first ?? ""
                m.date = ordered.count > 1 ? ordered[1] : ""
                m.start = times.count > 1 ? times[1] : ""
            }
            meetings.append(m)
            notes.append("The model found no meeting; used the dates and times written in the message.")
        }

        // 5. End times (before merging, so overlap checks can use them).
        for i in meetings.indices where meetings[i].end.isEmpty && !meetings[i].start.isEmpty && meetings[i].kind != .cancel {
            if let s = TimeParser.minutes(fromHHMM: meetings[i].start) {
                meetings[i].end = TimeParser.hhmm(min(s + 60, 23 * 60 + 59))
                meetings[i].endGuessed = true
            }
        }
        for i in meetings.indices {
            // "11 – 1" read as 11:00–01:00: move the end to the afternoon.
            if let s = TimeParser.minutes(fromHHMM: meetings[i].start), let e = TimeParser.minutes(fromHHMM: meetings[i].end), e <= s {
                if e + 720 > s, e + 720 < 1440 { meetings[i].end = TimeParser.hhmm(e + 720) }
                else { meetings[i].end = TimeParser.hhmm(min(s + 60, 1439)); meetings[i].endGuessed = true }
            }
        }

        // 3. Merging.
        let before = meetings.count
        meetings = merge(meetings, text: text)
        if meetings.count < before {
            notes.append("Merged \(before) entries into \(meetings.count) meeting(s): same time, or agenda items of one meeting.")
        }

        // 4. Titles. First take dates and times out of the title ("4 pm call with Northwind" -> "Call with Northwind").
        for i in meetings.indices where !isWeakTitle(meetings[i].title) {
            let polished = polishTitle(meetings[i].title)
            if !isWeakTitle(polished) { meetings[i].title = polished }
        }
        for i in meetings.indices where isWeakTitle(meetings[i].title) || !isTitleGrounded(meetings[i].title, in: text) {
            let fallback = fallbackTitle(text, meetings.count == 1 ? nil : meetings[i])
            if !fallback.isEmpty, fallback != meetings[i].title {
                let t = meetings[i].title
                notes.append(t.isEmpty ? "No title from the model; used “\(fallback)”."
                             : isWeakTitle(t) ? "Title “\(t)” looks like a date; used “\(fallback)”."
                             : "Title “\(t)” is mostly not in the message; used “\(fallback)”.")
                meetings[i].title = fallback
                meetings[i].evidence.title = fallback
            }
        }

        // Single meeting: pick up a link, ID or passcode the model missed.
        if meetings.count == 1 {
            fillMissed(&meetings[0], text: text)
        }

        let finalKind: MessageKind = meetings.isEmpty ? .none : kind
        return ReadResult(kind: finalKind, meetings: meetings, notes: notes, raw: raw)
    }

    // MARK: Message type

    static func kindFromModel(_ s: String) -> MessageKind {
        switch s.lowercased() {
        case "invite": return .new
        case "reschedule": return .reschedule
        case "cancellation", "cancel": return .cancel
        default: return .none
        }
    }

    private static let cancelWords = try! NSRegularExpression(
        pattern: #"\b(stands? cancell?ed|(is|has been|have been|are|stand|been|stands|now) cancell?ed|cancell?ed\b(?! and)|called off|will not be held|won'?t be held|shall not be held|stands withdrawn)"#,
        options: [.caseInsensitive])
    private static let rescheduleWords = try! NSRegularExpression(
        pattern: #"\b(postponed|re-?scheduled|preponed|deferred|(?:has been |is |been )?(?:moved|shifted|changed|advanced) (?:to|from)|revised (?:date|time|timing)s?|new (?:date|time|timing)s?)\b"#,
        options: [.caseInsensitive])

    /// Clear wording overrides the model's message type.
    public static func kindFromWording(_ text: String) -> MessageKind? {
        let r = NSRange(text.startIndex..., in: text)
        if rescheduleWords.firstMatch(in: text, range: r) != nil { return .reschedule }
        if cancelWords.firstMatch(in: text, range: r) != nil { return .cancel }
        return nil
    }

    // MARK: Grounding

    static func groundedDate(_ dateText: String, text: String, dates: Set<String>, ref: Date) -> String? {
        let t = dateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let iso = DateResolver.iso(from: t, today: ref) else { return nil }
        // Either the copied text is in the message, or the message states the same calendar date some other way.
        if MessageText.contains(text, t) && (DateResolver.looksLikeDate(t) || isRelativeDay(t) || dates.contains(iso)) { return iso }
        return dates.contains(iso) ? iso : nil
    }

    private static func isRelativeDay(_ s: String) -> Bool {
        let l = s.lowercased()
        return ["today", "tomorrow", "tonight"].contains { l.contains($0) }
    }

    static func groundedTime(_ startText: String, end endText: String, times: Set<Int>) -> (start: Int, end: Int?)? {
        let t = startText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, var parsed = TimeParser.parse(t, endHint: endText) else { return nil }
        guard times.contains(parsed.start) else { return nil }
        if parsed.end == nil, !endText.isEmpty, let e = TimeParser.parse(endText) {
            parsed.end = e.start
        }
        if let e = parsed.end, !times.contains(e) { parsed.end = nil }
        return parsed
    }

    private static func grounded(_ value: String, in text: String, field: String, notes: inout [String]) -> String {
        let v = clean(value)
        guard !v.isEmpty else { return "" }
        if MessageText.contains(text, v) { return v }
        notes.append("Cleared the \(field) “\(v)”: not in the message.")
        return ""
    }

    private static func digitsGrounded(_ value: String, in text: String) -> Bool {
        let d = value.filter(\.isNumber)
        guard d.count >= 4 else { return !value.isEmpty && MessageText.contains(text, value) }
        return text.filter(\.isNumber).contains(d)
    }

    private static func groundedNames(_ value: String, in text: String) -> String {
        let parts = value
            .replacingOccurrences(of: " and ", with: ",")
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" })
            .map { clean(String($0)) }
            .filter { !$0.isEmpty && MessageText.contains(text, $0) }
        var seen = Set<String>()
        return parts.filter { seen.insert($0.lowercased()).inserted }.joined(separator: ", ")
    }

    private static func orderedDates(in text: String, ref: Date) -> [String] {
        // Dates in the order they are written, by scanning line by line with the detector.
        var out: [String] = []
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return out }
        let ns = text as NSString
        var found: [(Int, String)] = []
        for m in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let piece = ns.substring(with: m.range)
            if DateResolver.looksLikeDate(piece) || isRelativeDay(piece), let d = DateResolver.iso(from: piece, today: ref) {
                found.append((m.range.location, d))
            }
        }
        if let re = try? NSRegularExpression(pattern: #"\b(today|tomorrow|day after tomorrow)\b"#, options: [.caseInsensitive]) {
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) where !found.contains(where: { $0.0 == m.range.location }) {
                if let d = DateResolver.iso(from: ns.substring(with: m.range), today: ref) { found.append((m.range.location, d)) }
            }
        }
        for (_, d) in found.sorted(by: { $0.0 < $1.0 }) where out.last != d { out.append(d) }
        return out
    }

    private static func fillMissed(_ m: inout ReadMeeting, text: String) {
        if m.link.isEmpty {
            let meetingHosts = ["meet.google", "zoom.us", "teams.microsoft", "teams.live", "webex", "gotomeeting", "bharatvc", "vc.gov.in", "jitsi"]
            if let l = MessageText.links(in: text).first(where: { link in meetingHosts.contains { link.lowercased().contains($0) } }) {
                m.link = l
            }
        }
        let ns = text as NSString
        if m.meetingID.isEmpty,
           let re = try? NSRegularExpression(pattern: #"meeting\s*(?:id|number|no\.?)\s*[:\-]?\s*(\d[\d ]{6,}\d)"#, options: [.caseInsensitive]),
           let r = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            m.meetingID = ns.substring(with: r.range(at: 1)).trimmingCharacters(in: .whitespaces)
        }
        if m.passcode.isEmpty,
           let re = try? NSRegularExpression(pattern: #"(?:passcode|password|pass code|pwd)\s*[:\-]?\s*([A-Za-z0-9@#$%^&*!]{3,})"#, options: [.caseInsensitive]),
           let r = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            m.passcode = ns.substring(with: r.range(at: 1))
        }
    }

    // MARK: Merging

    static func merge(_ input: [ReadMeeting], text: String) -> [ReadMeeting] {
        let agendaAt = agendaHeadingLocation(text)
        func position(_ m: ReadMeeting) -> Int? {
            guard !m.evidence.start.isEmpty, let r = MessageText.locate(m.evidence.start, in: text) else { return nil }
            return text.distance(from: text.startIndex, to: r.lowerBound)
        }
        var out: [ReadMeeting] = []
        for m in input {
            let s = TimeParser.minutes(fromHHMM: m.start)
            let pos = position(m)
            let target = out.firstIndex { o in
                guard o.kind == m.kind, o.date == m.date else { return false }
                if o.start == m.start && o.oldStart == m.oldStart { return true }
                guard let os = TimeParser.minutes(fromHHMM: o.start), let oe = TimeParser.minutes(fromHHMM: o.end), let s else { return false }
                // Inside the other meeting's time.
                if s > os && s < oe { return true }
                // Listed under an "Agenda" heading that comes after the other meeting's time.
                if let agendaAt, let pos, let opos = position(o), opos < agendaAt, pos > agendaAt { return true }
                return false
            }
            if let t = target { absorb(&out[t], m) } else { out.append(m) }
        }
        return out
    }

    private static func absorb(_ into: inout ReadMeeting, _ m: ReadMeeting) {
        if isWeakTitle(into.title) && !isWeakTitle(m.title) {
            into.title = m.title
            into.evidence.title = m.evidence.title
        } else if !m.title.isEmpty, m.title.lowercased() != into.title.lowercased(), !isWeakTitle(m.title),
                  !into.agenda.lowercased().contains(m.title.lowercased()) {
            into.agenda = [into.agenda, m.title].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        if !m.agenda.isEmpty, !into.agenda.contains(m.agenda) {
            into.agenda = [into.agenda, m.agenda].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        // Keep the widest time span.
        if let ie = TimeParser.minutes(fromHHMM: into.end), let me = TimeParser.minutes(fromHHMM: m.end), me > ie, !m.endGuessed {
            into.end = m.end
            into.endGuessed = false
        }
        for kp in [\ReadMeeting.venue, \.link, \.meetingID, \.passcode, \.organiser, \.participants] where into[keyPath: kp].isEmpty {
            into[keyPath: kp] = m[keyPath: kp]
        }
        if into.evidence.venue.isEmpty { into.evidence.venue = m.evidence.venue }
    }

    private static func agendaHeadingLocation(_ text: String) -> Int? {
        guard let re = try? NSRegularExpression(pattern: #"^[\s*_]*(agenda|programme|program|schedule of the day|itinerary)\b"#, options: [.caseInsensitive, .anchorsMatchLines]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range, in: text) else { return nil }
        return text.distance(from: text.startIndex, to: r.lowerBound)
    }

    // MARK: Titles

    private static let filler: Set<String> = [
        "meeting", "meetings", "meet", "on", "at", "the", "a", "an", "for", "of", "invite", "invitation", "call",
        "scheduled", "schedule", "is", "will", "be", "held", "dated", "date", "time", "from", "to", "sir", "madam",
        "dear", "all", "please", "join", "reminder", "gentle", "hi", "hello", "regarding", "re", "fwd", "fw", "today",
        "tomorrow", "am", "pm", "hrs", "and", "with", "in", "kind", "attention", "new", "important", "urgent", "vc",
        "online", "physical", "update", "noon", "st", "nd", "rd", "th", "subject", "sub", "this", "next", "via",
    ]
    private static let calendarWords = try! NSRegularExpression(
        pattern: #"\b(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec)\b\.?|\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues|tue|wed|thurs|thur|thu|fri|sat|sun)\b"#,
        options: [.caseInsensitive])

    /// Empty, or nothing left once dates, times and words like "meeting on" are removed.
    /// True when at least half of the title's meaningful words appear in the message. A small model sometimes
    /// returns the example title from its instructions ("Review of data policy draft") for an unrelated
    /// message; that title shares at most a word or two with the text. A word counts as found if the message
    /// has it, or its first five letters (so "reviewed" matches "review").
    public static func isTitleGrounded(_ title: String, in text: String) -> Bool {
        let hay = text.lowercased()
        let words = title.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count >= 3 && !filler.contains($0) }
        guard !words.isEmpty else { return true }
        let found = words.filter { w in hay.contains(w) || (w.count > 5 && hay.contains(w.prefix(5))) }.count
        return found * 2 >= words.count
    }

    public static func isWeakTitle(_ title: String) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return true }
        let ns = t as NSString
        var stripped = calendarWords.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: ns.length), withTemplate: " ")
        stripped = stripped.replacingOccurrences(of: #"\d+"#, with: " ", options: .regularExpression)
        let words = stripped.lowercased()
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)
            .filter { !filler.contains($0) }
        return words.joined().count < 3
    }

    private static let labelLine = try! NSRegularExpression(
        pattern: #"^\s*(date|day|time|timing|timings|when|venue|where|location|place|link|join|meeting link|meeting id|passcode|password|id|agenda|participants|attendees|organi[sz]er|from|to|cc|regards|thanks|thank you)\b\s*[:\-]?"#,
        options: [.caseInsensitive])
    private static let titleLabel = try! NSRegularExpression(
        pattern: #"^\s*(subject|sub|topic|title|regarding|re|meeting on|meeting about)\s*[:\-–]\s*(.+)$"#,
        options: [.caseInsensitive])
    private static let greeting = try! NSRegularExpression(
        pattern: #"^\s*(dear|hi|hello|respected|good (morning|afternoon|evening)|greetings|sir|madam|all)\b[^a-z]*([a-z ,/]{0,25})[,!.]?\s*$"#,
        options: [.caseInsensitive])

    /// A Subject/Topic line if there is one, otherwise the first line that is not a greeting, a label line
    /// ("Venue: ...") or only a date. For several meetings, the line holding that meeting's time.
    static func fallbackTitle(_ text: String, _ meeting: ReadMeeting?) -> String {
        let lines = text.components(separatedBy: .newlines).map { line in
            line.replacingOccurrences(of: #"[*_~]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }

        if let meeting, !meeting.evidence.start.isEmpty,
           let line = lines.first(where: { MessageText.locate(meeting.evidence.start, in: $0) != nil }) {
            let t = shorten(stripDatesAndTimes(line))
            if !isWeakTitle(t) { return t }
        }
        for line in lines {
            let ns = line as NSString
            if let m = titleLabel.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let t = shorten(ns.substring(with: m.range(at: 2)))
                if !isWeakTitle(t) { return t }
            }
        }
        for line in lines {
            let r = NSRange(location: 0, length: (line as NSString).length)
            if greeting.firstMatch(in: line, range: r) != nil { continue }
            if labelLine.firstMatch(in: line, range: r) != nil { continue }
            if line.lowercased().hasPrefix("http") { continue }
            let t = shorten(polishTitle(subjectPart(stripDatesAndTimes(line))))
            if !isWeakTitle(t) { return t }
        }
        return ""
    }

    /// The subject of a sentence used as a title: "The review meeting on X scheduled for … has been
    /// postponed" -> "The review meeting on X". Cuts at the first verb after at least two words.
    public static func subjectPart(_ line: String) -> String {
        let verb = #"\s+(scheduled|has been|have been|had been|is|are|was|were|stands|stand|will|shall|would|postponed|rescheduled|preponed|cancelled|canceled|moved)\b"#
        guard let r = line.range(of: verb, options: [.regularExpression, .caseInsensitive]) else { return line }
        let head = String(line[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        return head.split(separator: " ").count >= 2 ? head : line
    }

    /// Removes dates, times and "today's" from a title and capitalises the first letter.
    static func polishTitle(_ title: String) -> String {
        var s = title.replacingOccurrences(of: #"\b(today|tomorrow|tonight)('s|’s)?\b"#, with: " ", options: [.regularExpression, .caseInsensitive])
        s = stripDatesAndTimes(s)
        s = s.replacingOccurrences(of: #"^(the|a|an|on|at)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard let first = s.first else { return title }
        return first.uppercased() + s.dropFirst()
    }

    /// "Chennai, Kolkata, Mumbai, New Delhi" after "(UTC+05:30)" in a Teams or Outlook invite.
    private static func isTimeZoneLabel(_ venue: String, in text: String) -> Bool {
        guard !venue.isEmpty else { return false }
        if venue.range(of: #"^\(?\s*(UTC|GMT)"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        for line in text.components(separatedBy: .newlines) where MessageText.locate(venue, in: line) != nil {
            if line.range(of: #"\((UTC|GMT)[+\-−]?\d{0,2}:?\d{0,2}\)\s*"# + NSRegularExpression.escapedPattern(for: venue), options: [.regularExpression, .caseInsensitive]) != nil {
                return true
            }
        }
        return false
    }

    private static func stripDatesAndTimes(_ line: String) -> String {
        var s = line
        let ns = s as NSString
        // Remove times, then numeric dates, then "on <date>" fragments, then leading list markers.
        var ranges = TimeParser.tokens(in: s).map(\.range)
        if let re = try? NSRegularExpression(pattern: #"\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}"#) {
            ranges += re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map(\.range)
        }
        if let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            ranges += d.matches(in: s, range: NSRange(location: 0, length: ns.length)).map(\.range)
        }
        // Merge overlapping ranges, then cut from the end so earlier ranges stay valid.
        var merged: [NSRange] = []
        for r in ranges.sorted(by: { $0.location < $1.location }) {
            if let last = merged.last, r.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, r)
            } else {
                merged.append(r)
            }
        }
        for r in merged.reversed() {
            if let rr = Range(r, in: s) { s.replaceSubrange(rr, with: " ") }
        }
        s = s.replacingOccurrences(of: #"^\s*(\d+[.)]|[-•●▪︎]|\(\w\))\s*"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+(on|at|from|to|by|,|-|–)(\s+(on|at|from|to|by|,|-|–))*\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: CharacterSet(charactersIn: " ,:-–—.;"))
    }

    private static func shorten(_ s: String) -> String {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " ,:-–—.;"))
        if t.count <= 80 { return t }
        let cut = t.prefix(80)
        if let sp = cut.lastIndex(of: " ") { return String(cut[..<sp]) + "…" }
        return String(cut) + "…"
    }

    static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"[*_~]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension MeetingKind {
    init(_ k: MessageKind) {
        switch k {
        case .reschedule: self = .reschedule
        case .cancel: self = .cancel
        default: self = .new
        }
    }
}
