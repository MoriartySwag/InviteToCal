import Foundation

/// Helpers for the raw pasted text.
public enum MessageText {
    /// WhatsApp line prefixes: "[24/12/2026, 10:12] Name: ", "[24/12/26, 10:12:05 AM] Name: ",
    /// and the export style "24/12/2026, 10:12 - Name: ".
    private static let prefix = try! NSRegularExpression(
        pattern: #"^[ \t]*\[?(\d{1,2})/(\d{1,2})/(\d{2,4}),?[ \t]+\d{1,2}:\d{2}(?::\d{2})?(?:[ \t]?[APap]\.?[Mm]\.?)?\]?[ \t]*(?:-[ \t]*)?[^:\n]{1,40}:[ \t]?"#,
        options: [.anchorsMatchLines])

    public struct Cleaned: Sendable {
        /// The message with WhatsApp prefixes removed and odd spaces normalised.
        public var text: String
        /// The date of the last WhatsApp timestamp, if any.
        public var lastStamp: Date?
    }

    public static func clean(_ raw: String) -> Cleaned {
        var s = raw
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{2009}", with: " ")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{200E}", with: "")
            .replacingOccurrences(of: "\u{200F}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
        var last: Date?
        let ns = s as NSString
        for m in prefix.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if let d = Int(ns.substring(with: m.range(at: 1))),
               let mo = Int(ns.substring(with: m.range(at: 2))),
               var y = Int(ns.substring(with: m.range(at: 3))) {
                if y < 100 { y += 2000 }
                var c = DateComponents(year: y, month: mo, day: d)
                c.calendar = Calendar.current
                if let date = Calendar.current.date(from: c) { last = date }
            }
        }
        s = prefix.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        return Cleaned(text: s.trimmingCharacters(in: .whitespacesAndNewlines), lastStamp: last)
    }

    /// The day relative words ("tomorrow") count from: the last WhatsApp timestamp if it is recent, otherwise today.
    public static func referenceDay(stamp: Date?, today: Date) -> Date {
        let cal = Calendar.current
        let base = cal.startOfDay(for: today)
        guard let stamp else { return base }
        let s = cal.startOfDay(for: stamp)
        if s <= base, let limit = cal.date(byAdding: .day, value: -30, to: base), s >= limit { return s }
        return base
    }

    /// Lowercased letters and digits only. Used to check that copied text really is in the message.
    public static func key(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    public static func contains(_ message: String, _ part: String) -> Bool {
        let k = key(part)
        return !k.isEmpty && key(message).contains(k)
    }

    /// All http(s) links in the text, in order.
    public static func links(in text: String) -> [String] {
        guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let ns = text as NSString
        return d.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard let url = m.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
            return ns.substring(with: m.range)
        }
    }

    /// Finds `part` in `text`, ignoring case and runs of spaces. Returns the range in `text`.
    public static func locate(_ part: String, in text: String) -> Range<String.Index>? {
        let p = part.trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.count >= 2 else { return nil }
        if let r = text.range(of: p, options: [.caseInsensitive, .diacriticInsensitive]) { return r }
        // Allow any whitespace between words.
        let words = p.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty,
              let re = try? NSRegularExpression(pattern: words.joined(separator: #"\s+"#), options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return Range(m.range, in: text)
    }
}
