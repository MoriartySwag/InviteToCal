import SwiftUI

struct ContentView: View {
    @StateObject private var model = InviteModel()

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 8) {
                Text("WhatsApp message").font(.headline)
                TextEditor(text: $model.pasted)
                    .font(.body)
                    .border(Color.secondary.opacity(0.3))
                HStack {
                    Button("Read invite") { Task { await model.read() } }
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(model.busy || model.pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if model.busy { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Clear") { model.clear() }
                }
            }
            .padding()
            .frame(minWidth: 300)

            VStack(alignment: .leading, spacing: 10) {
                Picker("Add to calendar", selection: $model.selectedCalendarID) {
                    ForEach(model.calendars, id: \.calendarIdentifier) { cal in
                        Text(cal.title).tag(cal.calendarIdentifier)
                    }
                }
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(model.drafts) { draft in
                            DraftCard(draft: draft) { model.add(draft) }
                        }
                    }
                }
                Text(model.status)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
            .frame(minWidth: 420)
        }
        .task { await model.setUp() }
    }
}

struct DraftCard: View {
    @ObservedObject var draft: Draft
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Title", text: $draft.title)
            HStack {
                TextField("Date YYYY-MM-DD", text: $draft.date)
                TextField("Start HH:mm", text: $draft.startTime)
                TextField("End HH:mm", text: $draft.endTime)
            }
            TextField("Venue", text: $draft.location)
            TextField("Link", text: $draft.link)
            TextField("Notes", text: $draft.notes, axis: .vertical)
                .lineLimit(1...4)
            HStack {
                Spacer()
                Button(draft.added ? "Added ✓" : "Add to Calendar", action: onAdd)
                    .disabled(draft.added)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}
