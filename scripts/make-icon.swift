// Draws the app icon and writes Resources/AppIcon.icns.
//   swift scripts/make-icon.swift
//
// A calendar card shaped like a chat bubble (a message becoming an event) on a deep blue squircle,
// with one day checked. Drawn on Apple's 1024 grid: the squircle is 824 pt with a 100 pt margin.
import AppKit

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func draw(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(size) / 1024
    ctx.scaleBy(x: s, y: s)

    // Background squircle with a soft drop shadow.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    rgb(0x24457A).setFill()
    tilePath.fill()
    ctx.restoreGState()
    // Very gentle top light, as on system icons.
    ctx.saveGState()
    tilePath.addClip()
    NSGradient(starting: rgb(0x3767A8), ending: rgb(0x1F3C6C))!.draw(in: tile, angle: -90)
    ctx.restoreGState()

    // The bubble: a card with a tail at the bottom left.
    let card = NSRect(x: 212, y: 262, width: 600, height: 520)
    let bubble = NSBezierPath(roundedRect: card, xRadius: 72, yRadius: 72)
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: 268, y: 300))
    tail.curve(to: NSPoint(x: 226, y: 182), controlPoint1: NSPoint(x: 268, y: 240), controlPoint2: NSPoint(x: 252, y: 204))
    tail.curve(to: NSPoint(x: 392, y: 268), controlPoint1: NSPoint(x: 300, y: 196), controlPoint2: NSPoint(x: 360, y: 230))
    tail.close()
    bubble.append(tail)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 22, color: NSColor.black.withAlphaComponent(0.22).cgColor)
    rgb(0xFBFBFD).setFill()
    bubble.fill()
    ctx.restoreGState()

    // Header band across the top of the card.
    ctx.saveGState()
    NSBezierPath(roundedRect: card, xRadius: 72, yRadius: 72).addClip()
    rgb(0xEE5A44).setFill()
    NSRect(x: card.minX, y: card.maxY - 132, width: card.width, height: 132).fill()
    ctx.restoreGState()
    // Two binding rings.
    for x in [card.minX + 170, card.maxX - 170] {
        rgb(0xFBFBFD).setFill()
        NSBezierPath(roundedRect: NSRect(x: x - 16, y: card.maxY - 60, width: 32, height: 86), xRadius: 16, yRadius: 16).fill()
    }

    // Day grid: 4 × 2, one day checked.
    let cell: CGFloat = 96, gap: CGFloat = 32
    let gridW = cell * 4 + gap * 3
    let x0 = card.midX - gridW / 2
    let rowsY: [CGFloat] = [card.maxY - 132 - 52 - cell, card.maxY - 132 - 52 - cell * 2 - gap]
    for (r, y) in rowsY.enumerated() {
        for c in 0..<4 {
            let rect = NSRect(x: x0 + CGFloat(c) * (cell + gap), y: y, width: cell, height: cell)
            let path = NSBezierPath(roundedRect: rect, xRadius: 22, yRadius: 22)
            if r == 0 && c == 2 {
                rgb(0x2F6FDB).setFill()
                path.fill()
                let check = NSBezierPath()
                check.move(to: NSPoint(x: rect.minX + 25, y: rect.midY + 2))
                check.line(to: NSPoint(x: rect.minX + 42, y: rect.minY + 28))
                check.line(to: NSPoint(x: rect.maxX - 22, y: rect.maxY - 26))
                check.lineWidth = 13
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                NSColor.white.setStroke()
                check.stroke()
            } else {
                rgb(0xDCE1EA).setFill()
                path.fill()
            }
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let work = FileManager.default.temporaryDirectory.appendingPathComponent("InviteToCal-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try draw(size: base * scale).representation(using: .png, properties: [:])!.write(to: work.appendingPathComponent(name))
    }
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", work.path, "-o", out.path]
try p.run()
p.waitUntilExit()
try? draw(size: 1024).representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("docs/icon.png"))
try FileManager.default.removeItem(at: work)
print(p.terminationStatus == 0 ? "Wrote \(out.path)" : "iconutil failed")
