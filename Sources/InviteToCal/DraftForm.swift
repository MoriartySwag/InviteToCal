import SwiftUI
import InviteCore

/// The meeting as a short summary (Title / When / Where …) with Edit and the main action, as in the mockup.
/// Edit turns the same rows into fields with native date and time pickers.
struct SummaryCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: MeetingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if draft.kind != .new { targetCard }
            Card { VStack(spacing: 0) { rows } }
            if let note = footnote {
                Text(note).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            actions
        }
    }

    // MARK: Rows

    @ViewBuilder
    private var rows: some View {
        InfoRow(label: "Title") {
            if draft.editing {
                TextField("", text: $draft.title, prompt: Text("Title"), axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...3).frame(maxWidth: 380)
            } else {
                Text(draft.title.isEmpty ? "Untitled" : draft.title).fontWeight(.medium)
            }
        }
        if draft.kind == .cancel {
            if let t = draft.target {
                RowDivider()
                InfoRow(label: "When") { Text(Fmt.slot(t.start, t.end)).strikethrough().foregroundStyle(.secondary) }
            }
        } else {
            if draft.kind == .reschedule, let t = draft.target {
                RowDivider()
                InfoRow(label: "Was") { Text(Fmt.slot(t.start, t.end)).strikethrough().foregroundStyle(.secondary) }
            }
            RowDivider()
            whenRow
            textRow("Where", $draft.venue)
            textRow("Online", $draft.link)
            textRow("Meeting ID", $draft.meetingID)
            textRow("Passcode", $draft.passcode)
            textRow("Organiser", $draft.organiser)
            textRow("People", $draft.participants)
            agendaRow
        }
    }

    @ViewBuilder
    private var whenRow: some View {
        InfoRow(label: draft.kind == .reschedule ? "New" : "When") {
            if !draft.hasSlot {
                HStack(spacing: 8) {
                    Text("Not in the message").foregroundStyle(.secondary)
                    Button("Set Time") {
                        draft.hasSlot = true
                        draft.editing = true
                        if let t = draft.target { draft.setSlot(t.start, t.end) }
                    }
                    .buttonStyle(.link)
                }
            } else if draft.editing {
                HStack(spacing: 6) {
                    DatePicker("", selection: Binding(get: { draft.start }, set: { draft.moveDay(to: $0) }),
                               displayedComponents: .date)
                    DatePicker("", selection: Binding(get: { draft.start }, set: { draft.moveStart(to: $0) }),
                               displayedComponents: .hourAndMinute)
                    Text("–").foregroundStyle(.secondary)
                    DatePicker("", selection: $draft.end, in: draft.start.addingTimeInterval(5 * 60)...,
                               displayedComponents: .hourAndMinute)
                }
                .labelsHidden()
                .datePickerStyle(.field)
                .fixedSize()
            } else {
                Text(Fmt.slot(draft.start, draft.end)).monospacedDigit()
            }
        }
    }

    /// A row that is hidden when empty, unless editing.
    @ViewBuilder
    private func textRow(_ label: String, _ value: Binding<String>) -> some View {
        if draft.editing || !value.wrappedValue.isEmpty {
            RowDivider()
            InfoRow(label: label) {
                if draft.editing {
                    PlainField(placeholder: "Add", text: value).frame(maxWidth: 380)
                } else {
                    Text(value.wrappedValue).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
            }
        }
    }

    @ViewBuilder
    private var agendaRow: some View {
        if draft.editing {
            RowDivider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Agenda and notes").foregroundStyle(.secondary)
                PlainField(placeholder: "Add", text: $draft.agenda, trailing: false, multiline: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if !draft.agenda.isEmpty {
            // The agenda is already visible in the message above; here it is only summarised.
            let lines = draft.agenda.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            RowDivider()
            InfoRow(label: "Agenda") {
                Text(lines.count == 1 ? String(lines[0]) : "\(lines.count) points, saved in notes")
                    .lineLimit(1)
                    .foregroundStyle(lines.count == 1 ? .primary : .secondary)
            }
            .help(draft.agenda)
        }
    }

    private var footnote: String? {
        if draft.done != nil { return nil }
        if draft.kind == .new && draft.read.endGuessed && !draft.slotEdited { return "The message gives no end time, so this is set to one hour." }
        return nil
    }

    // MARK: Existing event (reschedule / cancel)

    private var targetCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(draft.kind == .reschedule ? "Event to move" : "Event to delete")
                .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 4)
            Card {
                VStack(spacing: 0) {
                    if let p = draft.picked {
                        eventRow(p, reasons: ["picked with Find Event"], chosen: true) {}
                    }
                    ForEach(Array(draft.matches.enumerated()), id: \.element.id) { i, m in
                        if i > 0 || draft.picked != nil { RowDivider() }
                        eventRow(m.event, reasons: m.reasons, chosen: draft.picked == nil && draft.chosenID == m.id) {
                            model.choose(m, for: draft)
                        }
                    }
                    if draft.matches.isEmpty && draft.picked == nil {
                        Text(model.hasAccess
                             ? "No similar event between 7 days before and 60 days after the date in the message. Search with Find Event."
                             : "Allow calendar access to find the event.")
                            .foregroundStyle(.secondary)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func eventRow(_ e: EventSnapshot, reasons: [String], chosen: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen ? Color.accentColor : Color.secondary.opacity(0.6))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        colorDot(e.color)
                        Text(e.title).lineLimit(1)
                    }
                    Text("\(Fmt.slot(e.start, e.end)) · \(e.calendarTitle)").font(.caption).foregroundStyle(.secondary)
                    if !reasons.isEmpty {
                        Text(reasons.joined(separator: ", ")).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 8) {
            if !model.checkNotes.isEmpty {
                Button {
                    model.showCheckNotes.toggle()
                } label: {
                    Label("\(model.checkNotes.count) correction\(model.checkNotes.count == 1 ? "" : "s")", systemImage: "info.circle")
                }
                .buttonStyle(.link)
                .font(.caption)
                .popover(isPresented: $model.showCheckNotes, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What the checks changed").font(.headline)
                        ForEach(model.checkNotes, id: \.self) { Text("• " + $0).font(.callout) }
                    }
                    .padding(14)
                    .frame(width: 340, alignment: .leading)
                }
            }
            Spacer()
            if let done = draft.done {
                Label(doneText(done), systemImage: "checkmark").foregroundStyle(.secondary)
                Button("Undo") { model.undo() }
            } else {
                if draft.kind != .cancel {
                    Button(draft.editing ? "Done" : "Edit") { draft.editing.toggle() }
                }
                primary
            }
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private var primary: some View {
        switch draft.kind {
        case .new:
            Button("Add to Calendar") { draft.editing = false; model.add(draft) }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.hasAccess || model.calendarID.isEmpty || draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
        case .reschedule:
            Button("Update Event") { draft.editing = false; model.update(draft) }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(draft.target == nil || !draft.hasSlot)
        case .cancel:
            Button("Delete Event…", role: .destructive) {
                if let t = draft.target { model.askDelete(t, for: draft) }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(draft.target == nil)
        }
    }

    private func doneText(_ r: UndoRecord) -> String {
        switch r {
        case .added: return "Added to \(model.calendars.first { $0.id == model.calendarID }?.title ?? "Calendar")"
        case .updated: return "Event updated"
        case .deleted: return "Event deleted"
        }
    }
}
