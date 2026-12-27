import Cocoa
let out = CommandLine.arguments[1]
for (name, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1
    let bg = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: s - 2*inset, height: s - 2*inset), xRadius: s*0.18, yRadius: s*0.18)
    NSColor(red: 0.98, green: 0.74, blue: 0.18, alpha: 1).setFill(); bg.fill()
    // two overlapping square speech bubbles
    func bubble(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, tailX: CGFloat, tip: CGFloat) {
        NSBezierPath(roundedRect: NSRect(x: s*x, y: s*y, width: s*w, height: s*h), xRadius: s*0.05, yRadius: s*0.05).fill()
        let t = NSBezierPath()
        t.move(to: NSPoint(x: s*tailX, y: s*(y+0.02))); t.line(to: NSPoint(x: s*tip, y: s*(y-0.09)))
        t.line(to: NSPoint(x: s*(tailX+0.12), y: s*(y+0.02))); t.close(); t.fill()
    }
    NSColor(red: 0.13, green: 0.30, blue: 0.29, alpha: 1).setFill()
    bubble(0.20, 0.50, 0.42, 0.28, tailX: 0.27, tip: 0.27)
    NSColor.white.setFill()
    bubble(0.38, 0.31, 0.42, 0.28, tailX: 0.60, tip: 0.72)
    NSColor(red: 0.13, green: 0.30, blue: 0.29, alpha: 1).setFill()
    for y in [0.49, 0.40] { NSBezierPath(rect: NSRect(x: s*0.45, y: s*y, width: s*(y > 0.45 ? 0.28 : 0.18), height: s*0.035)).fill() }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
