import SwiftUI
import InviteCore

/// Shown in the sidebar while the toolbar's Find Event field has text.
struct FindEventPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Find Event").font(.headline)
                Spacer()
                Button("Done") { model.searchText = ""; model.editor = nil }
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 2)
            Text("30 days back to 180 days ahead").font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.searchResults.isEmpty {
                        Text(model.hasAccess ? "No events match “\(model.searchText)”." : "Allow calendar access to search events.")
                            .foregroundStyle(.secondary)
                    } else {
                        Card {
                            VStack(spacing: 0) {
                                ForEach(Array(model.searchResults.enumerated()), id: \.element.id) { i, e in
                                    if i > 0 { RowDivider() }
                                    resultRow(e)
                                }
                            }
                        }
                    }
                    if let ed = model.editor {
                        EventEditorCard(model: model, editor: ed)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }

    private func resultRow(_ e: EventSnapshot) -> some View {
        let selected = model.editor?.event.id == e.id
        return Button {
            model.openEditor(e)
        } label: {
            HStack(spacing: 8) {
                colorDot(e.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.title).lineLimit(1)
                    Text(Fmt.slot(e.start, e.end)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if e.isTagged { Text("InviteToCal").font(.caption2).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(selected ? Color.accentColor.opacity(0.14) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct EventEditorCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var editor: EventEditor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Card {
                VStack(spacing: 0) {
                    InfoRow(label: "Title") { PlainField(placeholder: "Title", text: $editor.title) }
                    RowDivider()
                    InfoRow(label: "Starts") {
                        DatePicker("", selection: Binding(get: { editor.start }, set: { new in
                            let length = editor.end.timeIntervalSince(editor.start)
                            editor.start = new
                            editor.end = new.addingTimeInterval(length)
                        }), displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden().datePickerStyle(.field).fixedSize()
                    }
                    RowDivider()
                    InfoRow(label: "Ends") {
                        DatePicker("", selection: $editor.end, in: editor.start.addingTimeInterval(5 * 60)...,
                                   displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden().datePickerStyle(.field).fixedSize()
                    }
                    RowDivider()
                    InfoRow(label: "Where") { PlainField(placeholder: "None", text: $editor.location) }
                }
            }
            if editor.event.isRecurring {
                Text("A repeating event: changes apply to this occurrence only.").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("Delete…", role: .destructive) { model.askDelete(editor.event, for: nil) }
                Spacer()
                if let d = model.draft, d.kind != .new, d.done == nil {
                    Button("Use for Message") { model.useForDraft(editor.event) }
                        .help("Make this the event the pasted message moves or cancels")
                }
                Button("Update") { model.saveEditor() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!editor.changed || editor.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}
