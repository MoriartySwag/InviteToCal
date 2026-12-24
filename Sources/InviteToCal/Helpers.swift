import SwiftUI
import AppKit
import InviteCore

enum Fmt {
    static func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()) }
    static func dayShort(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func times(_ s: Date, _ e: Date) -> String { "\(time(s))–\(time(e))" }
    static func slot(_ s: Date, _ e: Date) -> String { "\(dayShort(s)) · \(times(s, e))" }
}

extension RGB {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}

/// A filled circle in a calendar's colour. Drawn as a non-template image so menus keep the colour.
func colorDot(_ rgb: RGB, size: CGFloat = 8) -> Image {
    let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        rgb.nsColor.setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
        return true
    }
    img.isTemplate = false
    return Image(nsImage: img)
}

/// Colours that work in light and dark mode.
enum Palette {
    static let card = Color(nsColor: .controlBackgroundColor)
    static let window = Color(nsColor: .windowBackgroundColor)
    static let line = Color(nsColor: .separatorColor)
    /// The day sidebar: a step away from the window background, like a source list.
    static let sidebar = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.965, alpha: 1)
    })
    static let existing = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.24, alpha: 1) : NSColor(white: 0.90, alpha: 1)
    })
    static let existingBar = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.45, alpha: 1) : NSColor(white: 0.68, alpha: 1)
    })
}

/// Highlight colours for the parts of the message the model used.
enum Mark: CaseIterable {
    case title, when, venue, old

    func fill(_ scheme: ColorScheme) -> Color {
        let dark = scheme == .dark
        switch self {
        case .title: return Color(red: 0.25, green: 0.52, blue: 0.96).opacity(dark ? 0.32 : 0.16)
        case .when: return Color(red: 0.98, green: 0.74, blue: 0.18).opacity(dark ? 0.30 : 0.26)
        case .venue: return Color(red: 0.25, green: 0.72, blue: 0.40).opacity(dark ? 0.30 : 0.18)
        case .old: return Color.gray.opacity(dark ? 0.32 : 0.18)
        }
    }

    var label: String {
        switch self {
        case .title: return "Title"
        case .when: return "Date and time"
        case .venue: return "Venue"
        case .old: return "Earlier time"
        }
    }
}

/// A rounded, bordered box, like a grouped list section.
struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.line))
    }
}

/// One line of a card: a grey label on the left, the value on the right.
struct InfoRow<Value: View>: View {
    let label: String
    var alignTop = false
    @ViewBuilder var value: Value

    var body: some View {
        HStack(alignment: alignTop ? .firstTextBaseline : .center, spacing: 16) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            value.multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 38)
        .padding(.vertical, alignTop ? 8 : 0)
    }
}

struct RowDivider: View {
    var body: some View { Divider().padding(.leading, 14) }
}

/// A key cap like ↩ or ⌘E, for keyboard hints.
struct Keycap: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 16)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.secondary.opacity(0.5)))
    }
}

/// A borderless text field whose placeholder is drawn in grey (prompt colours are not honoured everywhere).
struct PlainField: View {
    let placeholder: String
    @Binding var text: String
    var trailing = true
    var multiline = false

    var body: some View {
        ZStack(alignment: trailing ? .trailing : .leading) {
            if text.isEmpty {
                Text(placeholder).foregroundStyle(.tertiary).allowsHitTesting(false)
            }
            if multiline {
                TextField("", text: $text, axis: .vertical).lineLimit(1...8)
            } else {
                TextField("", text: $text)
            }
        }
        .textFieldStyle(.plain)
        .multilineTextAlignment(trailing ? .trailing : .leading)
    }
}
