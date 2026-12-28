// App-wide parts: menus, notifications, do not disturb, lock, shortcut, accounts.
import Cocoa
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate, NSMenuItemValidation {
    private(set) var chats: [ChatWindow] = []
    let updater = Updater()
    let lock = Lock()
    let hotKey = HotKey()
    let whatsNew = WhatsNewWindow()
    lazy var menuBarIcon = MenuBarIcon(open: { [weak self] in self?.showChat() }, menu: { [weak self] in self?.quickMenu() ?? NSMenu() })
    lazy var settings = SettingsWindow(app: self)
    private var housekeeping: Timer?
    private var wasQuiet = false
    private var wasFestive = Festive.showIcon
    private var shownTheme = Theme.current.id

    /// The chat the menu commands act on.
    var currentChat: ChatWindow { chats.first { $0.window.isKeyWindow } ?? chats[0] }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let updated = WhatsNewWindow.updatedSinceLastLaunch()       // before the first window saves its position
        buildMenu()
        Prefs.applyIcon()
        lock.onChange = { [weak self] locked in
            self?.chats.forEach { $0.setLocked(locked) }
            if locked { self?.settings.close() }
        }
        lock.inCall = { [weak self] in self?.chats.contains { $0.inCall } ?? false }
        lock.start()
        openChat(0)
        if Prefs.secondAccount { openChat(1) }
        quietChanged()

        hotKey.onPress = { [weak self] in self?.toggleVisible() }
        hotKey.apply()

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }

        if Prefs.secondWindowOpen, chats.count > 1 { chats[1].show() }
        chats[0].show()
        NSApp.activate(ignoringOtherApps: true)
        if updated { whatsNew.show() }
        lock.promptOnce()
        housekeeping = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
        updater.start()
    }

    func tick() {
        // A festive season starts or ends, or Low Power Mode or Reduce Motion changes
        chats.forEach { $0.effects.set(Festive.effect) }
        if wasFestive != Festive.showIcon { wasFestive = Festive.showIcon; Prefs.applyIcon() }
        if shownTheme != Theme.current.id { themeChanged() }
        if wasQuiet != Prefs.isQuiet { quietChanged() }
        lock.lockIfIdle()
    }

    // MARK: Accounts

    private func openChat(_ account: Int) {
        guard let c = ChatWindow(account: account) else { return }
        c.onUnread = { [weak self] in self?.updateBadge() }
        c.onNotification = { [weak self] in self?.notify($0, $1) }
        c.onUnlock = { [weak self] in self?.lock.unlock() }
        c.setLocked(lock.locked)
        chats.append(c)
    }
    func setSecondAccount(_ on: Bool, forgetLogin: Bool = false) {
        Prefs.secondAccount = on
        if on, chats.count == 1 {
            openChat(1)
            if chats.count > 1 { chats[1].show() }
        } else if !on, chats.count > 1 {
            chats.removeLast().close(forgetLogin: forgetLogin)
            Prefs.secondWindowOpen = false
        }
        prefsChanged()
    }

    /// Applies every preference that the chat windows and the menus show.
    func prefsChanged() {
        chats.forEach { $0.applyPrefs() }
        settings.applyLevel()
        buildMenu()
        updateBadge()
    }

    func updateBadge() {
        let n = chats.reduce(0) { $0 + $1.unread }
        NSApp.dockTile.badgeLabel = n == 0 ? nil : String(n)
        menuBarIcon.setUnread(n == 0 ? "" : String(n))
    }

    // MARK: Showing and hiding

    func showChat(_ account: Int = -1) {
        NSApp.activate(ignoringOtherApps: true)
        if account >= 0, account < chats.count { chats[account].show() }
        else if let key = chats.first(where: { $0.window.isKeyWindow }) ?? chats.first(where: { $0.window.isVisible }) { key.show() }
        else { chats[0].show() }
        lock.promptOnce()
    }
    func toggleVisible() {
        if NSApp.isActive, chats.contains(where: { $0.window.isVisible }) { NSApp.hide(nil) } else { showChat() }
    }
    // Re-open window when clicking the Dock icon
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showChat(); return true
    }
    func applicationDidBecomeActive(_ notification: Notification) { lock.becameActive() }
    func applicationDidResignActive(_ notification: Notification) { lock.resignedActive() }
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let m = NSMenu()
        addQuickItems(to: m)
        return m
    }

    // MARK: Notifications

    /// What to show for a web notification, or nil when it should stay silent.
    func notificationContent(_ chat: ChatWindow, _ d: [String: String]) -> UNMutableNotificationContent? {
        if Prefs.isQuiet { return nil }
        if NSApp.isActive && chat.window.isKeyWindow && !lock.locked { return nil }
        let c = UNMutableNotificationContent()
        let hide = Prefs.hideNotificationContent || lock.locked
        c.title = hide ? "Dumcsi" : d["title"] ?? "Dumcsi"
        c.body = hide ? L("Új üzeneted érkezett.") : d["body"] ?? ""
        if chats.count > 1 { c.subtitle = Prefs.accountName(chat.account) }
        c.userInfo = ["account": chat.account]
        c.sound = .default
        return c
    }
    private func notify(_ chat: ChatWindow, _ d: [String: String]) {
        guard let c = notificationContent(chat, d) else { return }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        showChat(response.notification.request.content.userInfo["account"] as? Int ?? -1)
        completionHandler()
    }

    // MARK: Do not disturb

    @objc func quietHour() { setQuiet(Date().addingTimeInterval(3600)) }
    @objc func quietMorning() { setQuiet(Prefs.nextMorning(after: Date())) }
    @objc func quietOff() { setQuiet(nil) }
    func setQuiet(_ until: Date?) { Prefs.quietUntil = until; quietChanged() }
    private func quietChanged() {
        wasQuiet = Prefs.isQuiet
        chats.forEach { $0.applyQuiet() }
        menuBarIcon.apply()
        settings.refreshQuiet()
    }

    // MARK: Menu commands

    @objc func showSettings() { lock.whenUnlocked { [weak self] in self?.settings.show() } }
    @objc func showWhatsNew() { whatsNew.show() }
    @objc func checkForUpdates() { updater.check(manual: true) }
    @objc func lockNow() { lock.lockNow() }
    @objc func toggleOnTop() { Prefs.alwaysOnTop.toggle(); prefsChanged(); settings.refresh() }
    @objc func toggleEffect() { if let e = Festive.seasonal { setEffect(e, !e.enabled) } }
    func setEffect(_ e: Effect, _ on: Bool) {
        e.enabled = on
        chats.forEach { $0.effects.set(Festive.effect) }
        settings.refresh()
    }
    private func themeChanged() {
        shownTheme = Theme.current.id
        chats.forEach { $0.applyTheme() }
    }
    func setTheme(_ id: String?) {
        Prefs.theme = id
        themeChanged()
    }
    @objc func reload() { currentChat.webView.reload() }
    @objc func goHome() { currentChat.goHome() }
    @objc func goBack() { currentChat.webView.goBack() }
    @objc func goForward() { currentChat.webView.goForward() }
    @objc func zoomIn() { setZoom(Prefs.zoom + 0.1) }
    @objc func zoomOut() { setZoom(Prefs.zoom - 0.1) }
    @objc func zoomReset() { setZoom(1) }
    func setZoom(_ z: Double) {
        Prefs.zoom = z
        chats.forEach { $0.webView.pageZoom = Prefs.zoom }
        settings.refresh()
    }
    @objc func showWindow(_ sender: NSMenuItem) { showChat(sender.tag) }
    @objc func openFromMenu() { showChat() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(quietOff):
            item.title = Self.quietOffTitle
            return Prefs.isQuiet
        case #selector(lockNow): return Prefs.lock && !lock.locked
        case #selector(toggleEffect):
            item.isHidden = Festive.seasonal == nil
            if let e = Festive.seasonal { item.title = L(e.name); item.state = e.enabled ? .on : .off }
        case #selector(toggleOnTop): item.state = Prefs.alwaysOnTop ? .on : .off
        default: break
        }
        return true
    }
    static var quietOffTitle: String {
        guard Prefs.isQuiet, let until = Prefs.quietUntil else { return L("Ne zavarj kikapcsolása") }
        return String(format: L("Ne zavarj kikapcsolása (magától: %@)"), DateFormatter.localizedString(from: until, dateStyle: .none, timeStyle: .short))
    }

    /// Menu of the menu bar icon (right click); the Dock menu has the same commands.
    func quickMenu() -> NSMenu {
        let m = NSMenu()
        let open = NSMenuItem(title: L("Megnyitás"), action: #selector(openFromMenu), keyEquivalent: "")
        open.target = self
        m.addItem(open)
        m.addItem(.separator())
        addQuickItems(to: m)
        m.addItem(.separator())
        let set = NSMenuItem(title: L("Beállítások…"), action: #selector(showSettings), keyEquivalent: "")
        set.target = self
        m.addItem(set)
        m.addItem(NSMenuItem(title: L("Kilépés"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        return m
    }
    func addQuickItems(to m: NSMenu) {
        for (title, action) in [(L("Ne zavarj egy óráig"), #selector(quietHour)), (L("Ne zavarj reggel 8-ig"), #selector(quietMorning)),
                                (Self.quietOffTitle, #selector(quietOff)), (L("Zárolás most"), #selector(lockNow))] {
            if action == #selector(lockNow) && !Prefs.lock { continue }
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self
            m.addItem(i)
        }
    }

    // Language: macOS picks it from the system setting unless the user chose one here (or in System Settings).
    static let languages = [("hu", "Magyar"), ("sk", "Slovenčina"), ("en", "English")]
    var chosenLanguage: String? {
        guard let id = Bundle.main.bundleIdentifier,
              let first = (UserDefaults.standard.persistentDomain(forName: id)?["AppleLanguages"] as? [String])?.first else { return nil }
        return String(first.prefix(2))
    }
    func languageMenu() -> NSMenu {
        let menu = NSMenu(title: L("Nyelv"))
        func add(_ title: String, _ code: String?) {
            let i = NSMenuItem(title: title, action: #selector(chooseLanguage(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = code
            i.state = chosenLanguage == code ? .on : .off
            menu.addItem(i)
        }
        add(L("A Mac nyelve"), nil)
        menu.addItem(.separator())
        for (code, name) in Self.languages { add(name, code) }
        return menu
    }
    @objc func chooseLanguage(_ sender: NSMenuItem) {
        let code = sender.representedObject as? String
        guard code != chosenLanguage else { return }
        if let code = code { UserDefaults.standard.set([code], forKey: "AppleLanguages") }
        else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        sender.menu?.items.forEach { $0.state = $0 === sender ? .on : .off }
        let a = NSAlert()
        a.messageText = L("Az új nyelv az újraindítás után jelenik meg.")
        a.addButton(withTitle: L("Újraindítás most"))
        a.addButton(withTitle: L("Később"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "dumcsi-restart",
                       String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do { try p.run() } catch { return }
        NSApp.terminate(nil)
    }

    func buildMenu() {
        let main = NSMenu()
        func item(_ t: String, _ s: Selector?, _ k: String, _ m: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = m; return i
        }
        let appMenu = NSMenu()
        appMenu.addItem(item(L("Újdonságok"), #selector(showWhatsNew), ""))
        appMenu.addItem(item(L("Frissítés keresése…"), #selector(checkForUpdates), ""))
        appMenu.addItem(.separator())
        appMenu.addItem(item(L("Beállítások…"), #selector(showSettings), ","))
        let langTop = NSMenuItem(title: L("Nyelv"), action: nil, keyEquivalent: "")
        langTop.submenu = languageMenu()
        appMenu.addItem(langTop)
        appMenu.addItem(.separator())
        addQuickItems(to: appMenu)
        if Prefs.lock, let i = appMenu.items.last { i.keyEquivalent = "l"; i.keyEquivalentModifierMask = [.command, .shift] }
        appMenu.addItem(.separator())
        appMenu.addItem(item(L("Dumcsi elrejtése"), #selector(NSApplication.hide(_:)), "h"))
        appMenu.addItem(item(L("Többi elrejtése"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        appMenu.addItem(.separator())
        appMenu.addItem(item(L("Kilépés"), #selector(NSApplication.terminate(_:)), "q"))
        let editMenu = NSMenu(title: L("Szerkesztés"))
        editMenu.addItem(item(L("Visszavonás"), Selector(("undo:")), "z"))
        editMenu.addItem(item(L("Ismét"), Selector(("redo:")), "z", [.command, .shift]))
        editMenu.addItem(.separator())
        editMenu.addItem(item(L("Kivágás"), #selector(NSText.cut(_:)), "x"))
        editMenu.addItem(item(L("Másolás"), #selector(NSText.copy(_:)), "c"))
        editMenu.addItem(item(L("Beillesztés"), #selector(NSText.paste(_:)), "v"))
        editMenu.addItem(item(L("Összes kijelölése"), #selector(NSText.selectAll(_:)), "a"))
        let viewMenu = NSMenu(title: L("Nézet"))
        viewMenu.addItem(item(L("Újratöltés"), #selector(reload), "r"))
        viewMenu.addItem(item(L("Főoldal"), #selector(goHome), "0", [.command, .shift]))
        viewMenu.addItem(item(L("Vissza"), #selector(goBack), "["))
        viewMenu.addItem(item(L("Előre"), #selector(goForward), "]"))
        viewMenu.addItem(.separator())
        viewMenu.addItem(item(L("Nagyobb szöveg"), #selector(zoomIn), "+"))
        viewMenu.addItem(item(L("Kisebb szöveg"), #selector(zoomOut), "-"))
        viewMenu.addItem(item(L("Eredeti méret"), #selector(zoomReset), "0"))
        viewMenu.addItem(item(L("Hóesés"), #selector(toggleEffect), ""))
        let winMenu = NSMenu(title: L("Ablak"))
        for c in chats.isEmpty ? [0] : chats.map({ $0.account }) {
            let i = item(Prefs.secondAccount ? Prefs.accountName(c) : L("Dumcsi ablak"), #selector(showWindow(_:)), String(c + 1))
            i.tag = c
            winMenu.addItem(i)
        }
        winMenu.addItem(item(L("Mindig felül"), #selector(toggleOnTop), "t", [.command, .shift]))
        winMenu.addItem(.separator())
        winMenu.addItem(item(L("Bezárás"), #selector(NSWindow.performClose(_:)), "w"))
        winMenu.addItem(item(L("Kis méret"), #selector(NSWindow.performMiniaturize(_:)), "m"))
        for m in [appMenu, editMenu, viewMenu, winMenu] {
            let top = NSMenuItem(); top.submenu = m; main.addItem(top)
        }
        NSApp.mainMenu = main
    }
}
