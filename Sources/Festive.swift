// Festive looks: the Christmas icon, and snow, confetti or Easter eggs falling over the chat on their own days only.
import Cocoa

enum Festive {
    static func inSeason(_ date: Date = Date()) -> Bool {
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        return c.month == 12 || (c.month == 1 && c.day! <= 6)
    }
    static var showIcon: Bool { inSeason() && Prefs.festiveIcon }
    /// Which effect belongs to this day, switched on or not.
    static func seasonal(on date: Date) -> Effect? {
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day], from: date)
        if (c.month == 12 && c.day == 31) || (c.month == 1 && c.day == 1) { return .confetti }
        if inSeason(date) { return .snow }
        // Good Friday to Easter Monday
        let days = cal.dateComponents([.day], from: easter(c.year!), to: cal.startOfDay(for: date)).day!
        return (-2...1).contains(days) ? .eggs : nil
    }
    static var seasonal: Effect? { seasonal(on: Date()) }
    static var effect: Effect? {
        guard let e = seasonal, e.enabled, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              !ProcessInfo.processInfo.isLowPowerModeEnabled else { return nil }
        return e
    }
    /// Western Easter Sunday (anonymous Gregorian algorithm)
    static func easter(_ y: Int) -> Date {
        let a = y % 19, b = y / 100, c = y % 100
        let h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
        let l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let n = h + l - 7 * m + 114
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: n / 31, day: n % 31 + 1))!
    }
}

enum Effect: String, CaseIterable {
    case snow, confetti, eggs           // also the names of the preferences
    var name: String {
        switch self {
        case .snow: return "Hóesés"
        case .confetti: return "Szilveszteri konfetti"
        case .eggs: return "Húsvéti tojások"
        }
    }
    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: rawValue) as? Bool ?? true }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue) }
    }
    fileprivate var cells: [CAEmitterCell] {
        switch self {
        case .snow: return [cell(5, 28), cell(8, 42), cell(11, 58)]
        case .confetti: return [0xE8B923, 0xD64570, 0x2F8FD0, 0x3BA55D, 0x8E5BD0].enumerated().map { cell(9, 60 + CGFloat($0.offset) * 5, color: $0.element) }
        case .eggs: return [0xF7A8C4, 0x8CCBF0, 0xF6D365, 0xA5DBA0].enumerated().map { cell(14, 34 + CGFloat($0.offset) * 5, color: $0.element) }
        }
    }
    private func cell(_ size: CGFloat, _ speed: CGFloat, color: Int = 0xFFFFFF) -> CAEmitterCell {
        let c = CAEmitterCell()
        c.name = "c\(Int(speed))"
        c.contents = image(size, color)
        c.contentsScale = 2
        c.birthRate = 1
        c.lifetime = 30
        c.velocity = speed
        c.velocityRange = speed * 0.3
        c.emissionLongitude = 0              // from a line emitter this is straight down on macOS
        c.emissionRange = .pi / 10
        c.xAcceleration = 0.6
        if self == .snow { c.alphaRange = 0.3 }
        if self == .confetti { c.spinRange = 4; c.emissionRange = .pi / 6 }
        if self == .eggs { c.spinRange = 0.8 }
        return c
    }
    var density: CGFloat { self == .snow ? 1 : self == .confetti ? 0.9 : 0.35 }
    /// With a soft darker edge, so that it shows on Facebook's white page too.
    private func image(_ size: CGFloat, _ color: Int) -> CGImage? {
        let px = Int(size * 2) + 8
        guard let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let r = CGRect(x: 4, y: 4, width: size * 2, height: size * 2)
        if self == .confetti {
            c.setFillColor(Theme.color(color).cgColor)
            c.fill(r.insetBy(dx: 0, dy: size * 0.5))
            return c.makeImage()
        }
        c.setShadow(offset: .zero, blur: 4, color: CGColor(red: 0.25, green: 0.45, blue: 0.75, alpha: self == .snow ? 0.9 : 0.5))
        c.setFillColor(Theme.color(color).withAlphaComponent(0.95).cgColor)
        if self == .snow { c.fillEllipse(in: r); return c.makeImage() }
        // Egg: narrower at the top, with a white stripe
        let w = r.width * 0.38, egg = CGMutablePath()
        egg.move(to: CGPoint(x: r.midX, y: r.maxY))
        egg.addCurve(to: CGPoint(x: r.midX, y: r.minY), control1: CGPoint(x: r.midX + w * 0.9, y: r.maxY), control2: CGPoint(x: r.midX + w * 1.5, y: r.minY))
        egg.addCurve(to: CGPoint(x: r.midX, y: r.maxY), control1: CGPoint(x: r.midX - w * 1.5, y: r.minY), control2: CGPoint(x: r.midX - w * 0.9, y: r.maxY))
        c.addPath(egg)
        c.fillPath()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.addPath(egg)
        c.clip()
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.85))
        c.fill(CGRect(x: r.minX, y: r.midY - size * 0.25, width: r.width, height: size * 0.3))
        return c.makeImage()
    }
}

/// The effect over the chat. Clicks, scrolling and drags go through it to the page below.
final class EffectView: NSView {
    private let emitter = CAEmitterLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        emitter.emitterShape = .line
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
            // About the same density in every window size, and the pieces live just long enough to reach the bottom
            emitter.setValue(Float(bounds.width / 900 * (current?.density ?? 1)), forKeyPath: "emitterCells.\(cell.name!).birthRate")
            emitter.setValue(Float((bounds.height + 40) / cell.velocity * 1.4), forKeyPath: "emitterCells.\(cell.name!).lifetime")
        }
        CATransaction.commit()
    }

    private(set) var current: Effect?
    func set(_ effect: Effect?) {
        isHidden = effect == nil
        guard effect != current else { return }
        current = effect
        emitter.removeFromSuperlayer()
        guard let effect = effect else { return }
        emitter.emitterCells = effect.cells
        emitter.beginTime = CACurrentMediaTime()
        layer?.addSublayer(emitter)
        needsLayout = true
    }
}
