import SwiftUI
import InviteCore

/// Results of the toolbar's Find Event search, and an editor for the chosen event.
struct FindEventPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Find Event").font(.headline)
                Text("30 days back to 180 days ahead").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { model.searchText = ""; model.editor = nil }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            if model.searchResults.isEmpty {
                Text(model.hasAccess ? "No events match “\(model.searchText)”." : "Allow calendar access to search events.")
                    .foregroundStyle(.secondary)
                    .padding(12)
            } else {
                List(model.searchResults, selection: Binding(
                    get: { model.editor?.event.id },
                    set: { id in if let e = model.searchResults.first(where: { $0.id == id }) { model.openEditor(e) } })) { e in
                    HStack(spacing: 8) {
                        colorDot(e.color, size: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title).lineLimit(1)
                            Text(Fmt.slot(e.start, e.end)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if e.isTagged { Text("InviteToCal").font(.caption2).foregroundStyle(.tertiary) }
                    }
                    .tag(e.id)
                }
                .listStyle(.inset)
                .frame(height: model.editor == nil ? 220 : 130)
            }
            if let ed = model.editor {
                Divider()
                EventEditorForm(model: model, editor: ed)
            }
            Divider()
        }
    }
}

struct EventEditorForm: View {
    @ObservedObject var model: AppModel
    @ObservedObject var editor: EventEditor

    var body: some View {
        Form {
            TextField("Title", text: $editor.title)
            DatePicker("Starts", selection: Binding(get: { editor.start }, set: { new in
                let length = editor.end.timeIntervalSince(editor.start)
                editor.start = new
                editor.end = new.addingTimeInterval(length)
            }), displayedComponents: [.date, .hourAndMinute])
            DatePicker("Ends", selection: $editor.end, in: editor.start.addingTimeInterval(5 * 60)..., displayedComponents: [.date, .hourAndMinute])
            TextField("Venue", text: $editor.location)
            HStack {
                if let d = model.draft, d.kind != .new {
                    Button("Use for This Message") { model.useForDraft(editor.event) }
                        .help("Use this event for the message you pasted")
                }
                Spacer()
                Button("Delete…", role: .destructive) { model.askDelete(editor.event, for: nil) }
                Button("Update Event") { model.saveEditor() }
                    .disabled(!editor.changed || editor.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if editor.event.isRecurring {
                Text("This is a repeating event. Changes apply to this occurrence only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: editor.event.isRecurring ? 300 : 270)
    }
}
