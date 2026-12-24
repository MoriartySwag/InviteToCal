import AppKit
import SwiftUI
import InviteCore

/// The whole app: one floating panel. Opening InviteToCal from Spotlight shows it with a paste box;
/// a pasted message is read at once and shown as rows to check, edit and add.
@MainActor
final class QuickPanelController: NSObject, NSWindowDelegate {
    static let shared = QuickPanelController()

    private var panel: QuickPanel?
    let state = PanelState()
    /// When the panel was last hidden (Esc, done, or clicking another app).
    private var hiddenAt: Date?
    /// How long an unfinished meeting is kept for the next time the panel is opened.
    static let keepFor: TimeInterval = 5 * 60
    /// The height the content asked for; applied outside SwiftUI's layout pass.
    private var wantedHeight: CGFloat = 0

    var window: NSWindow? { panel }
    var isVisible: Bool { panel?.isVisible ?? false }

    /// An empty paste box.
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
        state.mode = .paste
        present()
    }

    /// Reads `text` and shows the result.
    func read(text: String) {
        makePanel()
        let model = AppModel.shared
        state.reset()
        state.mode = .result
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

    /// Search the calendar. With `picking`, the chosen event becomes that meeting's event to move or delete.
    func showFind(picking: MeetingDraft? = nil) {
        makePanel()
        state.picking = picking
        state.armedDelete = false
        state.findQuery = ""
        AppModel.shared.searchText = ""
        AppModel.shared.editor = nil
        state.mode = .find
        present()
    }

    /// From Find back to the meeting being checked, or to the paste box if there is none.
    func back() {
        AppModel.shared.searchText = ""
        AppModel.shared.editor = nil
        state.picking = nil
        state.armedDelete = false
        if AppModel.shared.draft != nil || AppModel.shared.showingResult {
            state.mode = .result
            state.focusTick += 1
        } else {
            showPasteBox()
        }
    }

    func close() {
        panel?.orderOut(nil)
        noteHidden()
    }

    func noteHidden() { hiddenAt = Date() }

    /// Opening the app again (Spotlight, Finder). Within five minutes of leaving an unfinished meeting,
    /// it comes back as it was; otherwise an empty paste box.
    func reopen() {
        if isVisible || (hiddenAt.map { Date().timeIntervalSince($0) < Self.keepFor } ?? false) && hasUnfinishedWork {
            present()
        } else {
            showPasteBox()
        }
    }

    /// Something the user has not finished: text in the paste box, a read in progress, a meeting not yet
    /// added, updated or deleted, or a search.
    var hasUnfinishedWork: Bool {
        let model = AppModel.shared
        switch state.mode {
        case .paste: return !state.pasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .find: return true
        case .result: return model.reading || model.drafts.contains { $0.done == nil }
        }
    }

    private func present() {
        NSApp.activate()
        if let p = panel, !p.isVisible, let screen = NSScreen.main {
            // Upper third of the screen, like Spotlight.
            let f = screen.visibleFrame
            p.setFrameTopLeftPoint(NSPoint(x: f.midX - p.frame.width / 2, y: f.maxY - f.height * 0.22))
        }
        panel?.makeKeyAndOrderFront(nil)
        state.focusTick += 1
    }

    private func makePanel() {
        guard panel == nil else { return }
        // SwiftUI does not size the window (sizingOptions = []): letting NSHostingView resize a borderless
        // panel from inside its own layout pass re-entered Auto Layout until the stack overflowed (⌘E crash).
        // The content reports its height instead, and fit(height:) resizes the window afterwards.
        let host = NSHostingController(rootView: PanelRoot(model: AppModel.shared, state: state, login: LoginItem.shared))
        host.sizingOptions = []
        let p = QuickPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 120),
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

    /// Resizes the panel to the content, keeping the top edge where it is. Runs on the next turn of the
    /// main loop, never inside a layout pass.
    func fit(height: CGFloat) {
        wantedHeight = ceil(height)
        DispatchQueue.main.async { [weak self] in
            guard let self, let p = self.panel, self.wantedHeight > 0,
                  abs(p.frame.height - self.wantedHeight) > 0.5 else { return }
            let top = p.frame.maxY
            p.setFrame(NSRect(x: p.frame.minX, y: top - self.wantedHeight, width: p.frame.width, height: self.wantedHeight),
                       display: true)
            p.invalidateShadow()
        }
    }
}

final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) {
        if QuickPanelController.shared.state.mode == .find { QuickPanelController.shared.back() } else { QuickPanelController.shared.close() }
    }
}

enum PanelMode { case paste, result, find }

@MainActor
final class PanelState: ObservableObject {
    @Published var mode: PanelMode = .paste
    @Published var pasteText = ""
    /// Delete takes two presses of Return (or two clicks): the first arms it.
    @Published var armedDelete = false
    /// ⌘E: show every field and the highlighted message.
    @Published var details = false
    @Published var findQuery = "" { didSet { AppModel.shared.searchText = findQuery } }
    @Published var picking: MeetingDraft?
    @Published var detailsHeight: CGFloat = 0
    @Published var focusTick = 0
    var lastAction = Date.distantPast

    func reset() { armedDelete = false; details = false; picking = nil }

    /// ⌘E.
    func toggleDetails() {
        withAnimation(.easeInOut(duration: 0.15)) { details.toggle() }
    }

    /// One key press can reach both a field and the default button; act once.
    func debounce() -> Bool {
        guard Date().timeIntervalSince(lastAction) > 0.35 else { return false }
        lastAction = Date()
        return true
    }
}

// MARK: - Root

/// The panel's content at its natural height, top-aligned, reporting that height to the controller.
struct PanelRoot: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: PanelState
    @ObservedObject var login: LoginItem

    var body: some View {
        QuickPanelView(model: model, state: state, login: login)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { QuickPanelController.shared.fit(height: $0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct QuickPanelView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: PanelState
    @ObservedObject var login: LoginItem

    var body: some View {
        VStack(spacing: 0) {
            switch state.mode {
            case .paste:
                PasteBox(state: state, menu: menu)
            case .find:
                FindBox(model: model, state: state, menu: menu)
            case .result:
                if model.reading {
                    header {
                        ProgressView().controlSize(.small)
                        Text("Reading on this Mac…").foregroundStyle(.secondary)
                        Spacer()
                    }
                } else if let d = model.draft {
                    PanelDraft(model: model, draft: d, state: state, menu: menu).id(d.id)
                } else {
                    noMeeting
                }
            }
        }
        .frame(width: 480)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
        .background {
            // Keys that work anywhere in the panel.
            Group {
                Button("") { QuickPanelController.shared.showPasteBox() }.keyboardShortcut("n", modifiers: .command)
                Button("") { QuickPanelController.shared.showFind() }.keyboardShortcut("f", modifiers: .command)
                Button("") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
            }
            .opacity(0)
        }
    }

    private var noMeeting: some View {
        VStack(spacing: 0) {
            header {
                Image(systemName: "text.bubble").foregroundStyle(.secondary)
                Text(model.status.isEmpty ? "No meeting in this message." : model.status)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                menu
            }
            if !model.pasted.isEmpty {
                Text(model.pasted.prefix(200) + (model.pasted.count > 200 ? "…" : ""))
                    .font(.caption).foregroundStyle(.tertiary).lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
            Divider()
            footer {
                Keycap("⌘N"); Text("paste another")
                Spacer()
                Keycap("esc"); Text("close")
            }
        }
        .background { Button("") { QuickPanelController.shared.showPasteBox() }.keyboardShortcut(.defaultAction).opacity(0) }
    }

    /// The ⋯ menu: everything that used to be in the menu bar.
    var menu: some View {
        Menu {
            Button("Paste Another Message") { QuickPanelController.shared.showPasteBox() }
                .keyboardShortcut("n", modifiers: .command)
            Button("Find Event…") { QuickPanelController.shared.showFind() }
                .keyboardShortcut("f", modifiers: .command)
            if let u = model.lastUndo {
                Button("Undo: \(u.summary)") { model.undo() }
            }
            Divider()
            Menu("Add New Meetings To") {
                ForEach(model.calendars) { c in
                    Button { model.calendarID = c.id } label: {
                        Label { Text(c.title + (c.id == model.calendarID ? "  ✓" : "")) } icon: { colorDot(c.color, size: 10) }
                    }
                }
            }
            .disabled(model.calendars.isEmpty)
            Toggle("Launch at Login", isOn: Binding(get: { login.isOn }, set: { login.set($0) }))
            Divider()
            Button("Quit InviteToCal") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(login.problem ?? model.modelProblem ?? "More")
    }
}

func header<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    HStack(spacing: 8) { content() }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
}

func footer<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    HStack(spacing: 6) { content() }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .frame(height: 38)
}

/// A label on the left, the value on the right; tinted while one of its fields has focus.
func panelRow<V: View>(_ label: String, active: Bool = false, top: Bool = false, @ViewBuilder value: () -> V) -> some View {
    HStack(alignment: top ? .firstTextBaseline : .center, spacing: 16) {
        Text(label)
        Spacer(minLength: 8)
        value()
    }
    .padding(.horizontal, 16)
    .padding(.vertical, top ? 9 : 0)
    .frame(minHeight: 40)
    .background(active ? Color.primary.opacity(0.06) : .clear)
}

// MARK: - Paste box

private struct PasteBox<M: View>: View {
    @ObservedObject var state: PanelState
    let menu: M
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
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
                menu.padding(.top, 2)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(minHeight: 54, alignment: .topLeading)
            Divider()
            footer {
                Keycap("⌘V"); Text("paste")
                Spacer()
                Keycap("⌘F"); Text("find event")
                Spacer()
                Keycap("↩"); Text("read")
            }
        }
        .onAppear { focused = true }
        .onChange(of: state.focusTick) { _, _ in focused = true }
        .onChange(of: state.pasteText) { old, new in
            // A paste puts in a whole message at once: read it without waiting for Return.
            if new.count - old.count > 15 { read() }
        }
        .background { Button("") { read() }.keyboardShortcut(.defaultAction).opacity(0) }
    }

    private func read() {
        let text = state.pasteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, state.debounce() else { return }
        QuickPanelController.shared.read(text: text)
    }
}

// MARK: - A meeting

private struct PanelDraft<M: View>: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: MeetingDraft
    @ObservedObject var state: PanelState
    let menu: M
    @Environment(\.colorScheme) private var scheme

    enum Field: Hashable { case title, date, start, end, venue, link, id, pass, organiser, people, agenda }
    @FocusState private var focus: Field?

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Divider()
            VStack(spacing: 0) {
                if draft.kind != .new { targetRow }
                if draft.kind != .cancel { whenRows; mainRows }
                if draft.kind == .new { panelRow("Calendar") { calendarMenu } }
                if state.details {
                    // Scrolls, so a long message can never make the panel taller than the screen
                    // (that makes macOS and SwiftUI fight over the window size).
                    ScrollView {
                        VStack(spacing: 0) { detailRows }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { state.detailsHeight = $0 }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: min(max(state.detailsHeight, 40), 300))
                    .scrollIndicators(.automatic)
                    .scrollBounceBehavior(.basedOnSize)
                }
                noteLine
            }
            .labelsHidden()
            .datePickerStyle(.field)
            .padding(.vertical, 4)
            Divider()
            footerBar
        }
        .onAppear { focus = startField }
        .onChange(of: state.focusTick) { _, _ in focus = startField }
        .background {
            Group {
                Button("") { primary() }.keyboardShortcut(.defaultAction)
                Button("") { state.toggleDetails() }
                    .keyboardShortcut("e", modifiers: .command)
                Button("") { step(-1) }.keyboardShortcut("[", modifiers: .command)
                Button("") { step(1) }.keyboardShortcut("]", modifiers: .command)
            }
            .opacity(0)
        }
    }

    /// Start on the date, so the title is not selected and Return adds straight away.
    private var startField: Field? { draft.kind == .cancel || !draft.hasSlot ? nil : .date }

    // MARK: Title bar

    private var titleBar: some View {
        header {
            TextField("", text: $draft.title, prompt: Text("Title"))
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .focused($focus, equals: .title)
            Text(kindLabel).foregroundStyle(.secondary).fixedSize()
            if model.drafts.count > 1 { pager }
            if !model.checkNotes.isEmpty {
                Image(systemName: "info.circle")
                    .foregroundStyle(.tertiary)
                    .help("What the checks changed:\n" + model.checkNotes.map { "• " + $0 }.joined(separator: "\n"))
            }
            menu
        }
    }

    private var kindLabel: String {
        switch draft.kind {
        case .new: return "— new"
        case .reschedule: return "— moved"
        case .cancel: return "— cancelled"
        }
    }

    private var pager: some View {
        HStack(spacing: 2) {
            Button { step(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(model.selected == 0)
            Text("\(model.selected + 1) of \(model.drafts.count)").monospacedDigit()
            Button { step(1) } label: { Image(systemName: "chevron.right") }
                .disabled(model.selected + 1 >= model.drafts.count)
        }
        .buttonStyle(.borderless)
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize()
        .help("⌘[ and ⌘] move between meetings")
    }

    private func step(_ by: Int) {
        let next = model.selected + by
        guard model.drafts.indices.contains(next) else { return }
        state.armedDelete = false
        model.selected = next
    }

    // MARK: Rows

    private var targetRow: some View {
        panelRow(draft.kind == .reschedule ? "Moves" : "Deletes") {
            Menu {
                ForEach(draft.matches) { m in
                    Button("\(m.event.title) · \(Fmt.slot(m.event.start, m.event.end))") { model.choose(m, for: draft) }
                }
                if !draft.matches.isEmpty { Divider() }
                Button("Search Calendar…") { QuickPanelController.shared.showFind(picking: draft) }
            } label: {
                if let t = draft.target {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(t.title).lineLimit(1)
                        Text(Fmt.slot(t.start, t.end)).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(model.hasAccess ? "Choose event" : "No calendar access").foregroundStyle(.secondary)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var whenRows: some View {
        if draft.hasSlot {
            panelRow("Date", active: focus == .date) {
                DatePicker("", selection: Binding(get: { draft.start }, set: { draft.moveDay(to: $0) }),
                           displayedComponents: .date)
                    .focused($focus, equals: .date)
            }
            panelRow("Time", active: focus == .start || focus == .end) {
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
            panelRow("New time") {
                HStack(spacing: 8) {
                    Text("Not in the message").foregroundStyle(.secondary)
                    Button("Set") {
                        draft.hasSlot = true
                        if let t = draft.target { draft.setSlot(t.start, t.end) }
                        focus = .date
                    }
                    .buttonStyle(.link)
                }
            }
        }
    }

    @ViewBuilder
    private var mainRows: some View {
        panelRow("Location", active: focus == .venue) {
            PlainField(placeholder: "None", text: $draft.venue).focused($focus, equals: .venue)
        }
        if state.details || !draft.link.isEmpty {
            panelRow("Online", active: focus == .link) {
                PlainField(placeholder: "None", text: $draft.link).focused($focus, equals: .link)
            }
        }
    }

    @ViewBuilder
    private var detailRows: some View {
        if draft.kind != .cancel {
            panelRow("Meeting ID", active: focus == .id) { PlainField(placeholder: "None", text: $draft.meetingID).focused($focus, equals: .id) }
            panelRow("Passcode", active: focus == .pass) { PlainField(placeholder: "None", text: $draft.passcode).focused($focus, equals: .pass) }
            panelRow("Organiser", active: focus == .organiser) { PlainField(placeholder: "None", text: $draft.organiser).focused($focus, equals: .organiser) }
            panelRow("People", active: focus == .people) { PlainField(placeholder: "None", text: $draft.participants).focused($focus, equals: .people) }
            VStack(alignment: .leading, spacing: 4) {
                Text("Agenda and notes")
                PlainField(placeholder: "None", text: $draft.agenda, trailing: false, multiline: true)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focused($focus, equals: .agenda)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(focus == .agenda ? Color.primary.opacity(0.06) : .clear)
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("From the message").font(.caption).foregroundStyle(.secondary)
            Text(highlighted(model.pasted, draft.read.evidence, scheme))
                .font(.callout)
                .lineSpacing(2)
                .lineLimit(14)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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

    // MARK: Notes

    private var clashes: [EventSnapshot] {
        guard draft.kind != .cancel, draft.hasSlot, draft.done == nil else { return [] }
        _ = model.calendarVersion
        let others = model.events(on: draft.start).filter { !$0.isAllDay }
        return Clash.find(start: draft.start, end: draft.end, among: others, ignoring: draft.target?.id)
    }

    @ViewBuilder
    private var noteLine: some View {
        let (text, warn) = note
        if let text {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if warn { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                Text(text).fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var note: (String?, Bool) {
        if draft.done != nil { return (nil, false) }
        if !model.hasAccess {
            return ("Calendar access is off. Allow InviteToCal in System Settings › Privacy & Security › Calendars.", true)
        }
        if !clashes.isEmpty {
            let list = clashes.map { "\($0.title) (\(Fmt.times($0.start, $0.end)))" }.joined(separator: ", ")
            return ("Clashes with " + list, true)
        }
        if draft.kind != .new && draft.target == nil { return ("No similar event found. Choose one with Search Calendar.", false) }
        if draft.kind == .new && draft.read.endGuessed && !draft.slotEdited { return ("No end time in the message, so it is one hour.", false) }
        return (nil, false)
    }

    // MARK: Footer

    private var footerBar: some View {
        footer {
            if let done = draft.done {
                Image(systemName: "checkmark").foregroundStyle(.green)
                Text(doneText(done)).foregroundStyle(.primary)
                Button("Undo") { model.undo() }.buttonStyle(.link).padding(.leading, 4)
                Spacer()
                Keycap("↩"); Text(hasNext ? "next meeting" : "done")
            } else {
                Keycap("⇥"); Text("next field")
                Spacer()
                Keycap("⌘E"); Text(state.details ? "fewer details" : "all details")
                Spacer()
                Button(action: primary) {
                    HStack(spacing: 6) {
                        Keycap("↩")
                        Text(primaryLabel)
                            .foregroundStyle(state.armedDelete ? Color.red : (canAct ? Color.accentColor : Color.secondary.opacity(0.5)))
                    }
                }
                .buttonStyle(.plain)
                .disabled(!canAct)
            }
        }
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
        guard state.debounce() else { return }
        if draft.done != nil {
            if hasNext { step(1) } else { QuickPanelController.shared.close() }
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

// MARK: - Find Event

private struct FindBox<M: View>: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: PanelState
    let menu: M
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                ZStack(alignment: .leading) {
                    if state.findQuery.isEmpty {
                        Text(state.picking == nil ? "Find an event" : "Find the event this message changes")
                            .font(.system(size: 15)).foregroundStyle(.tertiary).allowsHitTesting(false)
                    }
                    TextField("", text: $state.findQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .focused($focused)
                }
                menu
            }
            Divider()
            results
            if let ed = model.editor, state.picking == nil {
                Divider()
                EditorRows(model: model, editor: ed, state: state)
            }
            Divider()
            footer {
                Keycap("esc"); Text(model.draft != nil ? "back to the meeting" : "back")
                Spacer()
                if let u = model.lastUndo, model.editor == nil {
                    Button("Undo: \(u.summary)") { model.undo() }.buttonStyle(.link).lineLimit(1)
                } else {
                    Text("30 days back to 180 days ahead")
                }
            }
        }
        .onAppear { focused = true }
        .onChange(of: state.focusTick) { _, _ in focused = true }
    }

    @ViewBuilder
    private var results: some View {
        if state.findQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("Type part of a title, place or note.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        } else if model.searchResults.isEmpty {
            Text(model.hasAccess ? "No events match." : "Calendar access is off.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        } else {
            VStack(spacing: 0) {
                ForEach(model.searchResults.prefix(model.editor == nil ? 7 : 3)) { e in
                    resultRow(e)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func resultRow(_ e: EventSnapshot) -> some View {
        let selected = model.editor?.event.id == e.id
        return Button {
            if let d = state.picking {
                d.picked = e
                d.chosenID = nil
                d.choose(e)
                QuickPanelController.shared.back()
            } else {
                state.armedDelete = false
                model.openEditor(e)
            }
        } label: {
            HStack(spacing: 10) {
                colorDot(e.color)
                Text(e.title).lineLimit(1)
                Spacer()
                Text(Fmt.slot(e.start, e.end)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .frame(height: 34)
            .background(selected ? Color.accentColor.opacity(0.15) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct EditorRows: View {
    @ObservedObject var model: AppModel
    @ObservedObject var editor: EventEditor
    @ObservedObject var state: PanelState

    var body: some View {
        VStack(spacing: 0) {
            panelRow("Title") { PlainField(placeholder: "Title", text: $editor.title) }
            panelRow("Starts") {
                DatePicker("", selection: Binding(get: { editor.start }, set: { new in
                    let length = editor.end.timeIntervalSince(editor.start)
                    editor.start = new
                    editor.end = new.addingTimeInterval(length)
                }), displayedComponents: [.date, .hourAndMinute])
            }
            panelRow("Ends") {
                DatePicker("", selection: $editor.end, in: editor.start.addingTimeInterval(5 * 60)...,
                           displayedComponents: [.date, .hourAndMinute])
            }
            panelRow("Location") { PlainField(placeholder: "None", text: $editor.location) }
            HStack(spacing: 14) {
                Button(state.armedDelete ? "Click again to delete" : "Delete Event") {
                    if state.armedDelete {
                        model.delete(editor.event, for: nil)
                        state.armedDelete = false
                    } else {
                        state.armedDelete = true
                    }
                }
                .buttonStyle(.link)
                .tint(.red)
                .foregroundStyle(.red)
                if editor.event.isRecurring {
                    Text("Repeating: this occurrence only").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Update Event") { if state.debounce() { model.saveEditor() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!editor.changed || editor.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
        }
        .labelsHidden()
        .datePickerStyle(.field)
        .padding(.vertical, 4)
    }
}
