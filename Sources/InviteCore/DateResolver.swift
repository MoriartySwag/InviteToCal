import Foundation

/// Turns a date as written in a message ("Wednesday, December 30", "25/12/2026", "tomorrow") into YYYY-MM-DD.
public enum DateResolver {
    public static func iso(from text: String, today: Date = .now) -> String? {
        let s = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let cal = Calendar.current
        let base = cal.startOfDay(for: today)

        if s.contains("day after tomorrow") { return format(cal.date(byAdding: .day, value: 2, to: base)) }
        if s.contains("tomorrow") { return format(cal.date(byAdding: .day, value: 1, to: base)) }
        if s.contains("today") || s.contains("tonight") || s.contains("this evening") || s.contains("this afternoon") {
            return format(base)
        }

        if let d = numeric(s, cal: cal) { return format(d) }

        guard looksLikeDate(s),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        // Use a fixed reference so a bare weekday or "30 Dec" is read relative to `today`, not the real clock.
        let matches = detector.matches(in: s, range: NSRange(s.startIndex..., in: s))
        guard let m = matches.first(where: { looksLikeDate(String(s[Range($0.range, in: s)!])) }) ?? matches.first,
              let found = m.date else { return nil }
        let piece = String(s[Range(m.range, in: s)!])
        var date = cal.startOfDay(for: found)

        let hasYear = piece.range(of: #"\b\d{4}\b"#, options: .regularExpression) != nil
        if let weekdayOnly = weekdayOnly(piece) {
            // "Monday" alone: the next such day after the reference day.
            var c = DateComponents()
            c.weekday = weekdayOnly
            date = cal.nextDate(after: base, matching: c, matchingPolicy: .nextTime) ?? date
        } else if !hasYear {
            // The detector uses the real clock. Re-anchor month/day to the reference year,
            // and roll to next year if that is more than a week in the past.
            let md = cal.dateComponents([.month, .day], from: found)
            var c = DateComponents(year: cal.component(.year, from: base), month: md.month, day: md.day)
            c.calendar = cal
            if var d = cal.date(from: c) {
                if d < cal.date(byAdding: .day, value: -7, to: base) ?? base,
                   let next = cal.date(byAdding: .year, value: 1, to: d) { d = next }
                date = d
            }
        }
        return format(date)
    }

    /// Every calendar date written anywhere in the message, as YYYY-MM-DD.
    public static func mentioned(in text: String, today: Date = .now) -> Set<String> {
        var out = Set<String>()
        let s = text.lowercased()
        for word in ["day after tomorrow", "tomorrow", "today", "tonight"] where s.contains(word) {
            if let d = iso(from: word, today: today) { out.insert(d) }
            if word == "day after tomorrow" { break }
        }
        let ns = s as NSString
        if let re = try? NSRegularExpression(pattern: #"\d{1,2}[/.\-]\d{1,2}[/.\-](?:\d{4}|\d{2})\b"#) {
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                if let d = iso(from: ns.substring(with: m.range), today: today) { out.insert(d) }
            }
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            for m in detector.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                let piece = ns.substring(with: m.range)
                // The detector also reports bare times ("3 pm") as today's date. Ignore those.
                guard looksLikeDate(piece), let d = iso(from: piece, today: today) else { continue }
                out.insert(d)
            }
        }
        return out
    }

    private static let monthOrWeekday = try! NSRegularExpression(
        pattern: #"\b(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec)\b\.?|\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues|tue|wed|thurs|thur|thu|fri|sat|sun)\b|\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}"#,
        options: [.caseInsensitive])

    static func looksLikeDate(_ s: String) -> Bool {
        monthOrWeekday.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// 1 (Sunday) ... 7 (Saturday) if the text is only a weekday name, like "monday" or "on thu".
    private static func weekdayOnly(_ s: String) -> Int? {
        let words = s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { !["on", "this", "coming", "next", "the"].contains($0) }
        guard words.count == 1 else { return nil }
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        for (i, n) in names.enumerated() where words[0].hasPrefix(n) { return i + 1 }
        return nil
    }

    /// dd/mm/yyyy, dd-mm-yyyy and dd.mm.yyyy (or two-digit year), the order used in India.
    private static func numeric(_ s: String, cal: Calendar) -> Date? {
        guard let m = try? NSRegularExpression(pattern: #"(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4}|\d{2})\b"#)
                .firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let day = Int(s[Range(m.range(at: 1), in: s)!]),
              let month = Int(s[Range(m.range(at: 2), in: s)!]),
              var year = Int(s[Range(m.range(at: 3), in: s)!]) else { return nil }
        if year < 100 { year += 2000 }
        var parts = DateComponents(year: year, month: month, day: day)
        parts.calendar = cal
        guard let date = cal.date(from: parts), cal.component(.day, from: date) == day,
              cal.component(.month, from: date) == month else { return nil }
        return date
    }

    public static func format(_ date: Date?) -> String? {
        guard let date else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    public static func parse(_ iso: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: iso)
    }
}
