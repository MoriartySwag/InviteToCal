import Foundation

/// Turns a date as written in a message ("Wednesday, December 30", "25/12/2026", "tomorrow") into YYYY-MM-DD.
enum DateResolver {
    static func iso(from text: String, today: Date = .now) -> String? {
        let s = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let cal = Calendar.current
        let base = cal.startOfDay(for: today)

        if s.contains("day after tomorrow") { return format(cal.date(byAdding: .day, value: 2, to: base)) }
        if s.contains("tomorrow") { return format(cal.date(byAdding: .day, value: 1, to: base)) }
        if s.contains("today") { return format(base) }

        if let d = numeric(s, cal: cal) { return format(d) }

        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let found = detector.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))?.date else { return nil }
        var date = cal.startOfDay(for: found)
        let hasYear = s.range(of: #"\b\d{4}\b"#, options: .regularExpression) != nil
        // A date without a year that already passed (more than a week ago) means next year.
        if !hasYear, date < cal.date(byAdding: .day, value: -7, to: base) ?? base,
           let next = cal.date(byAdding: .year, value: 1, to: date) {
            date = next
        }
        return format(date)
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
        guard let date = cal.date(from: parts), cal.component(.day, from: date) == day else { return nil }
        return date
    }

    private static func format(_ date: Date?) -> String? {
        guard let date else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
