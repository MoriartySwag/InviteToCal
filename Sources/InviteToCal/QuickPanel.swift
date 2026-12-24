import AppKit
import SwiftUI
import InviteCore

/// Mockup D: a small floating panel. Opening InviteToCal from Spotlight (or the menu bar) shows it with a
/// paste box; pasting a message reads it straight away.
@MainActor
final class QuickPanelController: NSObject, NSWindowDelegate {
    static let shared = QuickPanelController()

    private var panel: QuickPanel?
    let state = PanelState()

    /// Shows the panel with an empty paste box. ⌘V (or typing, then Return) reads the message.
    func showPasteBox() {
        makePanel()
        let model = AppModel.shared
        model.searchText = ""
        model.editor = nil
        model.pasted = ""
        model.drafts = []
        model.showingResult = false
        model.status = ""
        state.reset()
        state.pasteText = ""
        state.pasteMode = true
        present()
    }

    /// Reads `text` in the panel. Used by the paste box and by debug snapshots.
    func read(text: String) {
        makePanel()
        let model = AppModel.shared
        state.reset()
        state.pasteMode = false
        model.searchText = ""
        model.editor = nil
        model.pasted = text
        model.drafts = []
        model.showingResult = false
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.status = "Nothing to read. Paste a meeting message."
        } else {
            Task { await model.read() }
        }
        present()
    }

    private func present() {
        NSApp.activate()
        if let p = panel, let screen = NSScreen.main {
            // Upper third of the screen, like Spotlight.
            let f = screen.visibleFrame
            p.setFrameTopLeftPoint(NSPoint(x: f.midX - p.frame.width / 2, y: f.maxY - f.height * 0.22))
        }
        panel?.makeKeyAndOrderFront(nil)
        state.focusTick += 1
    }

    private func makePanel() {
        if panel == nil {
            let host = NSHostingController(rootView: QuickPanelView(model: AppModel.shared, state: state))
            host.sizingOptions = [.preferredContentSize]
            let p = QuickPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 260),
                               styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false)
            p.contentViewController = host
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .floating
            p.isFloatingPanel = true
            p.hidesOnDeactivate = true
            p.isMovableByWindowBackground = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isReleasedWhenClosed = false
            p.delegate = self
            panel = p
        }
    }

    func close() { panel?.orderOut(nil) }

    var window: NSWindow? { panel }

    func openMainWindow() {
        close()
        MainWindowController.shared.show()
    }

    func windowDidResize(_ notification: Notification) {
        panel?.invalidateShadow()
    }
}

final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@MainActor
final class PanelState: ObservableObject {
    /// Cancellations: the first Return arms the delete, the second does it.
    @Published var armedDelete = false
    @Published var focusTick = 0
    /// True while the panel shows the empty paste box.
    @Published var pasteMode = false
    @Published var pasteText = ""
    var lastAction = Date.distantPast
    func reset() { armedDelete = false }
}

struct QuickPanelView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: PanelState

    var body: some View {
        VStack(spacing: 0) {
            if state.pasteMode {
                PasteBox(state: state)
            } else if model.reading {
                message(icon: nil, "Reading on this Mac…", busy: true)
            } else if let d = model.draft {
                PanelDraft(model: model, draft: d, state: state).id(d.id)
            } else {
                message(icon: "text.bubble", model.status.isEmpty ? "No meeting found in this message." : model.status)
                Divider()
                HStack(spacing: 6) {
                    Button("Paste Another") { QuickPanelController.shared.showPasteBox() }.buttonStyle(.link)
                    Spacer()
                    Keycap("⌘E"); Text("open window")
                    Spacer()
                    Keycap("esc"); Text("close")
                }
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .frame(width: 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
        .background {
            // Keys that work anywhere in the panel.
            Group {
                Button("") { QuickPanelController.shared.openMainWindow() }.keyboardShortcut("e", modifiers: .command)
                Button("") { QuickPanelController.shared.close() }.keyboardShortcut(.cancelAction)
            }
            .opacity(0)
        }
    }

    private func message(icon: String?, _ text: String, busy: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if busy { ProgressView().controlSize(.small) }
            if let icon { Image(systemName: icon).foregroundStyle(.secondary) }
            VStack(alignment: .leading, spacing: 6) {
                Text(text)
                if !busy && !model.pasted.isEmpty {
                    Text(model.pasted.prefix(140) + (model.pasted.count > 140 ? "…" : ""))
                        .font(.caption).foregroundStyle(.tertiary).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

private struct PanelDraft: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: MeetingDraft
    @ObservedObject var state: PanelState

    enum Field: Hashable { case title, date, start, end, venue, link }
    @FocusState private var focus: Field?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            rows
            Divider()
            footer
        }
        .onAppear { focus = startField }
        .onChange(of: state.focusTick) { _, _ in focus = startField }
        .background {
            Button("") { primary() }.keyboardShortcut(.defaultAction).opacity(0)
        }
    }

    /// Start on the date, as in the mockup, so the title is not selected and Return adds straight away.
    private var startField: Field? { draft.kind == .cancel || !draft.hasSlot ? nil : .date }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            TextField("Title", text: $draft.title)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .focused($focus, equals: .title)
            Text(source).foregroundStyle(.secondary).fixedSize()
            if model.drafts.count > 1 {
                Text("\(model.selected + 1) of \(model.drafts.count)")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
    }

    private var source: String {
        switch draft.kind {
        case .new: return "— new"
        case .reschedule: return "— moved"
        case .cancel: return "— cancelled"
        }
    }

    // MARK: Rows

    @ViewBuilder
    private var rows: some View {
        VStack(spacing: 0) {
            if draft.kind != .new {
                row(draft.kind == .reschedule ? "Moves" : "Deletes", active: false) {
                    if let t = draft.target {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(t.title).lineLimit(1)
                            Text(Fmt.slot(t.start, t.end)).font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text(model.hasAccess ? "No matching event" : "No calendar access").foregroundStyle(.secondary)
                    }
                }
            }
            if draft.kind != .cancel {
                if draft.hasSlot {
                    row("Date", active: focus == .date) {
                        DatePicker("", selection: Binding(get: { draft.start }, set: { draft.moveDay(to: $0) }),
                                   displayedComponents: .date)
                            .focused($focus, equals: .date)
                    }
                    row("Time", active: focus == .start || focus == .end) {
                        HStack(spacing: 4) {
                            DatePicker("", selection: Binding(get: { draft.start }, set: { draft.moveStart(to: $0) }),
                                       displayedComponents: .hourAndMinute)
                                .focused($focus, equals: .start)
                            Text("–").foregroundStyle(.secondary)
                            DatePicker("", selection: $draft.end, in: draft.start.addingTimeInterval(5 * 60)...,
                                       displayedComponents: .hourAndMinute)
                                .focused($focus, equals: .end)
                        }
                    }
                } else {
                    row("New time", active: false) { Text("Not in the message").foregroundStyle(.secondary) }
                }
                row("Location", active: focus == .venue) {
                    PlainField(placeholder: "None", text: $draft.venue).focused($focus, equals: .venue)
                }
                if !draft.link.isEmpty {
                    row("Online", active: focus == .link) {
                        TextField("None", text: $draft.link).textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing).truncationMode(.middle).focused($focus, equals: .link)
                    }
                }
            }
            if draft.kind == .new {
                row("Calendar", active: false) { calendarMenu }
            }
            if let note = note {
                HStack(spacing: 6) {
                    if !clashes.isEmpty { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    Text(note).lineLimit(2)
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .labelsHidden()
        .datePickerStyle(.field)
        .padding(.vertical, 4)
    }

    private func row<V: View>(_ label: String, active: Bool, @ViewBuilder value: () -> V) -> some View {
        HStack(spacing: 16) {
            Text(label)
            Spacer(minLength: 8)
            value()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 40)
        .background(active ? Color.primary.opacity(0.06) : .clear)
    }

    private var calendarMenu: some View {
        Menu {
            ForEach(model.calendars) { c in
                Button { model.calendarID = c.id } label: { Label { Text(c.title) } icon: { colorDot(c.color, size: 10) } }
            }
        } label: {
            HStack(spacing: 6) {
                if let c = model.calendars.first(where: { $0.id == model.calendarID }) {
                    colorDot(c.color); Text(c.title)
                } else {
                    Text("None")
                }
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var clashes: [EventSnapshot] {
        guard draft.kind != .cancel, draft.hasSlot, draft.done == nil else { return [] }
        _ = model.calendarVersion
        let others = model.events(on: draft.start).filter { !$0.isAllDay }
        return Clash.find(start: draft.start, end: draft.end, among: others, ignoring: draft.target?.id)
    }

    private var note: String? {
        if !clashes.isEmpty { return "Clashes with " + clashes.map(\.title).joined(separator: ", ") }
        if draft.kind == .new && draft.read.endGuessed && !draft.slotEdited && draft.done == nil {
            return "No end time in the message, so it is one hour."
        }
        return nil
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            if let done = draft.done {
                Image(systemName: "checkmark").foregroundStyle(.green)
                Text(doneText(done)).foregroundStyle(.primary)
                Button("Undo") { model.undo() }.buttonStyle(.link).padding(.leading, 4)
                Spacer()
                Keycap("↩"); Text(hasNext ? "next meeting" : "close")
            } else {
                Keycap("⇥"); Text("next field")
                Spacer()
                Keycap("⌘E"); Text("edit")
                Spacer()
                Keycap("↩")
                Text(primaryLabel).foregroundStyle(state.armedDelete ? Color.red : (canAct ? .secondary : Color.secondary.opacity(0.5)))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .frame(height: 38)
    }

    private var hasNext: Bool { model.drafts.indices.contains(model.selected + 1) }

    private var canAct: Bool {
        switch draft.kind {
        case .new: return model.hasAccess && !model.calendarID.isEmpty && !draft.title.trimmingCharacters(in: .whitespaces).isEmpty
        case .reschedule: return draft.target != nil && draft.hasSlot
        case .cancel: return draft.target != nil
        }
    }

    private var primaryLabel: String {
        switch draft.kind {
        case .new: return "Add to Calendar"
        case .reschedule: return "Update Event"
        case .cancel: return state.armedDelete ? "Press again to delete" : "Delete Event"
        }
    }

    private func doneText(_ r: UndoRecord) -> String {
        switch r {
        case .added: return "Added to \(model.calendars.first { $0.id == model.calendarID }?.title ?? "Calendar")"
        case .updated: return "Event updated"
        case .deleted: return "Event deleted"
        }
    }

    private func primary() {
        // One key press can reach both the field and the default button; act once.
        guard Date().timeIntervalSince(state.lastAction) > 0.35 else { return }
        state.lastAction = Date()
        if draft.done != nil {
            if hasNext { model.selected += 1; state.armedDelete = false } else { QuickPanelController.shared.close() }
            return
        }
        guard canAct else { return }
        switch draft.kind {
        case .new: model.add(draft)
        case .reschedule: model.update(draft)
        case .cancel:
            if state.armedDelete, let t = draft.target {
                model.delete(t, for: draft)
                state.armedDelete = false
            } else {
                state.armedDelete = true
            }
        }
    }
}

/// The first thing the panel shows: a box to paste the message into.
private struct PasteBox: View {
    @ObservedObject var state: PanelState
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if state.pasteText.isEmpty {
                    Text("Paste a meeting message")
                        .font(.system(size: 17))
                        .foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                }
                TextField("", text: $state.pasteText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: state.pasteText.isEmpty ? 17 : 13))
                    .lineLimit(1...8)
                    .focused($focused)
                    .onSubmit(read)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(minHeight: 54, alignment: .topLeading)
            Divider()
            HStack(spacing: 6) {
                Keycap("⌘V"); Text("paste")
                Spacer()
                Keycap("↩"); Text("read")
                Spacer()
                Keycap("esc"); Text("close")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .frame(height: 38)
        }
        .onAppear { focused = true }
        .onChange(of: state.focusTick) { _, _ in focused = true }
        .onChange(of: state.pasteText) { old, new in
            // A paste puts in a whole message at once: read it without waiting for Return.
            if new.count - old.count > 15 { read() }
        }
        .background {
            Button("") { read() }.keyboardShortcut(.defaultAction).opacity(0)
        }
    }

    private func read() {
        guard Date().timeIntervalSince(state.lastAction) > 0.35 else { return }
        let text = state.pasteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        state.lastAction = Date()
        QuickPanelController.shared.read(text: text)
    }
}
