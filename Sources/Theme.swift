// Colour themes: tint the title bar, the lock screen and Facebook's own buttons and links.
import Cocoa

struct Theme {
    let id: String, name: String
    let light: Int, dark: Int          // window colour in light and dark mode; pale and deep, so that the title stays readable
    let accent: Int                    // buttons and links; dark enough for white text

    /// Leaves everything as macOS and Facebook draw it.
    static let plain = Theme(id: "", name: "Egyszerű", light: 0, dark: 0, accent: 0)
    static let christmas = Theme(id: "xmas", name: "Karácsonyi zöld", light: 0xB5DDBB, dark: 0x14472A, accent: 0x146B3A)
    /// The themes to pick from, after the default one.
    static let all = [
        plain, christmas,
        Theme(id: "pink", name: "Rózsaszín", light: 0xFBD3E1, dark: 0x5A2A3D, accent: 0xC2366B),
        Theme(id: "peach", name: "Barack", light: 0xFFDCC2, dark: 0x5C3A22, accent: 0xB85414),
        Theme(id: "yellow", name: "Napsugár", light: 0xFFEBA8, dark: 0x54461A, accent: 0x8A6A00),
        Theme(id: "blue", name: "Tengerkék", light: 0xC4E3F7, dark: 0x1D4159, accent: 0x16729E),
        Theme(id: "purple", name: "Levendula", light: 0xE0D5F7, dark: 0x40315F, accent: 0x7549BD),
    ]
    /// Without a picked theme: Christmas green in the season of the snow and the Christmas icon, plain otherwise.
    static func automatic(on date: Date = Date()) -> Theme { Festive.inSeason(date) ? christmas : plain }
    static var current: Theme { all.first { $0.id == Prefs.theme } ?? automatic() }

    static func color(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    var windowColor: NSColor {
        if id.isEmpty { return .windowBackgroundColor }
        let (l, d) = (Self.color(light), Self.color(dark))
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? d : l }
    }
    /// Facebook's pages take these colours from CSS variables. Chats with a theme of their own keep it.
    var script: String {
        // Set on every element, because parts of the page define these variables again. In dark mode links need the pale colour.
        let c = String(format: "#%06X", accent), pale = String(format: "#%06X", light)
        let css = id.isEmpty ? "" : "*{--accent:\(c) !important;--primary-button-background:\(c) !important;--blue-link:\(c) !important}"
            + ".__fb-dark-mode,.__fb-dark-mode *{--accent:\(pale) !important;--blue-link:\(pale) !important}"
        return """
        (function() {
          var s = document.getElementById('dumcsi-theme');
          if (!s) { s = document.createElement('style'); s.id = 'dumcsi-theme'; (document.head || document.documentElement).appendChild(s); }
          s.textContent = '\(css)';
        })(); undefined
        """
    }
    var swatch: NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: false) { r in
            (id.isEmpty ? .windowBackgroundColor : Self.color(accent)).setFill()
            let p = NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1))
            p.fill()
            NSColor.separatorColor.setStroke()
            p.stroke()
            return true
        }
    }
}
