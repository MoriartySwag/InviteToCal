import SwiftUI
import InviteCore

/// What the day view draws on top of existing events.
struct Proposal: Equatable {
    enum Style { case add, move, edit, delete }
    var style: Style
    var title: String
    var start: Date?
    var end: Date?
    /// The existing event this changes: drawn faded, and not counted as a clash.
    var existing: EventSnapshot?
}

/// The right side of the main window: one day, existing events in grey, the meeting dashed.
struct DayView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let ed = model.editor {
            EditorDay(model: model, editor: ed)
        } else if let d = model.draft {
            DraftDay(model: model, draft: d)
        } else {
            DayCanvas(model: model, proposal: nil)
        }
    }
}

private struct DraftDay: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: MeetingDraft

    var body: some View { DayCanvas(model: model, proposal: proposal) }

    private var proposal: Proposal {
        switch draft.kind {
        case .new:
            return Proposal(style: .add, title: draft.title, start: draft.start, end: draft.end)
        case .reschedule:
            return Proposal(style: .move, title: draft.title,
                            start: draft.hasSlot ? draft.start : nil, end: draft.hasSlot ? draft.end : nil,
                            existing: draft.target)
        case .cancel:
            return Proposal(style: .delete, title: draft.target?.title ?? draft.title, existing: draft.target)
        }
    }
}

struct EditorDay: View {
    @ObservedObject var model: AppModel
    @ObservedObject var editor: EventEditor

    var body: some View {
        DayCanvas(model: model, proposal: Proposal(style: .edit, title: editor.title, start: editor.start,
                                                  end: editor.end, existing: editor.event))
    }
}

struct DayCanvas: View {
    @ObservedObject var model: AppModel
    let proposal: Proposal?

    private let hourHeight: CGFloat = 52
    private let gutter: CGFloat = 44
    private let cal = Calendar.current

    var body: some View {
        let day = model.shownDay
        let _ = model.calendarVersion
        let all = model.events(on: day)
        let timed = all.filter { !$0.isAllDay && $0.id != proposal?.existing?.id }
        let allDay = all.filter(\.isAllDay)
        let clashes = clashList(timed)

        VStack(alignment: .leading, spacing: 0) {
            header(day, clashes: clashes)
            if !allDay.isEmpty {
                HStack(spacing: 6) {
                    ForEach(allDay) { e in
                        Text(e.title).font(.caption).lineLimit(1)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Palette.existing, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
            Divider().padding(.horizontal, 16)
            ScrollViewReader { proxy in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        // Scroll targets sit a little above each hour line, so its label is not cut off.
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { h in Color.clear.frame(height: hourHeight).id(h) }
                        }
                        .padding(.top, -16)
                        grid
                        GeometryReader { geo in
                            let width = geo.size.width - gutter - 4
                            let placed = placement(timed, day: day)
                            existingBlocks(timed, day: day, width: width, placed: placed, clashIDs: Set(clashes.map(\.id)))
                            if let p = proposal {
                                proposalBlocks(p, day: day, width: width,
                                               placed: placed[Self.proposalID], oldPlaced: placed[Self.oldID])
                            }
                        }
                        .frame(height: hourHeight * 24)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.never)
                .onAppear { scroll(proxy) }
                .onChange(of: scrollTarget) { _, _ in withAnimation(.easeInOut(duration: 0.2)) { scroll(proxy) } }
            }
        }
    }

    // MARK: Header

    private func header(_ day: Date, clashes: [EventSnapshot]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.headline)
                if !cal.isDate(day, equalTo: .now, toGranularity: .year) {
                    Text(day.formatted(.dateTime.year())).font(.headline).foregroundStyle(.secondary).padding(.leading, 4)
                }
                Spacer()
                Group {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }.help("Previous day")
                    Button("Today") { model.shownDay = cal.startOfDay(for: .now) }
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }.help("Next day")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
            if let jump = jumpButton { jump }
            if !clashes.isEmpty {
                Text("Clashes with " + clashes.map(\.title).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var jumpButton: AnyView? {
        let day = model.shownDay
        if let s = proposal?.start, !cal.isDate(s, inSameDayAs: day) {
            return AnyView(Button("Show \(Fmt.dayShort(s))") { model.shownDay = cal.startOfDay(for: s) }
                .buttonStyle(.link).font(.caption))
        }
        if let e = proposal?.existing, !cal.isDate(e.start, inSameDayAs: day) {
            let label = proposal?.style == .move ? "Show old time, \(Fmt.dayShort(e.start))" : "Show \(Fmt.dayShort(e.start))"
            return AnyView(Button(label) { model.shownDay = cal.startOfDay(for: e.start) }
                .buttonStyle(.link).font(.caption))
        }
        return nil
    }

    private func shift(_ days: Int) {
        model.shownDay = cal.date(byAdding: .day, value: days, to: model.shownDay) ?? model.shownDay
    }

    private func clashList(_ timed: [EventSnapshot]) -> [EventSnapshot] {
        guard let p = proposal, p.style != .delete, let s = p.start, let e = p.end, cal.isDate(s, inSameDayAs: model.shownDay) else { return [] }
        return Clash.find(start: s, end: e, among: timed, ignoring: p.existing?.id)
    }

    // MARK: Grid

    private var grid: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                HStack(alignment: .top, spacing: 6) {
                    Text(hourLabel(h))
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .frame(width: gutter - 6, alignment: .leading)
                        .offset(y: -6)
                    Rectangle().fill(Palette.line.opacity(0.6)).frame(height: 0.5)
                }
                .frame(height: hourHeight, alignment: .top)

            }
        }
    }

    private func hourLabel(_ h: Int) -> String {
        guard h > 0, let d = cal.date(bySettingHour: h, minute: 0, second: 0, of: model.shownDay) else { return "" }
        return d.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated)))
    }

    private var scrollTarget: String {
        let start = proposal?.start ?? proposal?.existing?.start
        return "\(model.shownDay.timeIntervalSince1970)-\(start.map { cal.component(.hour, from: $0) } ?? -1)"
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        var hour = 8
        if let s = proposal?.start ?? proposal?.existing?.start, cal.isDate(s, inSameDayAs: model.shownDay) {
            hour = cal.component(.hour, from: s)
        } else if let first = model.events(on: model.shownDay).first(where: { !$0.isAllDay }) {
            hour = cal.component(.hour, from: first.start)
        }
        proxy.scrollTo(max(0, hour - 1), anchor: .top)
    }

    // MARK: Layout

    private func y(_ d: Date, day: Date) -> CGFloat {
        CGFloat(min(max(d.timeIntervalSince(day) / 60, 0), 24 * 60)) * hourHeight / 60
    }

    private func frame(_ s: Date, _ e: Date, day: Date) -> (y: CGFloat, h: CGFloat) {
        let top = y(s, day: day)
        return (top, max(y(e, day: day) - top, 18))
    }

    struct Placed { var col: Int; var cols: Int }

    /// Side-by-side columns for overlapping items (existing events, the proposed slot and the old slot).
    private func layout(_ items: [(id: String, start: Date, end: Date)]) -> [String: Placed] {
        var out: [String: Placed] = [:]
        var group: [(String, Date, Int)] = []
        var groupEnd = Date.distantPast
        func flush() {
            let n = (group.map(\.2).max() ?? 0) + 1
            for g in group { out[g.0] = Placed(col: g.2, cols: n) }
            group = []
        }
        for it in items.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            if it.start >= groupEnd { flush() }
            var col = 0
            while group.contains(where: { $0.2 == col && $0.1 > it.start }) { col += 1 }
            group.append((it.id, it.end, col))
            groupEnd = max(groupEnd, it.end)
        }
        flush()
        return out
    }

    private static let proposalID = "__proposal__"
    private static let oldID = "__old__"

    /// The faded "before" block, unless it is the same slot as the proposal (nothing moved yet).
    private func oldShown(day: Date) -> EventSnapshot? {
        guard let p = proposal, let old = p.existing, cal.isDate(old.start, inSameDayAs: day) else { return nil }
        if p.style != .delete, p.start == old.start, p.end == old.end { return nil }
        return old
    }

    private func placement(_ events: [EventSnapshot], day: Date) -> [String: Placed] {
        var items = events.map { (id: $0.id, start: $0.start, end: $0.end) }
        if let p = proposal, p.style != .delete, let s = p.start, let e = p.end, cal.isDate(s, inSameDayAs: day) {
            items.append((id: Self.proposalID, start: s, end: e))
        }
        if let old = oldShown(day: day) { items.append((id: Self.oldID, start: old.start, end: old.end)) }
        return layout(items)
    }

    // MARK: Blocks

    private func existingBlocks(_ events: [EventSnapshot], day: Date, width: CGFloat, placed: [String: Placed], clashIDs: Set<String>) -> some View {
        ForEach(events) { e in
            let p = placed[e.id] ?? Placed(col: 0, cols: 1)
            let f = frame(e.start, e.end, day: day)
            let w = width / CGFloat(p.cols)
            let clash = clashIDs.contains(e.id)
            block(title: e.title, detail: clash ? "\(Fmt.times(e.start, e.end)) · clash" : Fmt.times(e.start, e.end),
                  height: f.h, titleColor: .primary.opacity(0.75))
                .frame(width: max(w - 3, 10), height: f.h, alignment: .topLeading)
                .background(Palette.existing, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(alignment: .leading) {
                    UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 5)
                        .fill(clash ? Color.orange : Palette.existingBar).frame(width: 3)
                }
                .offset(x: gutter + CGFloat(p.col) * w, y: f.y)
                .help("\(e.title)\n\(Fmt.slot(e.start, e.end)) · \(e.calendarTitle)")
        }
    }

    @ViewBuilder
    private func proposalBlocks(_ p: Proposal, day: Date, width: CGFloat, placed: Placed?, oldPlaced: Placed?) -> some View {
        if let old = oldShown(day: day) {
            let f = frame(old.start, old.end, day: day)
            let op = oldPlaced ?? Placed(col: 0, cols: 1)
            let ow = width / CGFloat(op.cols)
            let deleting = p.style == .delete
            block(title: old.title,
                  detail: (deleting ? "Will be deleted" : "Was \(Fmt.times(old.start, old.end))"),
                  height: f.h, titleColor: .secondary, strike: deleting)
                .frame(width: max(ow - 3, 10), height: f.h, alignment: .topLeading)
                .background(Palette.existing.opacity(0.5), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(deleting ? Color.red.opacity(0.6) : Palette.existingBar.opacity(0.7),
                                  style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .offset(x: gutter + CGFloat(op.col) * ow, y: f.y)
        }
        if p.style != .delete, let s = p.start, let e = p.end, cal.isDate(s, inSameDayAs: day) {
            let f = frame(s, e, day: day)
            let pl = placed ?? Placed(col: 0, cols: 1)
            let w = width / CGFloat(pl.cols)
            block(title: p.title.isEmpty ? "New meeting" : p.title, detail: Fmt.times(s, e), height: f.h,
                  titleColor: .accentColor, detailColor: .accentColor)
                .frame(width: max(w - 3, 10), height: f.h, alignment: .topLeading)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
                .overlay(alignment: .leading) {
                    UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 5)
                        .fill(Color.accentColor).frame(width: 3)
                }
                .offset(x: gutter + CGFloat(pl.col) * w, y: f.y)
                .animation(.easeInOut(duration: 0.15), value: f.y)
        }
    }

    private func block(title: String, detail: String, height: CGFloat, titleColor: Color,
                       detailColor: Color = .secondary, strike: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(titleColor)
                .lineLimit(height > 40 ? 2 : 1).strikethrough(strike)
            if height > 30 {
                Text(detail).font(.system(size: 10)).monospacedDigit().foregroundStyle(detailColor.opacity(0.85)).lineLimit(1)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 5)
        .padding(.vertical, 4)
    }
}
