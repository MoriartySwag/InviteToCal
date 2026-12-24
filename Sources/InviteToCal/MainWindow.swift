import SwiftUI
import InviteCore

/// Mockup C: the message and its summary on the left, the day on the right.
/// Plain stacks rather than split views: AppKit split views ignore SwiftUI insets and hid the buttons.
struct MainWindow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MessageCard(model: model)
                    if model.showingResult { results }
                    statusLine
                }
                .padding(20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .frame(minWidth: 440, maxWidth: .infinity)
            .background(Palette.window)

            Divider()

            Group {
                if model.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                    DayView(model: model)
                } else {
                    FindEventPane(model: model)
                }
            }
            .frame(minWidth: 300, idealWidth: 360, maxWidth: 420)
            .background(Palette.sidebar)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { modelStatus }
                .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) { calendarMenu }
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Find Event")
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
        .task { await model.setUp() }
    }

    private var deleteTitle: String { "Delete “\(model.pendingDelete?.event.title ?? "")”?" }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        if model.drafts.isEmpty {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No meeting in this message").font(.headline)
                    Text("It reads as chat or an update, or it has no date and start time.")
                        .foregroundStyle(.secondary)
                    ForEach(model.checkNotes, id: \.self) { Text($0).font(.caption).foregroundStyle(.tertiary) }
                }
            }
        } else {
            if model.drafts.count > 1 {
                Picker("", selection: $model.selected) {
                    ForEach(model.drafts.indices, id: \.self) { i in
                        Text(model.drafts[i].title.isEmpty ? "Meeting \(i + 1)" : model.drafts[i].title).tag(i)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if let d = model.draft {
                SummaryCard(model: model, draft: d).id(d.id)
            }
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        let hide = model.status.isEmpty || model.draft?.done != nil || (model.showingResult && model.status.hasPrefix("Found"))
        if !hide {
            Text(model.status).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }

    // MARK: Toolbar

    private var modelStatus: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.modelProblem == nil ? Color.green : Color.orange)
                .frame(width: 6, height: 6)
            Text(model.modelProblem == nil ? "On-device" : "Model unavailable")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.leading, 4)
        .help(model.modelProblem ?? "Messages are read by Apple's on-device model. Nothing leaves this Mac.")
    }

    private var calendarMenu: some View {
        Menu {
            ForEach(model.calendars) { c in
                Button {
                    model.calendarID = c.id
                } label: {
                    Label { Text(c.title) } icon: { colorDot(c.color, size: 10) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let c = model.calendars.first(where: { $0.id == model.calendarID }) {
                    colorDot(c.color)
                    Text(c.title)
                } else {
                    Text("Calendar")
                }
            }
        }
        .disabled(model.calendars.isEmpty)
        .help("Calendar that new meetings are added to")
    }
}
