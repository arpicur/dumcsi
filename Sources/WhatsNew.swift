// "What's new" window: shown once after an update, and from the Dumcsi menu.
// The text is release_notes/<language>.txt, copied into the app by build.sh.
import Cocoa

final class WhatsNewWindow: NSObject {
    private var window: NSWindow?

    /// True on the first launch of a newer build. A fresh install has nothing to compare with, so it stays quiet.
    static func updatedSinceLastLaunch() -> Bool {
        let d = UserDefaults.standard
        let build = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
        let last = d.integer(forKey: "lastBuild")
        // Versions before 1.3 did not store lastBuild, but they did store the window position
        let usedBefore = last > 0 || d.object(forKey: "NSWindow Frame MainWindow") != nil
        d.set(build, forKey: "lastBuild")
        return usedBefore && build > last
    }

    func show() {
        if window == nil { window = build() }
        window?.level = Prefs.alwaysOnTop ? .floating : .normal
        window?.makeKeyAndOrderFront(nil)
    }

    func build() -> NSWindow {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let text = Bundle.main.url(forResource: "WhatsNew", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let title = NSTextField(labelWithString: String(format: L("Újdonságok a Dumcsi %@ verzióban"), version))
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        let body = NSTextField(wrappingLabelWithString: text.trimmingCharacters(in: .whitespacesAndNewlines))
        body.isSelectable = false
        body.preferredMaxLayoutWidth = 420
        let ok = NSButton(title: L("Rendben"), target: self, action: #selector(done))
        ok.keyEquivalent = "\r"
        let stack = NSStackView(views: [title, body, ok])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 22, right: 24)
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = L("Újdonságok")
        w.contentView = stack
        w.setContentSize(stack.fittingSize)
        w.center()
        return w
    }
    @objc private func done() { window?.orderOut(nil) }
}
