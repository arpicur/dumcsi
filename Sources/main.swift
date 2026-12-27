import Cocoa
import WebKit
import UserNotifications

let startURL = URL(string: "https://www.facebook.com/messages/")!
let allowedHosts = ["facebook.com", "messenger.com", "fbcdn.net", "fbsbx.com", "facebook.net", "meta.com"]

// JS shim: WKWebView has no Web Notification API, so we bridge it to native notifications.
let notificationShim = """
(function() {
  function N(title, opts) {
    opts = opts || {};
    try { window.webkit.messageHandlers.notify.postMessage({title: String(title), body: String(opts.body || ''), tag: String(opts.tag || '')}); } catch (e) {}
    this.title = title; this.body = opts.body; this.onclick = null; this.onclose = null;
  }
  N.permission = 'granted';
  N.requestPermission = function(cb) { if (cb) cb('granted'); return Promise.resolve('granted'); };
  N.prototype.close = function() {};
  N.prototype.addEventListener = function() {};
  window.Notification = N;
  if (navigator.permissions && navigator.permissions.query) {
    const orig = navigator.permissions.query.bind(navigator.permissions);
    navigator.permissions.query = function(p) {
      if (p && p.name === 'notifications') return Promise.resolve({state: 'granted', onchange: null});
      return orig(p);
    };
  }
})();
"""

// Hide Facebook's top bar so only the chat UI remains.
let chatOnlyCSS = """
(function() {
  var css = 'div[role="banner"]{display:none !important;}' +
            ':root, body, html { --header-height: 0px !important; }';
  function add() {
    if (document.getElementById('mw-chat-only')) return;
    var s = document.createElement('style'); s.id = 'mw-chat-only'; s.textContent = css;
    (document.head || document.documentElement).appendChild(s);
  }
  add();
  document.addEventListener('DOMContentLoaded', add);
})();
"""

// Paths that must stay inside the app (chat itself + login / security flows).
let inAppPathPrefixes = ["/messages", "/login", "/checkpoint", "/two_step_verification", "/two_factor",
                         "/auth", "/recover", "/cookie", "/privacy/consent", "/confirm", "/device",
                         "/dialog", "/oauth", "/security", "/ajax", "/api", "/logout", "/reg", "/r.php"]
// Facebook pages that mean "home" -> send to chat instead.
let homePaths: Set<String> = ["", "/", "/home.php", "/index.php"]

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate,
                         WKScriptMessageHandler, UNUserNotificationCenterDelegate, NSWindowDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var titleObservation: NSKeyValueObservation?
    var urlObservation: NSKeyValueObservation?
    let updater = Updater()
    lazy var menuBarIcon = MenuBarIcon { [weak self] in
        NSApp.activate(ignoringOtherApps: true)
        self?.window.makeKeyAndOrderFront(nil)
    }
    lazy var settings = SettingsWindow { [weak self] in self?.menuBarIcon.apply() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        Prefs.applyIcon()
        menuBarIcon.apply()

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()          // persistent login (cookies)
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: notificationShim, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.addUserScript(WKUserScript(source: chatOnlyCSS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.add(self, name: "notify")
        config.userContentController = ucc

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        // Safari user agent so the site serves the full desktop experience
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Dumcsi"
        window.contentView = webView
        window.delegate = self
        window.minSize = NSSize(width: 480, height: 400)
        window.setFrameAutosaveName("MainWindow")
        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.makeKeyAndOrderFront(nil)

        // Unread count from page title, e.g. "(3) Messenger" -> Dock badge
        // Facebook navigates in-page (pushState); keep the window on the chat.
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            guard let self = self, let url = wv.url else { return }
            DispatchQueue.main.async { self.enforceChatOnly(url) }
        }

        titleObservation = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            self?.updateBadge(from: wv.title ?? "")
        }

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }

        webView.load(URLRequest(url: startURL))
        NSApp.activate(ignoringOtherApps: true)
        updater.start()
    }

    func updateBadge(from title: String) {
        var badge = ""
        if let open = title.firstIndex(of: "("), let close = title.firstIndex(of: ")"), open < close {
            let n = title[title.index(after: open)..<close]
            if Int(n) != nil { badge = String(n) }
        }
        DispatchQueue.main.async {
            NSApp.dockTile.badgeLabel = badge.isEmpty ? nil : badge
            self.menuBarIcon.setUnread(badge)
        }
    }

    // Re-open window when clicking the Dock icon
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil); return true
    }
    // Closing the window hides it (app keeps running for notifications)
    func windowShouldClose(_ sender: NSWindow) -> Bool { sender.orderOut(nil); return false }

    func isFacebook(_ url: URL) -> Bool {
        guard let h = url.host?.lowercased() else { return false }
        return h == "facebook.com" || h.hasSuffix(".facebook.com") || h == "messenger.com" || h.hasSuffix(".messenger.com")
    }
    func isHome(_ url: URL) -> Bool { homePaths.contains(url.path) }
    func isInAppPath(_ url: URL) -> Bool {
        // index.php?next=... is Facebook's own redirect hop (e.g. towards /messages)
        if isHome(url), (url.query ?? "").contains("next=") { return true }
        return inAppPathPrefixes.contains { url.path.hasPrefix($0) }
    }

    /// Non-chat Facebook page in the window: home -> chat; anything else -> browser + back to chat.
    func enforceChatOnly(_ url: URL) {
        NSLog("MW url %@", url.absoluteString)
        guard isFacebook(url), !isInAppPath(url) else { return }
        if !isHome(url) { NSWorkspace.shared.open(url) }
        webView.load(URLRequest(url: startURL))
    }

    func isAllowed(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        return allowedHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // Links outside Facebook/Messenger open in the default browser
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.allow) }
        NSLog("MW nav main=%d %@", (action.targetFrame?.isMainFrame ?? true) ? 1 : 0, url.absoluteString)
        if action.targetFrame?.isMainFrame ?? true, isFacebook(url), !isInAppPath(url) {
            if isHome(url) {
                webView.load(URLRequest(url: startURL))
            } else {
                NSWorkspace.shared.open(url)
            }
            return decisionHandler(.cancel)
        }
        if let scheme = url.scheme, ["http", "https"].contains(scheme), !isAllowed(url), action.targetFrame?.isMainFrame ?? true {
            // l.facebook.com redirector unwrap
            NSWorkspace.shared.open(url); return decisionHandler(.cancel)
        }
        if let scheme = url.scheme, !["http", "https", "about", "blob", "data"].contains(scheme) {
            NSWorkspace.shared.open(url); return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    // target=_blank / window.open
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if let host = url.host, host.hasPrefix("l.facebook.com") || host.hasPrefix("l.messenger.com"),
               let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "u" })?.value,
               let real = URL(string: target) {
                NSWorkspace.shared.open(real)
            } else if isAllowed(url) {
                webView.load(action.request)
            } else {
                NSWorkspace.shared.open(url)
            }
        }
        return nil
    }

    // Camera / microphone for calls
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(isAllowed(URL(string: "https://\(origin.host)")!) ? .grant : .deny)
    }

    // File upload (attachments)
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.beginSheetModal(for: window) { r in completionHandler(r == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = message; a.runModal(); completionHandler()
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = message; a.addButton(withTitle: "OK"); a.addButton(withTitle: L("Mégse"))
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }

    // Downloads (images, files)
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    // Web notifications -> macOS notifications
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "notify", let d = message.body as? [String: String] else { return }
        if NSApp.isActive && window.isKeyWindow { return }
        let c = UNMutableNotificationContent()
        let hide = Prefs.hideNotificationContent
        c.title = hide ? "Dumcsi" : d["title"] ?? "Dumcsi"
        c.body = hide ? L("Új üzeneted érkezett.") : d["body"] ?? ""
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); completionHandler()
    }

    @objc func showSettings() { settings.show() }
    @objc func checkForUpdates() { updater.check(manual: true) }
    @objc func reload() { webView.reload() }
    @objc func goHome() { webView.load(URLRequest(url: startURL)) }
    @objc func goBack() { webView.goBack() }
    @objc func goForward() { webView.goForward() }
    @objc func zoomIn() { webView.pageZoom += 0.1 }
    @objc func zoomOut() { webView.pageZoom = max(0.5, webView.pageZoom - 0.1) }
    @objc func zoomReset() { webView.pageZoom = 1.0 }
    @objc func showWindow() { window.makeKeyAndOrderFront(nil) }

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
        appMenu.addItem(item(L("Frissítés keresése…"), #selector(checkForUpdates), ""))
        appMenu.addItem(.separator())
        appMenu.addItem(item(L("Beállítások…"), #selector(showSettings), ","))
        let langTop = NSMenuItem(title: L("Nyelv"), action: nil, keyEquivalent: "")
        langTop.submenu = languageMenu()
        appMenu.addItem(langTop)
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
        viewMenu.addItem(item(L("Nagyítás"), #selector(zoomIn), "+"))
        viewMenu.addItem(item(L("Kicsinyítés"), #selector(zoomOut), "-"))
        viewMenu.addItem(item(L("Eredeti méret"), #selector(zoomReset), "0"))
        let winMenu = NSMenu(title: L("Ablak"))
        winMenu.addItem(item(L("Dumcsi ablak"), #selector(showWindow), "1"))
        winMenu.addItem(item(L("Bezárás"), #selector(NSWindow.performClose(_:)), "w"))
        winMenu.addItem(item(L("Kis méret"), #selector(NSWindow.performMiniaturize(_:)), "m"))
        for m in [appMenu, editMenu, viewMenu, winMenu] {
            let top = NSMenuItem(); top.submenu = m; main.addItem(top)
        }
        NSApp.mainMenu = main
        NSApp.windowsMenu = winMenu
    }
}

extension AppDelegate: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        var dest = dir.appendingPathComponent(suggestedFilename)
        var i = 1
        while FileManager.default.fileExists(atPath: dest.path) {
            let base = (suggestedFilename as NSString).deletingPathExtension
            let ext = (suggestedFilename as NSString).pathExtension
            dest = dir.appendingPathComponent("\(base) (\(i))" + (ext.isEmpty ? "" : ".\(ext)")); i += 1
        }
        completionHandler(dest)
    }
    func downloadDidFinish(_ download: WKDownload) {}
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
