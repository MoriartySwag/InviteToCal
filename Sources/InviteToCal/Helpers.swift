import SwiftUI
import AppKit
import InviteCore

enum Fmt {
    static func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()) }
    static func dayShort(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func slot(_ s: Date, _ e: Date) -> String { "\(dayShort(s)), \(time(s))–\(time(e))" }
}

extension RGB {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}

/// A filled circle in a calendar's colour. Drawn as a non-template image so menus keep the colour.
func colorDot(_ rgb: RGB, size: CGFloat = 10) -> Image {
    let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        rgb.nsColor.setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
        return true
    }
    img.isTemplate = false
    return Image(nsImage: img)
}

/// Highlight colours for the parts of the message the model used.
enum Mark: CaseIterable {
    case title, when, venue, old

    var color: Color {
        switch self {
        case .title: return Color.accentColor
        case .when: return Color.orange
        case .venue: return Color.green
        case .old: return Color.gray
        }
    }

    var label: String {
        switch self {
        case .title: return "Title"
        case .when: return "Date and time"
        case .venue: return "Venue"
        case .old: return "Earlier slot"
        }
    }
}
