// Christmas look: the Christmas icon and snowfall, only between 1 December and 6 January.
import Cocoa

enum Festive {
    static func inSeason(_ date: Date = Date()) -> Bool {
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        return c.month == 12 || (c.month == 1 && c.day! <= 6)
    }
    static var showIcon: Bool { inSeason() && Prefs.festiveIcon }
    static var showSnow: Bool {
        inSeason() && Prefs.snow && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}

/// Snow over the chat. Clicks, scrolling and drags go through it to the page below.
final class SnowView: NSView {
    private let emitter = CAEmitterLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        emitter.emitterShape = .line
        emitter.emitterCells = [Self.flake(size: 5, speed: 28), Self.flake(size: 8, speed: 42), Self.flake(size: 11, speed: 58)]
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emitter.frame = bounds
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 12)
        emitter.emitterSize = CGSize(width: bounds.width, height: 1)
        for cell in emitter.emitterCells ?? [] {
            // About the same density in every window size, and flakes live just long enough to reach the bottom
            emitter.setValue(Float(bounds.width / 900), forKeyPath: "emitterCells.\(cell.name!).birthRate")
            emitter.setValue(Float((bounds.height + 40) / cell.velocity * 1.4), forKeyPath: "emitterCells.\(cell.name!).lifetime")
        }
        CATransaction.commit()
    }

    var snowing: Bool { emitter.superlayer != nil }
    func set(_ on: Bool) {
        isHidden = !on
        guard on != snowing else { return }
        if on {
            emitter.beginTime = CACurrentMediaTime()
            layer?.addSublayer(emitter)
            needsLayout = true
        } else {
            emitter.removeFromSuperlayer()
        }
    }

    private static func flake(size: CGFloat, speed: CGFloat) -> CAEmitterCell {
        let c = CAEmitterCell()
        c.name = "flake\(Int(size))"
        c.contents = image(size)
        c.contentsScale = 2
        c.birthRate = 1
        c.lifetime = 30
        c.velocity = speed
        c.velocityRange = speed * 0.3
        c.emissionLongitude = 0              // from a line emitter this is straight down on macOS
        c.emissionRange = .pi / 10
        c.xAcceleration = 0.6
        c.alphaRange = 0.3
        return c
    }
    /// White with a soft blue edge, so that it shows on Facebook's white page too.
    private static func image(_ size: CGFloat) -> CGImage? {
        let px = Int(size * 2) + 8
        guard let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setShadow(offset: .zero, blur: 4, color: CGColor(red: 0.25, green: 0.45, blue: 0.75, alpha: 0.9))
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
        c.fillEllipse(in: CGRect(x: 4, y: 4, width: size * 2, height: size * 2))
        return c.makeImage()
    }
}
