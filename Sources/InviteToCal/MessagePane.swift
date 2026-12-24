import SwiftUI
import InviteCore

/// The pasted message in a card. While editing it is a text editor; after reading it shows the
/// message with the parts the model used highlighted (found by locating the model's copied text).
struct MessageCard: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if model.showingResult {
            readView
        } else {
            editView
        }
    }

    // MARK: Before reading

    private var editView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Card {
                TextEditor(text: $model.pasted)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 10)
                    .frame(minHeight: 200, idealHeight: 260)
                    .overlay(alignment: .topLeading) {
                        if model.pasted.isEmpty {
                            Text("Paste a meeting message copied from WhatsApp")
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .allowsHitTesting(false)
                        }
                    }
            }
            HStack(spacing: 8) {
                Button("Paste") { model.pasteFromClipboard() }
                if !model.pasted.isEmpty {
                    Button("Clear") { model.clear() }
                }
                Spacer()
                if model.reading { ProgressView().controlSize(.small).padding(.trailing, 4) }
                Button {
                    Task { await model.read() }
                } label: {
                    Text(model.reading ? "Reading…" : "Read Message")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.reading || model.pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("⌘↩")
            }
            .controlSize(.large)
            if model.pasted.isEmpty {
                HStack(spacing: 6) {
                    Text("Anywhere on your Mac:")
                    Keycap("⌘Space")
                    Text("InviteToCal, then paste")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            }
        }
    }

    // MARK: After reading

    private var readView: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text(highlighted)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    ForEach(marksInUse, id: \.self) { m in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2.5).fill(m.fill(scheme)).frame(width: 14, height: 10)
                            Text(m.label)
                        }
                    }
                    Spacer()
                    Button("Edit Message") { model.editMessage() }
                        .buttonStyle(.link)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(14)
        }
    }

    private var marksInUse: [Mark] {
        guard let d = model.draft else { return [] }
        let e = d.read.evidence
        var out: [Mark] = []
        if !e.title.isEmpty { out.append(.title) }
        if !e.date.isEmpty || !e.start.isEmpty { out.append(.when) }
        if !e.venue.isEmpty { out.append(.venue) }
        if !e.oldDate.isEmpty || !e.oldStart.isEmpty { out.append(.old) }
        return out
    }

    private var highlighted: AttributedString {
        let text = model.pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        var a = AttributedString(text)
        guard let d = model.draft else { return a }
        let e = d.read.evidence
        let parts: [(String, Mark)] = [
            (e.title, .title), (e.date, .when), (e.start, .when), (e.end, .when), (e.venue, .venue),
            (e.oldDate, .old), (e.oldStart, .old),
        ]
        var used: [Range<String.Index>] = []
        for (part, mark) in parts where !part.isEmpty {
            var from = text.startIndex
            while from < text.endIndex, let r = locate(part, in: text, from: from) {
                if used.contains(where: { $0.overlaps(r) }) { from = r.upperBound; continue }
                used.append(r)
                if let ar = Range(r, in: a) { a[ar].backgroundColor = mark.fill(scheme) }
                break
            }
        }
        return a
    }

    /// MessageText.locate on the tail of `text`, with the range mapped back into `text`.
    private func locate(_ part: String, in text: String, from: String.Index) -> Range<String.Index>? {
        let tail = String(text[from...])
        guard let rr = MessageText.locate(part, in: tail) else { return nil }
        let lo = text.index(from, offsetBy: tail.distance(from: tail.startIndex, to: rr.lowerBound))
        let hi = text.index(lo, offsetBy: tail.distance(from: rr.lowerBound, to: rr.upperBound))
        return lo..<hi
    }
}
