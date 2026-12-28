// Draws the app icon (iconset) and the alternative icons offered in Settings.
//   make_icon.swift <iconset folder> <icons folder>
import Cocoa

func rgb(_ hex: Int) -> NSColor {
    NSColor(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
/// Square speech bubble; coordinates are fractions of the icon size.
func bubble(_ s: CGFloat, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, tailX: CGFloat, tip: CGFloat) {
    NSBezierPath(roundedRect: NSRect(x: s*x, y: s*y, width: s*w, height: s*h), xRadius: s*0.05, yRadius: s*0.05).fill()
    let t = NSBezierPath()
    t.move(to: NSPoint(x: s*tailX, y: s*(y+0.02))); t.line(to: NSPoint(x: s*tip, y: s*(y-0.09)))
    t.line(to: NSPoint(x: s*(tailX+0.12), y: s*(y+0.02))); t.close(); t.fill()
}
func twoBubbles(_ s: CGFloat, back: Int, front: Int, lines: Int) {
    rgb(back).setFill(); bubble(s, 0.20, 0.50, 0.42, 0.28, tailX: 0.27, tip: 0.27)
    rgb(front).setFill(); bubble(s, 0.38, 0.31, 0.42, 0.28, tailX: 0.60, tip: 0.72)
    rgb(lines).setFill()
    NSBezierPath(rect: NSRect(x: s*0.45, y: s*0.49, width: s*0.28, height: s*0.035)).fill()
    NSBezierPath(rect: NSRect(x: s*0.45, y: s*0.40, width: s*0.18, height: s*0.035)).fill()
}
func draw(_ id: String, _ s: CGFloat) {
    let backgrounds = ["sun": 0xFABD2E, "night": 0x1B2430, "smile": 0xE2513B, "mint": 0xBFE5D2, "letter": 0xF6EBD6, "xmas": 0x1F5F4C]
    rgb(backgrounds[id]!).setFill()
    NSBezierPath(roundedRect: NSRect(x: s*0.1, y: s*0.1, width: s*0.8, height: s*0.8), xRadius: s*0.18, yRadius: s*0.18).fill()
    switch id {
    case "sun": twoBubbles(s, back: 0x214D4A, front: 0xFFFFFF, lines: 0x214D4A)
    case "night": twoBubbles(s, back: 0xFABD2E, front: 0xF6EBD6, lines: 0x1B2430)
    case "mint": twoBubbles(s, back: 0xE2513B, front: 0x214D4A, lines: 0xBFE5D2)
    case "smile":
        rgb(0xFFF4DF).setFill(); bubble(s, 0.24, 0.34, 0.52, 0.42, tailX: 0.32, tip: 0.30)
        rgb(0x1B2430).setFill()
        for x in [0.38, 0.56] { NSBezierPath(ovalIn: NSRect(x: s*x, y: s*0.57, width: s*0.06, height: s*0.09)).fill() }
        let m = NSBezierPath()
        m.appendArc(withCenter: NSPoint(x: s*0.5, y: s*0.53), radius: s*0.11, startAngle: 200, endAngle: 340)
        m.lineWidth = s*0.035; m.lineCapStyle = .round; rgb(0x1B2430).setStroke(); m.stroke()
    case "xmas":
        rgb(0xFFFFFF).setFill()
        for (x, y, r) in [(0.20, 0.70, 0.022), (0.81, 0.50, 0.024), (0.18, 0.44, 0.016), (0.80, 0.24, 0.018), (0.54, 0.19, 0.018), (0.20, 0.22, 0.022)] {
            NSBezierPath(ovalIn: NSRect(x: s*(x-r), y: s*(y-r), width: s*2*r, height: s*2*r)).fill()
        }
        rgb(0xFFF4DF).setFill(); bubble(s, 0.25, 0.30, 0.50, 0.36, tailX: 0.33, tip: 0.31)
        rgb(0x1B2430).setFill()
        for x in [0.38, 0.56] { NSBezierPath(ovalIn: NSRect(x: s*x, y: s*0.47, width: s*0.06, height: s*0.08)).fill() }
        let m = NSBezierPath()
        m.appendArc(withCenter: NSPoint(x: s*0.5, y: s*0.45), radius: s*0.10, startAngle: 200, endAngle: 340)
        m.lineWidth = s*0.032; m.lineCapStyle = .round; rgb(0x1B2430).setStroke(); m.stroke()
        let hat = NSBezierPath()   // Santa hat, its tip hanging to the right
        hat.move(to: NSPoint(x: s*0.30, y: s*0.64))
        hat.curve(to: NSPoint(x: s*0.74, y: s*0.74), controlPoint1: NSPoint(x: s*0.36, y: s*0.90), controlPoint2: NSPoint(x: s*0.62, y: s*0.90))
        hat.curve(to: NSPoint(x: s*0.68, y: s*0.64), controlPoint1: NSPoint(x: s*0.70, y: s*0.76), controlPoint2: NSPoint(x: s*0.67, y: s*0.72))
        hat.close(); rgb(0xE2513B).setFill(); hat.fill()
        rgb(0xFFFFFF).setFill()
        NSBezierPath(roundedRect: NSRect(x: s*0.25, y: s*0.60, width: s*0.48, height: s*0.085), xRadius: s*0.042, yRadius: s*0.042).fill()
        NSBezierPath(ovalIn: NSRect(x: s*0.70, y: s*0.68, width: s*0.10, height: s*0.10)).fill()
    default:
        rgb(0x214D4A).setFill(); bubble(s, 0.24, 0.32, 0.52, 0.46, tailX: 0.56, tip: 0.70)
        let d = NSBezierPath()   // letter D with a hole
        d.move(to: NSPoint(x: s*0.38, y: s*0.41)); d.line(to: NSPoint(x: s*0.38, y: s*0.69)); d.line(to: NSPoint(x: s*0.49, y: s*0.69))
        d.appendArc(withCenter: NSPoint(x: s*0.49, y: s*0.55), radius: s*0.14, startAngle: 90, endAngle: -90, clockwise: true); d.close()
        d.move(to: NSPoint(x: s*0.45, y: s*0.475)); d.line(to: NSPoint(x: s*0.45, y: s*0.625)); d.line(to: NSPoint(x: s*0.49, y: s*0.625))
        d.appendArc(withCenter: NSPoint(x: s*0.49, y: s*0.55), radius: s*0.075, startAngle: 90, endAngle: -90, clockwise: true); d.close()
        d.windingRule = .evenOdd; rgb(0xFABD2E).setFill(); d.fill()
    }
}
func save(_ id: String, _ px: Int, _ path: String) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(id, CGFloat(px))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
for (name, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    save("sun", px, "\(CommandLine.arguments[1])/icon_\(name).png")
}
for id in ["sun", "night", "smile", "mint", "letter", "xmas"] { save(id, 512, "\(CommandLine.arguments[2])/\(id).png") }
