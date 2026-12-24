import SwiftUI
import InviteCore

/// The pasted message. While editing it is a text editor; after reading it shows the message with the
/// parts the model used highlighted (found by locating the model's copied text in the message).
struct MessagePane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Message").font(.headline)
                Spacer()
                if model.showingResult {
                    Button("Edit Message") { model.editMessage() }
                } else {
                    Button("Paste") { model.pasteFromClipboard() }
                        .help("Paste the message from the clipboard")
                }
            }
            if model.showingResult {
                ScrollView {
                    Text(highlighted)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: .separatorColor)))
                legend
            } else {
                TextEditor(text: $model.pasted)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: .separatorColor)))
                    .overlay(alignment: .topLeading) {
                        if model.pasted.isEmpty {
                            Text("Paste a meeting message copied from WhatsApp.")
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .allowsHitTesting(false)
                        }
                    }
                HStack {
                    Button {
                        Task { await model.read() }
                    } label: {
                        Text("Read Message")
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.reading || model.pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if model.reading { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Clear") { model.clear() }
                        .disabled(model.pasted.isEmpty)
                }
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach(marksInUse, id: \.self) { m in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(m.color.opacity(0.3)).frame(width: 12, height: 10)
                    Text(m.label)
                }
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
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
        let text = model.pasted
        var a = AttributedString(text)
        guard let d = model.draft else { return a }
        let e = d.read.evidence
        let parts: [(String, Mark)] = [
            (e.title, .title), (e.date, .when), (e.start, .when), (e.end, .when), (e.venue, .venue),
            (e.oldDate, .old), (e.oldStart, .old),
        ]
        var used: [Range<String.Index>] = []
        for (part, mark) in parts where !part.isEmpty {
            // First occurrence that is not already highlighted.
            var searchFrom = text.startIndex
            while searchFrom < text.endIndex, let r = locate(part, in: text, from: searchFrom) {
                if used.contains(where: { $0.overlaps(r) }) {
                    searchFrom = r.upperBound
                    continue
                }
                used.append(r)
                if let ar = Range(r, in: a) {
                    a[ar].backgroundColor = mark.color.opacity(0.28)
                }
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
