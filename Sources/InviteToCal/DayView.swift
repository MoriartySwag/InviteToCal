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

/// Right side of the main window: one day, existing events in grey, the meeting dashed.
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

    var body: some View {
        DayCanvas(model: model, proposal: proposal)
    }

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

private struct EditorDay: View {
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

    private let hourHeight: CGFloat = 44
    private let gutter: CGFloat = 48
    private let cal = Calendar.current

    var body: some View {
        let day = model.shownDay
        let all = model.events(on: day)
        let _ = model.calendarVersion
        let timed = all.filter { !$0.isAllDay && $0.id != proposal?.existing?.id }
        let allDay = all.filter(\.isAllDay)
        let clashes = clashList(timed)

        VStack(spacing: 0) {
            header(day)
            if !allDay.isEmpty {
                HStack(spacing: 6) {
                    Text("All day").font(.caption).foregroundStyle(.secondary).frame(width: gutter - 8, alignment: .trailing)
                    ForEach(allDay) { e in
                        Text(e.title).font(.caption).lineLimit(1)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            clashBar(clashes)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        grid
                        GeometryReader { geo in
                            let width = geo.size.width - gutter - 8
                            existingBlocks(timed, day: day, width: width)
                            if let p = proposal {
                                let placed = placement(timed, day: day)
                                proposalBlocks(p, day: day, width: width, clashes: !clashes.isEmpty,
                                               placed: placed[Self.proposalID], oldPlaced: placed[Self.oldID])
                            }
                        }
                        .frame(height: hourHeight * 24)
                    }
                    .padding(.vertical, 8)
                }
                .onAppear { scroll(proxy) }
                .onChange(of: scrollTarget) { _, _ in scroll(proxy) }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: Header

    private func header(_ day: Date) -> some View {
        HStack(spacing: 8) {
            Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.borderless).help("Previous day")
            Button { shift(1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.borderless).help("Next day")
            Text(Fmt.day(day)).font(.headline)
            Spacer()
            if let s = proposal?.start, !cal.isDate(s, inSameDayAs: day) {
                Button("Go to Meeting") { model.shownDay = cal.startOfDay(for: s) }
            }
            if let e = proposal?.existing, !cal.isDate(e.start, inSameDayAs: day) {
                Button(proposal?.style == .move ? "Go to Old Time" : "Go to Event") { model.shownDay = cal.startOfDay(for: e.start) }
            }
            Button("Today") { model.shownDay = cal.startOfDay(for: .now) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func shift(_ days: Int) {
        model.shownDay = cal.date(byAdding: .day, value: days, to: model.shownDay) ?? model.shownDay
    }

    @ViewBuilder
    private func clashBar(_ clashes: [EventSnapshot]) -> some View {
        if !clashes.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                Text("Clashes with " + clashes.map { "\($0.title) (\(Fmt.time($0.start))–\(Fmt.time($0.end)))" }.joined(separator: ", "))
                    .lineLimit(2)
                Spacer()
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private func clashList(_ timed: [EventSnapshot]) -> [EventSnapshot] {
        guard let p = proposal, p.style != .delete, let s = p.start, let e = p.end, cal.isDate(s, inSameDayAs: model.shownDay) else { return [] }
        return Clash.find(start: s, end: e, among: timed, ignoring: p.existing?.id)
    }

    // MARK: Grid

    private var grid: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                HStack(alignment: .top, spacing: 4) {
                    Text(hourLabel(h))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: gutter - 8, alignment: .trailing)
                        .offset(y: -6)
                    VStack { Divider() }
                }
                .frame(height: hourHeight, alignment: .top)
                .id(h)
            }
        }
    }

    private func hourLabel(_ h: Int) -> String {
        guard h > 0, let d = cal.date(bySettingHour: h, minute: 0, second: 0, of: model.shownDay) else { return "" }
        return d.formatted(.dateTime.hour())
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

    // MARK: Blocks

    private func y(_ d: Date, day: Date) -> CGFloat {
        let minutes = d.timeIntervalSince(day) / 60
        return CGFloat(min(max(minutes, 0), 24 * 60)) * hourHeight / 60
    }

    private func frame(_ s: Date, _ e: Date, day: Date) -> (y: CGFloat, h: CGFloat) {
        let top = y(s, day: day)
        return (top, max(y(e, day: day) - top, 16))
    }

    struct Placed { var col: Int; var cols: Int }

    /// Side-by-side columns for overlapping items (existing events and the proposed slot).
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

    private func existingBlocks(_ events: [EventSnapshot], day: Date, width: CGFloat) -> some View {
        let placed = placement(events, day: day)
        return ForEach(events) { e in
            let p = placed[e.id] ?? Placed(col: 0, cols: 1)
            let col = p.col
            let f = frame(e.start, e.end, day: day)
            let w = width / CGFloat(p.cols)
            block(title: e.title, time: "\(Fmt.time(e.start))–\(Fmt.time(e.end))", height: f.h)
                .frame(width: max(w - 2, 10), height: f.h, alignment: .topLeading)
                .background(Color.gray.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color.gray.opacity(0.55)).frame(width: 3)
                        .clipShape(RoundedRectangle(cornerRadius: 1.5))
                }
                .offset(x: gutter + CGFloat(col) * w, y: f.y)
                .help("\(e.title)\n\(Fmt.slot(e.start, e.end)) · \(e.calendarTitle)")
        }
    }

    @ViewBuilder
    private func proposalBlocks(_ p: Proposal, day: Date, width: CGFloat, clashes: Bool, placed: Placed?, oldPlaced: Placed?) -> some View {
        if let old = oldShown(day: day) {
            let f = frame(old.start, old.end, day: day)
            let op = oldPlaced ?? Placed(col: 0, cols: 1)
            let ow = width / CGFloat(op.cols)
            let label = p.style == .delete ? "To be deleted" : (p.style == .move ? "Old time" : "Before")
            block(title: old.title, time: "\(label) · \(Fmt.time(old.start))–\(Fmt.time(old.end))", height: f.h, strike: p.style == .delete)
                .frame(width: max(ow - 2, 10), height: f.h, alignment: .topLeading)
                .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.style == .delete ? Color.red.opacity(0.7) : Color.gray.opacity(0.5),
                                                                  style: StrokeStyle(lineWidth: 1, dash: p.style == .delete ? [4, 3] : [])))
                .opacity(0.55)
                .offset(x: gutter + CGFloat(op.col) * ow, y: f.y)
        }
        if p.style != .delete, let s = p.start, let e = p.end, cal.isDate(s, inSameDayAs: day) {
            let f = frame(s, e, day: day)
            let tint = clashes ? Color.orange : Color.accentColor
            let pl = placed ?? Placed(col: 0, cols: 1)
            let w = width / CGFloat(pl.cols)
            block(title: p.title.isEmpty ? "New meeting" : p.title,
                  time: "\(Fmt.time(s))–\(Fmt.time(e))" + (clashes ? " · clash" : ""), height: f.h)
                .frame(width: max(w - 2, 10), height: f.h, alignment: .topLeading)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(tint, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])))
                .offset(x: gutter + CGFloat(pl.col) * w, y: f.y)
        }
    }

    private func block(title: String, time: String, height: CGFloat, strike: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).fontWeight(.medium).lineLimit(height > 30 ? 2 : 1).strikethrough(strike)
            if height > 26 { Text(time).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
    }
}
