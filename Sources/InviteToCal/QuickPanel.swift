import AppKit
import SwiftUI
import InviteCore

/// The small floating panel opened by ⌃⌥Space, the menu bar, or reopening the app from Spotlight.
@MainActor
final class QuickPanelController: NSObject, NSWindowDelegate {
    static let shared = QuickPanelController()

    private var panel: QuickPanel?
    let state = PanelState()

    /// Shows the panel and reads the clipboard right away.
    func show(text: String? = nil) {
        if panel == nil {
            let host = NSHostingController(rootView: QuickPanelView(model: AppModel.shared, state: state))
            let p = QuickPanel(contentViewController: host)
            p.title = "InviteToCal"
            p.styleMask = [.titled, .closable, .fullSizeContentView, .utilityWindow]
            p.titlebarAppearsTransparent = true
            p.titleVisibility = .hidden
            p.level = .floating
            p.isFloatingPanel = true
            p.hidesOnDeactivate = true
            p.isMovableByWindowBackground = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isReleasedWhenClosed = false
            p.delegate = self
            panel = p
        }
        let model = AppModel.shared
        let clip = text ?? NSPasteboard.general.string(forType: .string) ?? ""
        state.reset()
        model.searchText = ""
        model.editor = nil
        model.pasted = clip
        model.drafts = []
        model.showingResult = false
        if clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.status = "The clipboard has no text. Copy a meeting message first."
        } else {
            Task { await model.read() }
        }
        NSApp.activate()
        panel?.center()
        panel?.makeKeyAndOrderFront(nil)
        state.focusTick += 1
    }

    func close() { panel?.orderOut(nil) }

    var window: NSWindow? { panel }

    func openMainWindow() {
        close()
        MainWindowController.shared.show()
    }
}

final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@MainActor
final class PanelState: ObservableObject {
    @Published var confirmDelete = false
    @Published var focusTick = 0
    func reset() { confirmDelete = false }
}

struct QuickPanelView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: PanelState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
            footer
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 14)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar.badge.plus").foregroundStyle(.secondary)
            Text(headline).font(.headline)
            Spacer()
            if model.drafts.count > 1 {
                Picker("", selection: $model.selected) {
                    ForEach(model.drafts.indices, id: \.self) { i in Text("\(i + 1) of \(model.drafts.count)").tag(i) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private var headline: String {
        if model.reading { return "Reading clipboard…" }
        guard let d = model.draft else { return "InviteToCal" }
        switch d.kind {
        case .new: return "New meeting"
        case .reschedule: return "Move a meeting"
        case .cancel: return "Cancel a meeting"
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.reading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading on this Mac. Nothing leaves it.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
        } else if let d = model.draft {
            PanelDraftFields(model: model, draft: d, state: state).id(d.id)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.status.isEmpty ? "No meeting found in the clipboard text." : model.status)
                if !model.pasted.isEmpty {
                    Text(model.pasted.prefix(160) + (model.pasted.count > 160 ? "…" : ""))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Open in Window") { QuickPanelController.shared.openMainWindow() }
                .keyboardShortcut("e", modifiers: .command)
                .help("⌘E")
            if model.lastUndo != nil {
                Button("Undo") { model.undo() }
                    .keyboardShortcut("z", modifiers: .command)
            }
            Spacer()
            Button("Close") { QuickPanelController.shared.close() }
                .keyboardShortcut(.cancelAction)
            primaryButton
        }
    }

    @ViewBuilder
    private var primaryButton: some View {
        if let d = model.draft, !model.reading {
            PanelPrimaryButton(model: model, draft: d, state: state)
        }
    }
}

private struct PanelPrimaryButton: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: MeetingDraft
    @ObservedObject var state: PanelState

    var body: some View {
        if draft.done != nil {
            Button(nextLabel) { advance() }
                .keyboardShortcut(.defaultAction)
        } else {
            switch draft.kind {
            case .new:
                Button("Add to Calendar") { model.add(draft); }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.hasAccess || model.calendarID.isEmpty || draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
            case .reschedule:
                Button("Update Event") { model.update(draft) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.target == nil || !draft.hasSlot)
            case .cancel:
                Button("Delete Event…") { state.confirmDelete = true }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.target == nil)
            }
        }
    }

    private var hasNext: Bool { model.drafts.indices.contains(model.selected + 1) }
    private var nextLabel: String { hasNext ? "Next Meeting" : "Done" }

    private func advance() {
        if hasNext { model.selected += 1 } else { QuickPanelController.shared.close() }
    }
}

private struct PanelDraftFields: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: MeetingDraft
    @ObservedObject var state: PanelState
    @FocusState private var titleFocused: Bool

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                label("Title")
                TextField("Title", text: $draft.title).labelsHidden().focused($titleFocused)
            }
            if draft.kind != .new {
                GridRow(alignment: .firstTextBaseline) {
                    label(draft.kind == .reschedule ? "Moves" : "Deletes")
                    targetLine
                }
            }
            if draft.kind != .cancel {
                GridRow {
                    label(draft.kind == .reschedule ? "New time" : "When")
                    if draft.hasSlot {
                        HStack(spacing: 6) {
                            DatePicker("Date", selection: Binding(get: { draft.start }, set: { draft.moveDay(to: $0) }),
                                       displayedComponents: .date).labelsHidden()
                            DatePicker("Starts", selection: Binding(get: { draft.start }, set: { draft.moveStart(to: $0) }),
                                       displayedComponents: .hourAndMinute).labelsHidden()
                            Text("to").foregroundStyle(.secondary)
                            DatePicker("Ends", selection: $draft.end, in: draft.start.addingTimeInterval(5 * 60)...,
                                       displayedComponents: .hourAndMinute).labelsHidden()
                        }
                    } else {
                        Text("No new time in the message. Open in Window to set one.").foregroundStyle(.secondary)
                    }
                }
                GridRow {
                    label("Venue")
                    TextField("Venue", text: $draft.venue).labelsHidden()
                }
                if !draft.link.isEmpty {
                    GridRow {
                        label("Link")
                        TextField("Link", text: $draft.link).labelsHidden()
                    }
                }
            }
            if draft.kind == .new {
                GridRow {
                    label("Calendar")
                    Picker("Calendar", selection: $model.calendarID) {
                        ForEach(model.calendars) { c in
                            Label { Text(c.title) } icon: { colorDot(c.color) }.tag(c.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            statusRow
        }
        .onAppear { titleFocused = true }
        .onChange(of: state.focusTick) { _, _ in titleFocused = true }
        .confirmationDialog("Delete “\(draft.target?.title ?? "")”?", isPresented: $state.confirmDelete, titleVisibility: .visible) {
            Button("Delete Event", role: .destructive) {
                if let t = draft.target { model.delete(t, for: draft) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let t = draft.target { Text("\(Fmt.slot(t.start, t.end)). You can undo this right after.") }
        }
    }

    private func label(_ s: String) -> some View {
        Text(s).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
    }

    @ViewBuilder
    private var targetLine: some View {
        if let t = draft.target {
            VStack(alignment: .leading, spacing: 1) {
                Text(t.title).lineLimit(1)
                Text(Fmt.slot(t.start, t.end)).font(.caption).foregroundStyle(.secondary)
                if draft.matches.count > 1 || draft.picked != nil {
                    Text("\(draft.matches.count) possible events. Open in Window to pick another.")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        } else {
            Text(model.hasAccess ? "No matching event found. Open in Window to search." : "Calendar access is off.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        let text = statusText
        if !text.isEmpty {
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                HStack(spacing: 5) {
                    if !clashes.isEmpty && draft.done == nil {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    Text(text).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    private var clashes: [EventSnapshot] {
        guard draft.kind != .cancel, draft.hasSlot else { return [] }
        let others = model.events(on: draft.start).filter { !$0.isAllDay }
        _ = model.calendarVersion
        return Clash.find(start: draft.start, end: draft.end, among: others, ignoring: draft.target?.id)
    }

    private var statusText: String {
        if draft.done != nil { return model.status }
        if !clashes.isEmpty {
            return "Clashes with " + clashes.map { "\($0.title) (\(Fmt.time($0.start))–\(Fmt.time($0.end)))" }.joined(separator: ", ")
        }
        if draft.read.endGuessed && draft.kind == .new && !draft.slotEdited { return "No end time in the message, so it is one hour." }
        return ""
    }
}
