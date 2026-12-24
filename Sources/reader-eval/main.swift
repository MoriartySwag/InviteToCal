// reader-eval: runs every samples/*.txt through InviteReader and compares with samples/*.expected.json.
//
//   swift run reader-eval                 all samples
//   swift run reader-eval 07 cancel       only samples whose file name contains "07" or "cancel"
//   swift run reader-eval --raw           also print the model's answer before the checks
//   swift run reader-eval --today 2026-12-24 --samples path/to/samples
//
// Expected file format (every key is optional except "kind"):
//   { "kind": "new" | "reschedule" | "cancel" | "none"  (or a list of allowed kinds),
//     "meetings": [ { "title": ["words", "that must appear"], "date": "2026-12-30", "start": "12:00",
//                     "end": "13:00", "oldDate": "...", "oldStart": "...", "venue": ["room 4"],
//                     "link": "https://...", "meetingID": "123 456 789", "passcode": "...",
//                     "organiser": ["..."], "participants": ["..."], "agenda": ["..."] } ] }
// A string must match exactly (meetingID compares digits only); a list means each word must appear,
// ignoring case. Meetings are compared in date and time order. Exits 1 if any sample fails.

import Foundation
import InviteCore

var args = Array(CommandLine.arguments.dropFirst())
var showRaw = false
var todayISO = "2026-12-24"
var samplesDir = "samples"
var filters: [String] = []
while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "--raw": showRaw = true
    case "--today": todayISO = args.isEmpty ? todayISO : args.removeFirst()
    case "--samples": samplesDir = args.isEmpty ? samplesDir : args.removeFirst()
    default: filters.append(a)
    }
}

guard let todayDay = DateResolver.parse(todayISO),
      let today = Calendar.current.date(byAdding: .hour, value: 9, to: todayDay) else {
    print("Bad --today \(todayISO), use YYYY-MM-DD"); exit(2)
}
if let p = InviteReader.problem { print("Model not available: \(p)"); exit(2) }

let fm = FileManager.default
let files = ((try? fm.contentsOfDirectory(atPath: samplesDir)) ?? [])
    .filter { $0.hasSuffix(".txt") }
    .filter { f in filters.isEmpty || filters.contains { f.contains($0) } }
    .sorted()
guard !files.isEmpty else { print("No samples found in \(samplesDir)"); exit(2) }

func fields(_ m: ReadMeeting) -> [String: String] {
    ["title": m.title, "date": m.date, "start": m.start, "end": m.end, "oldDate": m.oldDate, "oldStart": m.oldStart,
     "venue": m.venue, "link": m.link, "meetingID": m.meetingID, "passcode": m.passcode, "organiser": m.organiser,
     "participants": m.participants, "agenda": m.agenda]
}

func compare(_ expected: [String: Any], _ result: ReadResult) -> [String] {
    var problems: [String] = []
    let kinds: [String] = (expected["kind"] as? [String]) ?? [(expected["kind"] as? String) ?? "none"]
    if !kinds.contains(result.kind.rawValue) {
        problems.append("kind: expected \(kinds.joined(separator: " or ")), got \(result.kind.rawValue)")
    }
    let want = (expected["meetings"] as? [[String: Any]]) ?? []
    let got = result.meetings.sorted { ($0.date, $0.start, $0.oldDate) < ($1.date, $1.start, $1.oldDate) }
    if want.count != got.count {
        problems.append("meetings: expected \(want.count), got \(got.count)")
    }
    for (i, (w, g)) in zip(want, got).enumerated() {
        let actual = fields(g)
        for (key, value) in w.sorted(by: { $0.key < $1.key }) {
            let have = actual[key] ?? ""
            if let exact = value as? String {
                let ok = key == "meetingID" ? exact.filter(\.isNumber) == have.filter(\.isNumber) : exact == have
                if !ok { problems.append("meeting \(i + 1) \(key): expected “\(exact)”, got “\(have)”") }
            } else if let words = value as? [String] {
                let missing = words.filter { !have.lowercased().contains($0.lowercased()) }
                if !missing.isEmpty { problems.append("meeting \(i + 1) \(key): “\(have)” lacks \(missing.map { "“\($0)”" }.joined(separator: ", "))") }
            }
        }
    }
    return problems
}

func show(_ m: ReadMeeting) -> String {
    var s = "  [\(m.kind.rawValue)] \(m.title) | \(m.date) \(m.start)–\(m.end)\(m.endGuessed ? " (end guessed)" : "")"
    if !m.oldDate.isEmpty || !m.oldStart.isEmpty { s += " | was \(m.oldDate) \(m.oldStart)" }
    for (k, v) in [("venue", m.venue), ("link", m.link), ("id", m.meetingID), ("pass", m.passcode),
                   ("organiser", m.organiser), ("people", m.participants)] where !v.isEmpty {
        s += " | \(k): \(v)"
    }
    if !m.agenda.isEmpty { s += "\n      agenda: " + m.agenda.replacingOccurrences(of: "\n", with: " / ") }
    return s
}

print("reader-eval: \(files.count) sample(s), today = \(todayISO)\n")
var passed = 0
var failedNames: [String] = []
var totalSeconds = 0.0
for file in files {
    let base = String(file.dropLast(4))
    let path = "\(samplesDir)/\(file)"
    let expPath = "\(samplesDir)/\(base).expected.json"
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { print("✗ \(base): cannot read"); continue }
    guard let data = fm.contents(atPath: expPath),
          let expected = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        print("✗ \(base): missing or bad \(base).expected.json")
        failedNames.append(base)
        continue
    }
    let t0 = Date()
    let result: ReadResult
    do {
        result = try await InviteReader.read(text, today: today)
    } catch {
        print("✗ \(base): model error: \(error)")
        failedNames.append(base)
        continue
    }
    let secs = Date().timeIntervalSince(t0)
    totalSeconds += secs
    let problems = compare(expected, result)
    let mark = problems.isEmpty ? "PASS" : "FAIL"
    print("\(mark) \(base)  (\(String(format: "%.1f", secs)) s)  kind=\(result.kind.rawValue), \(result.meetings.count) meeting(s)")
    if problems.isEmpty { passed += 1 } else { failedNames.append(base) }
    for p in problems { print("    ✗ \(p)") }
    if !problems.isEmpty || showRaw {
        for m in result.meetings { print(show(m)) }
        for n in result.notes { print("    note: \(n)") }
    }
    if showRaw, let raw = result.raw {
        print("    model: messageType=\(raw.messageType)")
        for r in raw.meetings {
            print("      { title: \(r.title) | date: \(r.dateText) | start: \(r.startText) | end: \(r.endText) | old: \(r.oldDateText) \(r.oldStartText) | venue: \(r.venue) | link: \(r.link) | id: \(r.meetingID) | pass: \(r.passcode) | org: \(r.organiser) | people: \(r.participants) | agenda: \(r.agenda.replacingOccurrences(of: "\n", with: " / ")) }")
        }
    }
}
print("\n\(passed)/\(files.count) passed in \(String(format: "%.0f", totalSeconds)) s")
if !failedNames.isEmpty { print("Failed: \(failedNames.joined(separator: ", "))"); exit(1) }
