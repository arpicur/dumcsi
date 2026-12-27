// User preferences, the Settings window and the menu bar icon.
import Cocoa
import ServiceManagement

/// Interface text. Keys are the Hungarian texts; translations are in Resources/<language>.lproj.
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

enum Prefs {
    private static let d = UserDefaults.standard
    static var hideNotificationContent: Bool {
        get { d.bool(forKey: "hideNotificationContent") }
        set { d.set(newValue, forKey: "hideNotificationContent") }
    }
    static var menuBarIcon: Bool {
        get { d.object(forKey: "menuBarIcon") as? Bool ?? true }
        set { d.set(newValue, forKey: "menuBarIcon") }
    }
    static var icon: String {
        get { d.string(forKey: "icon") ?? icons[0].id }
        set { d.set(newValue, forKey: "icon") }
    }
    /// id = file name in Resources/icons (drawn by make_icon.swift); the first one is the app's own icon.
    static let icons: [(id: String, name: String)] = [
        ("sun", "Napsárga"), ("night", "Éjszakai"), ("smile", "Mosolygós"), ("mint", "Menta"), ("letter", "D betű"),
    ]
    static func image(_ id: String) -> NSImage? {
        Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "icons").flatMap { NSImage(contentsOf: $0) }
    }
    /// Changes the Dock icon while the app runs. The app file is left alone: changing it would break its signature.
    static func applyIcon() {
        NSApp.applicationIconImage = icon == icons[0].id ? nil : image(icon)
    }
}

final class MenuBarIcon: NSObject {
    private var item: NSStatusItem?
    private var unread = ""
    private let open: () -> Void
    init(open: @escaping () -> Void) { self.open = open }

    func apply() {
        if !Prefs.menuBarIcon {
            if let i = item { NSStatusBar.system.removeStatusItem(i) }
            item = nil
            return
        }
        if item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            let img = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Dumcsi")
            img?.isTemplate = true
            i.button?.image = img
            i.button?.imagePosition = .imageLeading
            i.button?.toolTip = "Dumcsi"
            i.button?.target = self
            i.button?.action = #selector(clicked)
            item = i
        }
        item?.button?.title = unread
    }
    func setUnread(_ count: String) { unread = count; item?.button?.title = count }
    @objc private func clicked() { open() }
}

final class SettingsWindow: NSObject {
    private var window: NSWindow?
    private var iconButtons: [NSButton] = []
    private let loginBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let onChange: () -> Void
    init(onChange: @escaping () -> Void) { self.onChange = onChange }

    func show() {
        if window == nil { window = build() }
        refreshLogin()
        window?.makeKeyAndOrderFront(nil)
    }

    func build() -> NSWindow {
        let iconRow = NSStackView()
        iconRow.spacing = 10
        for (n, icon) in Prefs.icons.enumerated() {
            let b = NSButton(title: L(icon.name), target: self, action: #selector(pickIcon(_:)))
            let img = Prefs.image(icon.id)
            img?.size = NSSize(width: 64, height: 64)
            b.image = img
            b.imagePosition = .imageAbove
            b.setButtonType(.onOff)
            b.bezelStyle = .regularSquare
            b.tag = n
            b.wantsLayer = true
            b.layer?.cornerRadius = 8
            b.widthAnchor.constraint(equalToConstant: 92).isActive = true
            b.heightAnchor.constraint(equalToConstant: 94).isActive = true
            iconButtons.append(b)
            iconRow.addArrangedSubview(b)
        }
        markIcon()
        let hide = NSButton(checkboxWithTitle: L("Üzenet tartalmának elrejtése az értesítésekben"), target: self, action: #selector(toggleHide(_:)))
        hide.state = Prefs.hideNotificationContent ? .on : .off
        let bar = NSButton(checkboxWithTitle: L("Ikon a felső menüsorban"), target: self, action: #selector(toggleBar(_:)))
        bar.state = Prefs.menuBarIcon ? .on : .off
        loginBox.title = L("Indulás bejelentkezéskor")
        loginBox.target = self
        loginBox.action = #selector(toggleLogin(_:))

        let stack = NSStackView(views: [heading("Ikon"), iconRow, note("A választott ikon a Dockban látszik, amíg a Dumcsi fut."),
                                        heading("Értesítések"), hide, note("Csak annyit mutat, hogy új üzenet érkezett, a nevet és a szöveget nem."),
                                        heading("Működés"), loginBox, bar])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(22, after: stack.arrangedSubviews[2])
        stack.setCustomSpacing(22, after: stack.arrangedSubviews[5])
        iconRow.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -24).isActive = true
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 24, right: 24)

        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = L("Beállítások")
        w.contentView = stack
        w.setContentSize(stack.fittingSize)
        w.center()
        return w
    }

    private func heading(_ key: String) -> NSTextField {
        let t = NSTextField(labelWithString: L(key))
        t.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        return t
    }
    private func note(_ key: String) -> NSTextField {
        let t = NSTextField(labelWithString: L(key))
        t.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        t.textColor = .secondaryLabelColor
        return t
    }

    @objc private func pickIcon(_ sender: NSButton) {
        Prefs.icon = Prefs.icons[sender.tag].id
        markIcon()
        Prefs.applyIcon()
    }
    private func markIcon() {
        for b in iconButtons {
            let on = Prefs.icons[b.tag].id == Prefs.icon
            b.state = on ? .on : .off
            b.layer?.borderWidth = on ? 3 : 0
            b.layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
    }
    @objc private func toggleHide(_ sender: NSButton) { Prefs.hideNotificationContent = sender.state == .on }
    @objc private func toggleBar(_ sender: NSButton) { Prefs.menuBarIcon = sender.state == .on; onChange() }

    private func refreshLogin() { loginBox.state = SMAppService.mainApp.status == .enabled ? .on : .off }
    @objc private func toggleLogin(_ sender: NSButton) {
        let wanted = sender.state == .on
        var problem: String?
        do {
            if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { problem = error.localizedDescription }
        let needsApproval = wanted && SMAppService.mainApp.status == .requiresApproval
        refreshLogin()
        guard needsApproval || problem != nil else { return }
        let a = NSAlert()
        a.messageText = L("Az automatikus indulást a Rendszerbeállításokban is engedélyezni kell.")
        a.informativeText = needsApproval ? "" : (problem ?? "")
        a.addButton(withTitle: L("Rendszerbeállítások megnyitása"))
        a.addButton(withTitle: L("Mégse"))
        if a.runModal() == .alertFirstButtonReturn { SMAppService.openSystemSettingsLoginItems() }
    }
}
