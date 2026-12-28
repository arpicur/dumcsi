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
    static var quietUntil: Date? {
        get { d.object(forKey: "quietUntil") as? Date }
        set { d.set(newValue, forKey: "quietUntil") }
    }
    static var isQuiet: Bool { quietUntil.map { $0 > Date() } ?? false }
    static func nextMorning(after date: Date) -> Date {
        Calendar.current.nextDate(after: date, matching: DateComponents(hour: 8, minute: 0), matchingPolicy: .nextTime) ?? date.addingTimeInterval(8 * 3600)
    }
    static var alwaysOnTop: Bool {
        get { d.bool(forKey: "alwaysOnTop") }
        set { d.set(newValue, forKey: "alwaysOnTop") }
    }
    static var zoom: Double {
        get { d.object(forKey: "zoom") as? Double ?? 1 }
        set { d.set(min(2, max(0.5, (newValue * 10).rounded() / 10)), forKey: "zoom") }
    }
    /// id from HotKey.choices, or "" for none
    static var hotKey: String {
        get { d.string(forKey: "hotKey") ?? HotKey.choices[0].id }
        set { d.set(newValue, forKey: "hotKey") }
    }
    /// Works only in the season, see Festive
    static var festiveIcon: Bool {
        get { d.object(forKey: "festiveIcon") as? Bool ?? true }
        set { d.set(newValue, forKey: "festiveIcon") }
    }
    /// nil = the default theme, which follows the season
    static var theme: String? {
        get { d.string(forKey: "theme") }
        set { d.set(newValue, forKey: "theme") }
    }
    static var lock: Bool {
        get { d.bool(forKey: "lock") }
        set { d.set(newValue, forKey: "lock") }
    }
    static var lockMinutes: Int {
        get { max(1, d.object(forKey: "lockMinutes") as? Int ?? 5) }
        set { d.set(newValue, forKey: "lockMinutes") }
    }
    static var secondAccount: Bool {
        get { d.bool(forKey: "secondAccount") && ChatWindow.secondAccountSupported }
        set { d.set(newValue, forKey: "secondAccount") }
    }
    static var secondWindowOpen: Bool {
        get { d.bool(forKey: "secondWindowOpen") }
        set { d.set(newValue, forKey: "secondWindowOpen") }
    }
    static func accountName(_ n: Int) -> String {
        let name = d.string(forKey: "accountName\(n)") ?? ""
        return name.isEmpty ? String(format: L("%d. fiók"), n + 1) : name
    }
    static func setAccountName(_ n: Int, _ name: String) { d.set(name.trimmingCharacters(in: .whitespaces), forKey: "accountName\(n)") }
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
        NSApp.applicationIconImage = Festive.showIcon ? image("xmas") : icon == icons[0].id ? nil : image(icon)
    }
}

/// Left click opens the chat, right click opens a menu.
final class MenuBarIcon: NSObject {
    private var item: NSStatusItem?
    private var unread = ""
    private let open: () -> Void
    private let menu: () -> NSMenu
    init(open: @escaping () -> Void, menu: @escaping () -> NSMenu) { self.open = open; self.menu = menu }

    func apply() {
        if !Prefs.menuBarIcon {
            if let i = item { NSStatusBar.system.removeStatusItem(i) }
            item = nil
            return
        }
        if item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            i.button?.imagePosition = .imageLeading
            i.button?.toolTip = "Dumcsi"
            i.button?.target = self
            i.button?.action = #selector(clicked)
            i.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            item = i
        }
        let img = NSImage(systemSymbolName: Prefs.isQuiet ? "moon.zzz" : "text.bubble", accessibilityDescription: "Dumcsi")
        img?.isTemplate = true
        item?.button?.image = img
        item?.button?.title = unread
    }
    func setUnread(_ count: String) { unread = count; item?.button?.title = count }
    @objc private func clicked() {
        let e = NSApp.currentEvent
        guard e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true else { return open() }
        item?.menu = menu()                  // only for this click, so that a left click still opens the chat
        item?.button?.performClick(nil)
        item?.menu = nil
    }
}

final class SettingsWindow: NSObject, NSTextFieldDelegate {
    private var window: NSWindow?
    private(set) var tabs = NSTabView()
    private var iconButtons: [NSButton] = []
    private unowned let app: AppDelegate
    init(app: AppDelegate) { self.app = app }

    private let zoomLabel = NSTextField(labelWithString: "")
    private let onTopBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let xmasBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let effectBoxes = Effect.allCases.map { _ in NSButton(checkboxWithTitle: "", target: nil, action: nil) }
    private let quietLabel = NSTextField(labelWithString: "")
    private let quietOffButton = NSButton(title: "", target: nil, action: nil)
    private let loginBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let lockBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let lockTime = NSPopUpButton()
    private let secondBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private var nameFields: [NSTextField] = []
    private static let lockChoices = [1, 5, 15, 60]

    func show() {
        if window == nil { window = build() }
        refresh()
        applyLevel()
        window?.makeKeyAndOrderFront(nil)
    }
    func close() { window?.orderOut(nil) }
    func applyLevel() { window?.level = Prefs.alwaysOnTop ? .floating : .normal }

    /// Puts the current values into the controls (menus can change them too).
    func refresh() {
        guard window != nil else { return }
        zoomLabel.stringValue = "\(Int((Prefs.zoom * 100).rounded()))%"
        onTopBox.state = Prefs.alwaysOnTop ? .on : .off
        xmasBox.state = Prefs.festiveIcon ? .on : .off
        for (b, e) in zip(effectBoxes, Effect.allCases) { b.state = e.enabled ? .on : .off }
        loginBox.state = SMAppService.mainApp.status == .enabled ? .on : .off
        lockBox.state = Prefs.lock ? .on : .off
        lockTime.isEnabled = Prefs.lock
        secondBox.state = Prefs.secondAccount ? .on : .off
        nameFields.forEach { $0.isEnabled = Prefs.secondAccount }
        refreshQuiet()
    }
    func refreshQuiet() {
        guard window != nil else { return }
        let until = Prefs.isQuiet ? Prefs.quietUntil : nil
        quietLabel.stringValue = until.map { String(format: L("Bekapcsolva, vége: %@"), DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short)) }
            ?? L("Kikapcsolva")
        quietOffButton.isEnabled = until != nil
    }

    func build() -> NSWindow {
        tabs = NSTabView()
        addTab("Kinézet", [heading("Ikon"), iconRow(), note("A választott ikon a Dockban látszik, amíg a Dumcsi fut."),
                           heading("Téma"), themeMenu(), note("A címsor, a zárolt képernyő, a gombok és a linkek színe. Az alap téma december 1. és január 6. között karácsonyi zöld."),
                           heading("Ünnepek"), row([check(xmasBox, "Karácsonyi ikon", #selector(toggleXmas))] + effectBoxes),
                           note("Csak az ünnepek idején látszik: karácsonykor (december 1. – január 6.), szilveszterkor és újévkor, valamint húsvétkor."),
                           heading("Betűméret"), zoomRow(),
                           heading("Ablak"), check(onTopBox, "Mindig a többi ablak fölött marad", #selector(toggleOnTop))])
        for (n, e) in Effect.allCases.enumerated() { effectBoxes[n].tag = n; _ = check(effectBoxes[n], e.name, #selector(toggleEffect(_:))) }
        let hide = check(NSButton(checkboxWithTitle: "", target: nil, action: nil), "Üzenet tartalmának elrejtése az értesítésekben", #selector(toggleHide(_:)))
        hide.state = Prefs.hideNotificationContent ? .on : .off
        quietOffButton.title = L("Kikapcsolás")
        quietOffButton.target = app
        quietOffButton.action = #selector(AppDelegate.quietOff)
        addTab("Értesítések", [heading("Ne zavarj"), quietLabel,
                               row([button("Egy óráig", app, #selector(AppDelegate.quietHour)), button("Reggel 8-ig", app, #selector(AppDelegate.quietMorning)), quietOffButton]),
                               note("Addig nem jön értesítés, de az olvasatlanok száma látszik. A felső menüsor ikonján jobb gombbal is elérhető."),
                               heading("Tartalom"), hide, note("Csak annyit mutat, hogy új üzenet érkezett, a nevet és a szöveget nem.")])
        let bar = check(NSButton(checkboxWithTitle: "", target: nil, action: nil), "Ikon a felső menüsorban", #selector(toggleBar(_:)))
        bar.state = Prefs.menuBarIcon ? .on : .off
        let keys = NSPopUpButton()
        keys.addItems(withTitles: HotKey.choices.map { $0.label } + [L("Nincs")])
        keys.selectItem(at: HotKey.choices.firstIndex { $0.id == Prefs.hotKey } ?? HotKey.choices.count)
        keys.target = self
        keys.action = #selector(pickHotKey(_:))
        addTab("Működés", [heading("Indulás"), check(loginBox, "Indulás bejelentkezéskor", #selector(toggleLogin(_:))), bar,
                           heading("Gyorsbillentyű"), keys, note("Bármelyik programból előhozza vagy elrejti a Dumcsit.")])
        lockTime.addItems(withTitles: Self.lockChoices.map { String(format: L("%d perc után"), $0) })
        lockTime.selectItem(at: Self.lockChoices.firstIndex(of: Prefs.lockMinutes) ?? 1)
        lockTime.target = self
        lockTime.action = #selector(pickLockTime(_:))
        addTab("Zárolás", [heading("Zárolás"), check(lockBox, "Megnyitás csak Touch ID-val vagy a Mac jelszavával", #selector(toggleLock(_:))),
                           row([NSTextField(labelWithString: L("Zárolás, ha nem használod:")), lockTime]),
                           note("Induláskor és a képernyő zárolásakor is zárol. Zárolva az értesítések nem mutatnak nevet és szöveget."),
                           note("Az üzeneteket mások elől rejti el ezen a Macen, de nem titkosítja őket.")])
        let supported = ChatWindow.secondAccountSupported
        secondBox.isEnabled = supported
        nameFields = (0...1).map { n in
            let f = NSTextField(string: UserDefaults.standard.string(forKey: "accountName\(n)") ?? "")
            f.placeholderString = String(format: L("%d. fiók"), n + 1)
            f.tag = n
            f.delegate = self
            f.widthAnchor.constraint(equalToConstant: 200).isActive = true
            return f
        }
        addTab("Fiókok", [heading("Második fiók"), check(secondBox, "Második Facebook-fiók külön ablakban", #selector(toggleSecond(_:))),
                          note(supported ? "Mindkét fiók külön belépéssel fut, és mindkettőtől kapsz értesítést." : "A második fiókhoz macOS 14 vagy újabb kell."),
                          heading("Fiókok neve"), nameFields[0], nameFields[1]])

        let content = NSView()
        tabs.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(tabs)
        // As large as the largest tab
        let sizes = tabs.tabViewItems.map { $0.view!.fittingSize }
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            tabs.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            tabs.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            tabs.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            tabs.widthAnchor.constraint(equalToConstant: sizes.map { $0.width }.max()! + 32),
            tabs.heightAnchor.constraint(equalToConstant: sizes.map { $0.height }.max()! + 40),
        ])
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = L("Beállítások")
        w.contentView = content
        w.setContentSize(content.fittingSize)
        w.center()
        return w
    }

    // MARK: Building blocks

    private func addTab(_ key: String, _ views: [NSView]) {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        for (n, v) in views.enumerated().dropFirst() where v.identifier?.rawValue == "heading" { stack.setCustomSpacing(22, after: views[n - 1]) }
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 18, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let page = NSView()
        page.addSubview(stack)
        NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo: page.topAnchor), stack.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                                     stack.trailingAnchor.constraint(lessThanOrEqualTo: page.trailingAnchor), stack.bottomAnchor.constraint(lessThanOrEqualTo: page.bottomAnchor)])
        let item = NSTabViewItem(identifier: key)
        item.label = L(key)
        item.view = page
        tabs.addTabViewItem(item)
    }
    private func row(_ views: [NSView]) -> NSStackView {
        let r = NSStackView(views: views)
        r.spacing = 8
        return r
    }
    private func check(_ b: NSButton, _ key: String, _ action: Selector) -> NSButton {
        b.title = L(key); b.target = self; b.action = action
        return b
    }
    private func button(_ key: String, _ target: AnyObject, _ action: Selector) -> NSButton {
        NSButton(title: L(key), target: target, action: action)
    }
    private func zoomRow() -> NSView {
        let small = NSButton(title: "A−", target: app, action: #selector(AppDelegate.zoomOut))
        let large = NSButton(title: "A+", target: app, action: #selector(AppDelegate.zoomIn))
        small.setAccessibilityLabel(L("Kisebb szöveg"))
        large.setAccessibilityLabel(L("Nagyobb szöveg"))
        zoomLabel.alignment = .center
        zoomLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        return row([small, zoomLabel, large, button("Eredeti méret", app, #selector(AppDelegate.zoomReset))])
    }
    private func themeMenu() -> NSPopUpButton {
        let p = NSPopUpButton()
        for (name, t) in [("Alap", Theme.automatic())] + Theme.all.map({ ($0.name, $0) }) {
            p.addItem(withTitle: L(name))
            p.lastItem?.image = t.swatch
        }
        p.selectItem(at: Theme.all.firstIndex { $0.id == Prefs.theme }.map { $0 + 1 } ?? 0)
        p.target = self
        p.action = #selector(pickTheme(_:))
        return p
    }
    private func iconRow() -> NSView {
        iconButtons = []
        let r = NSStackView()
        r.spacing = 10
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
            r.addArrangedSubview(b)
        }
        markIcon()
        return r
    }
    private func heading(_ key: String) -> NSTextField {
        let t = NSTextField(labelWithString: L(key))
        t.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        t.identifier = NSUserInterfaceItemIdentifier("heading")
        return t
    }
    private func note(_ key: String) -> NSTextField {
        let t = NSTextField(wrappingLabelWithString: L(key))
        t.isSelectable = false
        t.preferredMaxLayoutWidth = 480
        t.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        t.textColor = .secondaryLabelColor
        return t
    }

    // MARK: Actions

    @objc private func pickIcon(_ sender: NSButton) {
        Prefs.icon = Prefs.icons[sender.tag].id
        if Festive.showIcon { Prefs.festiveIcon = false; refresh() }     // the picked icon should show at once
        markIcon()
        Prefs.applyIcon()
    }
    @objc private func toggleXmas() { Prefs.festiveIcon = xmasBox.state == .on; Prefs.applyIcon() }
    @objc private func toggleEffect(_ sender: NSButton) { app.setEffect(Effect.allCases[sender.tag], sender.state == .on) }
    @objc private func pickTheme(_ sender: NSPopUpButton) { app.setTheme(sender.indexOfSelectedItem == 0 ? nil : Theme.all[sender.indexOfSelectedItem - 1].id) }
    private func markIcon() {
        for b in iconButtons {
            let on = Prefs.icons[b.tag].id == Prefs.icon
            b.state = on ? .on : .off
            b.layer?.borderWidth = on ? 3 : 0
            b.layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
    }
    @objc private func toggleHide(_ sender: NSButton) { Prefs.hideNotificationContent = sender.state == .on }
    @objc private func toggleBar(_ sender: NSButton) { Prefs.menuBarIcon = sender.state == .on; app.menuBarIcon.apply() }
    @objc private func toggleOnTop() { app.toggleOnTop() }
    @objc private func pickHotKey(_ sender: NSPopUpButton) {
        let n = sender.indexOfSelectedItem
        Prefs.hotKey = n < HotKey.choices.count ? HotKey.choices[n].id : ""
        if !app.hotKey.apply() {
            let a = NSAlert()
            a.messageText = L("Ezt a gyorsbillentyűt már más használja. Válassz másikat.")
            a.runModal()
        }
    }
    @objc private func pickLockTime(_ sender: NSPopUpButton) { Prefs.lockMinutes = Self.lockChoices[sender.indexOfSelectedItem] }
    @objc private func toggleLock(_ sender: NSButton) {
        let wanted = sender.state == .on
        guard !wanted || Lock.available else {
            refresh()
            let a = NSAlert()
            a.messageText = L("A zároláshoz előbb állíts be jelszót a Mac-fiókodhoz.")
            a.runModal()
            return
        }
        app.lock.confirm(L(wanted ? "a zárolás bekapcsolása" : "a zárolás kikapcsolása")) { [weak self] ok in
            if ok { Prefs.lock = wanted; self?.app.prefsChanged() }
            self?.refresh()
        }
    }
    @objc private func toggleSecond(_ sender: NSButton) {
        if sender.state == .on { app.setSecondAccount(true); return refresh() }
        let a = NSAlert()
        a.messageText = L("Kikapcsolod a második fiókot?")
        a.informativeText = L("Ha megtartod a belépést, később jelszó nélkül visszakapcsolhatod.")
        a.addButton(withTitle: L("Belépés megtartása"))
        a.addButton(withTitle: L("Belépés törlése"))
        a.addButton(withTitle: L("Mégse"))
        let answer = a.runModal()
        if answer != .alertThirdButtonReturn { app.setSecondAccount(false, forgetLogin: answer == .alertSecondButtonReturn) }
        refresh()
    }
    func controlTextDidChange(_ n: Notification) {
        guard let f = n.object as? NSTextField else { return }
        Prefs.setAccountName(f.tag, f.stringValue)
        app.prefsChanged()
    }

    @objc private func toggleLogin(_ sender: NSButton) {
        let wanted = sender.state == .on
        var problem: String?
        do {
            if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { problem = error.localizedDescription }
        let needsApproval = wanted && SMAppService.mainApp.status == .requiresApproval
        refresh()
        guard needsApproval || problem != nil else { return }
        let a = NSAlert()
        a.messageText = L("Az automatikus indulást a Rendszerbeállításokban is engedélyezni kell.")
        a.informativeText = needsApproval ? "" : (problem ?? "")
        a.addButton(withTitle: L("Rendszerbeállítások megnyitása"))
        a.addButton(withTitle: L("Mégse"))
        if a.runModal() == .alertFirstButtonReturn { SMAppService.openSystemSettingsLoginItems() }
    }
}
