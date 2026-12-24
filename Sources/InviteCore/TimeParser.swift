import Foundation

/// Reads clock times as people write them: "3.30pm", "12 PM", "1530 hrs", "15:30", "12 noon", "10 to 11 am".
public enum TimeParser {
    public enum Meridiem: Sendable { case am, pm }

    /// One time found in text. `hour` is as written (1–12 when a meridiem is given).
    public struct Token: Sendable, Equatable {
        public var hour: Int
        public var minute: Int
        public var meridiem: Meridiem?
        /// True for 24-hour forms like "15:30" or "1530 hrs", where no am/pm guess is needed.
        public var is24h: Bool
        public var range: NSRange
    }

    private static let mer = #"(a\.?\s?m\.?|p\.?\s?m\.?)(?![a-z])"#
    private static let patterns: [(NSRegularExpression, Kind)] = [
        (re(#"(?<![\d./:])([01]?\d|2[0-3])([0-5]\d)\s*(?:hrs|hours|hr|h)\b"#), .hhmmHrs),
        (re(#"(?<![\d./:])([01]?\d|2[0-3])[:.]([0-5]\d)(?![\d]|[./]\d)\s*"# + "(?:" + mer + ")?"), .hmm),
        (re(#"(?<![\d./:])(1[0-2]|0?[1-9])\s*"# + mer), .hMer),
        (re(#"\b(?:12\s*)?(noon|midday)\b"#), .noon),
        // A bare hour that starts a range ending in am/pm: the "3" in "3 to 4 pm".
        (re(#"(?<![\d./:])(1[0-2]|0?[1-9])(?=\s*(?:-|–|—|to|till|until)\s*(?:1[0-2]|0?[1-9])(?:[:.][0-5]\d)?\s*(?:a\.?\s?m|p\.?\s?m|noon))"#), .bare),
        // A bare hour after "at"/"from"/"by": "at 3", "from 10".
        (re(#"(?<=\b(?:at|from|by|till|until|between)\s)(1[0-2]|0?[1-9])(?![\d:.]|\s*(?:a\.?\s?m|p\.?\s?m|o'?clock|noon|hrs|hours|%|/|[a-z]))"#), .bare),
    ]

    private enum Kind { case hhmmHrs, hmm, hMer, noon, bare }

    private static func re(_ p: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
    }

    /// All times in the text, in reading order. Overlapping matches keep the earliest pattern.
    public static func tokens(in text: String) -> [Token] {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var out: [Token] = []
        func overlaps(_ r: NSRange) -> Bool { out.contains { NSIntersectionRange($0.range, r).length > 0 } }
        for (regex, kind) in patterns {
            for m in regex.matches(in: text, range: all) where !overlaps(m.range) {
                let g = { (i: Int) -> String? in
                    m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
                }
                var t: Token?
                switch kind {
                case .hhmmHrs:
                    if let h = Int(g(1) ?? ""), let mi = Int(g(2) ?? "") { t = Token(hour: h, minute: mi, meridiem: nil, is24h: true, range: m.range) }
                case .hmm:
                    if let h = Int(g(1) ?? ""), let mi = Int(g(2) ?? "") {
                        let me = meridiem(g(3))
                        if me != nil && (h == 0 || h > 12) { break }
                        t = Token(hour: h, minute: mi, meridiem: me, is24h: me == nil && (h >= 13 || h == 0 || (g(1)?.hasPrefix("0") ?? false)), range: m.range)
                    }
                case .hMer:
                    if let h = Int(g(1) ?? "") { t = Token(hour: h, minute: 0, meridiem: meridiem(g(2)), is24h: false, range: m.range) }
                case .noon:
                    t = Token(hour: 12, minute: 0, meridiem: .pm, is24h: false, range: m.range)
                case .bare:
                    if let h = Int(g(1) ?? "") { t = Token(hour: h, minute: 0, meridiem: nil, is24h: false, range: m.range) }
                }
                if let t { out.append(t) }
            }
        }
        return out.sorted { $0.range.location < $1.range.location }
    }

    private static func meridiem(_ s: String?) -> Meridiem? {
        guard let s = s?.lowercased() else { return nil }
        if s.hasPrefix("a") { return .am }
        if s.hasPrefix("p") { return .pm }
        return nil
    }

    /// Minutes after midnight. Without am/pm: 8–11 is morning, 12 is noon, 1–7 is afternoon.
    /// `hint` is the meridiem of the end of a range ("3 to 4 pm"), used when the start has none.
    public static func minutes(_ t: Token, hint: Token? = nil) -> Int {
        if t.is24h { return t.hour * 60 + t.minute }
        if let m = t.meridiem { return to24(t.hour, m) * 60 + t.minute }
        if let hint, let hm = hint.meridiem {
            // Same meridiem as the end if that keeps start before end; otherwise the other one.
            let end = minutes(hint)
            let same = to24(t.hour, hm) * 60 + t.minute
            if same < end { return same }
            return to24(t.hour, hm == .pm ? .am : .pm) * 60 + t.minute
        }
        let h = t.hour
        let hour24 = (1...7).contains(h) ? h + 12 : h
        return hour24 * 60 + t.minute
    }

    private static func to24(_ h: Int, _ m: Meridiem) -> Int {
        switch m {
        case .am: return h == 12 ? 0 : h
        case .pm: return h == 12 ? 12 : h + 12
        }
    }

    /// Reads the model's copied time text. A range ("12:00pm – 1:00pm") gives both ends.
    public static func parse(_ text: String, endHint: String = "") -> (start: Int, end: Int?)? {
        var toks = tokens(in: text)
        if toks.isEmpty, let h = Int(text.trimmingCharacters(in: .whitespaces)), (0...23).contains(h) {
            toks = [Token(hour: h, minute: 0, meridiem: nil, is24h: h >= 13 || h == 0, range: NSRange(location: 0, length: 0))]
        }
        guard let first = toks.first else { return nil }
        if toks.count >= 2 {
            let end = minutes(toks[1])
            var start = minutes(first, hint: toks[1])
            if start >= end, first.meridiem == nil, !first.is24h { start = minutes(first) }
            return (start, end)
        }
        let hint = tokens(in: endHint).first
        return (minutes(first, hint: hint), nil)
    }

    /// Every time written in the message, as minutes. A time without am/pm counts both ways,
    /// because this set only checks that a time was really written, not which half of the day.
    public static func mentioned(in text: String) -> Set<Int> {
        var out = Set<Int>()
        for t in tokens(in: text) {
            if t.is24h || t.meridiem != nil {
                out.insert(minutes(t))
            } else {
                out.insert((t.hour % 12) * 60 + t.minute)
                out.insert((t.hour % 12 + 12) * 60 + t.minute)
            }
        }
        return out
    }

    public static func hhmm(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    public static func minutes(fromHHMM s: String) -> Int? {
        let p = s.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }
}
