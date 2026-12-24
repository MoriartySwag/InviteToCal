import SwiftUI
import InviteCore

struct MainWindow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HSplitView {
            left
                .frame(minWidth: 380, idealWidth: 460)
            right
                .frame(minWidth: 340, idealWidth: 420)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { modelStatus }
            ToolbarItem(placement: .primaryAction) { calendarPicker }
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Find Event")
        .safeAreaInset(edge: .bottom, spacing: 0) { statusBar }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { model.pendingDelete != nil },
                                                              set: { if !$0 { model.pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Event", role: .destructive) { model.confirmDelete() }
            Button("Cancel", role: .cancel) { model.pendingDelete = nil }
        } message: {
            if let p = model.pendingDelete {
                Text("\(Fmt.slot(p.event.start, p.event.end)) in \(p.event.calendarTitle). You can undo this right after.")
            }
        }
        .task {
            #if DEBUG
            if DebugSnapshot.output != nil { await DebugSnapshot.run(model); return }
            #endif
            await model.setUp()
        }
    }

    private var deleteTitle: String {
        "Delete “\(model.pendingDelete?.event.title ?? "")”?"
    }

    // MARK: Left

    @ViewBuilder
    private var left: some View {
        if model.showingResult {
            VSplitView {
                MessagePane(model: model)
                    .padding(12)
                    .frame(minHeight: 140, idealHeight: 220)
                results
                    .frame(minHeight: 260)
            }
        } else {
            MessagePane(model: model).padding(12)
        }
    }

    @ViewBuilder
    private var results: some View {
        if model.drafts.isEmpty {
            VStack(spacing: 8) {
                Text("No meeting found in this message.").font(.headline)
                Text("It reads as chat or an update, or no date and start time are written in it.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                checkNotes
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                if model.drafts.count > 1 {
                    Picker("Meeting", selection: $model.selected) {
                        ForEach(model.drafts.indices, id: \.self) { i in
                            Text(model.drafts[i].title.isEmpty ? "Meeting \(i + 1)" : model.drafts[i].title).tag(i)
                        }
                    }
                    .padding(.horizontal, 20).padding(.top, 10)
                }
                if let d = model.draft {
                    DraftForm(model: model, draft: d).id(d.id)
                }
            }
        }
    }

    @ViewBuilder
    private var checkNotes: some View {
        if !model.checkNotes.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.checkNotes, id: \.self) { Text($0) }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Right

    private var right: some View {
        VStack(spacing: 0) {
            if !model.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                FindEventPane(model: model)
            }
            DayView(model: model)
        }
    }

    // MARK: Toolbar and status

    private var modelStatus: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(model.modelProblem == nil ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(model.modelProblem == nil ? "On-device model ready" : "Model unavailable")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .help(model.modelProblem ?? "Messages are read by Apple's on-device model. Nothing leaves this Mac.")
        .padding(.horizontal, 6)
    }

    private var calendarPicker: some View {
        Picker(selection: $model.calendarID) {
            ForEach(model.calendars) { c in
                Label { Text(c.title) } icon: { colorDot(c.color) }.tag(c.id)
            }
        } label: {
            Text("Calendar")
        }
        .pickerStyle(.menu)
        .labelStyle(.titleAndIcon)
        .disabled(model.calendars.isEmpty)
        .help("Calendar that new meetings are added to")
        .frame(minWidth: 150)
    }

    private var statusBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Text(model.status.isEmpty ? " " : model.status)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
                if let u = model.lastUndo {
                    Button("Undo") { model.undo() }
                        .keyboardShortcut("z", modifiers: .command)
                        .help("Undo: \(u.summary)")
                }
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }
}
