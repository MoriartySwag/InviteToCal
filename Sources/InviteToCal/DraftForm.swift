import SwiftUI
import InviteCore

/// Editable fields for one meeting, plus the existing-event picker for reschedules and cancellations.
struct DraftForm: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: MeetingDraft

    var body: some View {
        Form {
            Section {
                LabeledContent("Message type") {
                    Text(kindText).foregroundStyle(.secondary)
                }
                TextField("Title", text: $draft.title)
            }

            if draft.kind != .new {
                existingEventSection
            }

            if draft.kind != .cancel {
                Section(draft.kind == .reschedule ? "New time" : "When") {
                    if draft.hasSlot {
                        DatePicker("Date", selection: Binding(get: { draft.start }, set: { draft.moveDay(to: $0) }),
                                   displayedComponents: .date)
                        DatePicker("Starts", selection: Binding(get: { draft.start }, set: { draft.moveStart(to: $0) }),
                                   displayedComponents: .hourAndMinute)
                        DatePicker("Ends", selection: $draft.end, in: draft.start.addingTimeInterval(5 * 60)...,
                                   displayedComponents: .hourAndMinute)
                        if draft.read.endGuessed && !draft.slotEdited && draft.kind == .new {
                            Text("The message gives no end time, so this is one hour.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("The message gives no new date or time.")
                            .foregroundStyle(.secondary)
                        Button("Set a New Time") {
                            draft.hasSlot = true
                            if let t = draft.target { draft.setSlot(t.start, t.end) }
                        }
                    }
                }
            }

            if draft.kind != .cancel {
                Section("Details") {
                    TextField("Venue", text: $draft.venue)
                    TextField("Online link", text: $draft.link)
                    HStack {
                        TextField("Meeting ID", text: $draft.meetingID)
                        TextField("Passcode", text: $draft.passcode)
                    }
                    TextField("Organiser", text: $draft.organiser)
                    TextField("Participants", text: $draft.participants, axis: .vertical)
                        .lineLimit(1...3)
                    TextField("Agenda and notes", text: $draft.agenda, axis: .vertical)
                        .lineLimit(2...8)
                }
            }

            Section {
                actionRow
            }

            if !model.checkNotes.isEmpty {
                Section {
                    DisclosureGroup("What the checks changed (\(model.checkNotes.count))") {
                        ForEach(model.checkNotes, id: \.self) { n in
                            Text(n).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var kindText: String {
        switch draft.kind {
        case .new: return "New meeting"
        case .reschedule: return "Reschedule"
        case .cancel: return "Cancellation"
        }
    }

    // MARK: Existing event

    private var existingEventSection: some View {
        Section(draft.kind == .reschedule ? "Event to move" : "Event to delete") {
            if !model.hasAccess {
                Text("Allow calendar access to find the event.").foregroundStyle(.secondary)
            } else if draft.matches.isEmpty && draft.picked == nil {
                Text("No similar event found from 7 days before to 60 days after the date in the message. Use Find Event in the toolbar to pick one.")
                    .foregroundStyle(.secondary)
            }
            if let p = draft.picked {
                eventRow(p, reasons: ["picked with Find Event"], chosen: true) {}
            }
            ForEach(draft.matches) { m in
                eventRow(m.event, reasons: m.reasons, chosen: draft.picked == nil && draft.chosenID == m.id) {
                    model.choose(m, for: draft)
                }
            }
            if let t = draft.target, draft.kind == .reschedule {
                compare(t)
            }
        }
    }

    private func eventRow(_ e: EventSnapshot, reasons: [String], chosen: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: chosen ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        colorDot(e.color, size: 8)
                        Text(e.title).lineLimit(1)
                    }
                    Text("\(Fmt.slot(e.start, e.end)) · \(e.calendarTitle)")
                        .font(.caption).foregroundStyle(.secondary)
                    if !reasons.isEmpty {
                        Text(reasons.joined(separator: ", ")).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func compare(_ t: EventSnapshot) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
            GridRow {
                Text("Now").foregroundStyle(.secondary)
                Text(Fmt.slot(t.start, t.end)).foregroundStyle(.secondary)
            }
            GridRow {
                Text("New")
                if draft.hasSlot { Text(Fmt.slot(draft.start, draft.end)).fontWeight(.medium) } else { Text("not set").foregroundStyle(.secondary) }
            }
        }
        .font(.callout)
    }

    // MARK: Actions

    @ViewBuilder
    private var actionRow: some View {
        HStack {
            if let done = draft.done {
                Label(doneText(done), systemImage: "checkmark")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                Spacer()
                switch draft.kind {
                case .new:
                    Button("Add to Calendar") { model.add(draft) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.hasAccess || draft.title.trimmingCharacters(in: .whitespaces).isEmpty || model.calendarID.isEmpty)
                case .reschedule:
                    Button("Update Event") { model.update(draft) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(draft.target == nil || !draft.hasSlot)
                case .cancel:
                    Button("Delete Event…") {
                        if let t = draft.target { model.askDelete(t, for: draft) }
                    }
                    .disabled(draft.target == nil)
                }
            }
        }
    }

    private func doneText(_ r: UndoRecord) -> String {
        switch r {
        case .added: return "Added to calendar"
        case .updated: return "Event updated"
        case .deleted: return "Event deleted"
        }
    }
}
