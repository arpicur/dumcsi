// One Facebook account: its window, web view, unread count and lock screen.
import Cocoa
import WebKit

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
  // Do not disturb: silence sounds the page starts by itself. Voice messages the user clicks and calls' streams still play.
  const play = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function() {
    const clicked = navigator.userActivation && navigator.userActivation.isActive;
    if (window.__dumcsiQuiet && this instanceof HTMLAudioElement && !this.srcObject && !clicked) return Promise.resolve();
    return play.apply(this, arguments);
  };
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

final class ChatWindow: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    let account: Int                       // 0 = first account, 1 = second account
    let window: NSWindow
    let webView: WKWebView
    private(set) var unread = 0
    var onUnread: () -> Void = {}
    var onNotification: (ChatWindow, [String: String]) -> Void = { _, _ in }
    var onUnlock: () -> Void = {}
    private let lockScreen = LockScreen()
    let effects = EffectView(frame: .zero)
    private var titleObservation: NSKeyValueObservation?
    private var urlObservation: NSKeyValueObservation?

    /// The first account keeps the default store, so its login survives from earlier versions.
    @available(macOS 14.0, *)
    static let secondStoreID = UUID(uuidString: "6B0B7C1E-5B0D-4C55-9E0A-2D1F3A7C9E42")!
    static var secondAccountSupported: Bool { if #available(macOS 14.0, *) { return true } else { return false } }

    init?(account: Int) {
        self.account = account
        let config = WKWebViewConfiguration()
        if account == 0 {
            config.websiteDataStore = .default()          // persistent login (cookies)
        } else if #available(macOS 14.0, *) {
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: Self.secondStoreID)
        } else {
            return nil
        }
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: notificationShim, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.addUserScript(WKUserScript(source: chatOnlyCSS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController = ucc

        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 760), configuration: config)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        ucc.add(self, name: "notify")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        // Safari user agent so the site serves the full desktop experience
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

        let content = NSView(frame: webView.frame)
        for v in [webView, lockScreen, effects] as [NSView] {
            v.frame = content.bounds
            v.autoresizingMask = [.width, .height]
            content.addSubview(v)
        }
        lockScreen.isHidden = true
        lockScreen.onUnlock = { [weak self] in self?.onUnlock() }
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.delegate = self
        window.minSize = NSSize(width: 480, height: 400)
        let frameName = account == 0 ? "MainWindow" : "SecondWindow"
        window.setFrameAutosaveName(frameName)
        if !window.setFrameUsingName(frameName) {
            window.center()
            if account > 0 { window.setFrameOrigin(NSPoint(x: window.frame.minX + 40, y: window.frame.minY - 40)) }
        }
        applyPrefs()

        // Facebook navigates in-page (pushState); keep the window on the chat.
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            guard let self = self, let url = wv.url else { return }
            DispatchQueue.main.async { self.enforceChatOnly(url) }
        }
        // Unread count from page title, e.g. "(3) Messenger"
        titleObservation = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            let title = wv.title ?? ""
            DispatchQueue.main.async { self?.updateUnread(from: title) }
        }
        webView.load(URLRequest(url: startURL))
    }

    func applyPrefs() {
        window.title = "Dumcsi by ARpicur" + (Prefs.secondAccount ? " – " + Prefs.accountName(account) : "")
        window.level = Prefs.alwaysOnTop ? .floating : .normal
        webView.pageZoom = Prefs.zoom
        applyQuiet()
        applyTheme()
        effects.set(Festive.effect)
    }
    func applyTheme() {
        let theme = Theme.current
        window.titlebarAppearsTransparent = !theme.id.isEmpty      // lets the window colour show in the title bar
        window.backgroundColor = theme.windowColor
        lockScreen.needsDisplay = true
        webView.evaluateJavaScript(theme.script, completionHandler: nil)
    }
    func applyQuiet() {
        webView.evaluateJavaScript("window.__dumcsiQuiet = \(Prefs.isQuiet); undefined", completionHandler: nil)
    }

    func show() {
        if account > 0 { Prefs.secondWindowOpen = true }
        window.makeKeyAndOrderFront(nil)
    }

    var inCall: Bool { webView.cameraCaptureState != .none || webView.microphoneCaptureState != .none }

    /// Hiding the web view also takes it out of the keyboard focus and of the accessibility tree.
    func setLocked(_ locked: Bool) {
        if locked {
            if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .cancel) }
            webView.closeAllMediaPresentations(completionHandler: nil)
            window.makeFirstResponder(nil)
        }
        webView.isHidden = locked
        lockScreen.isHidden = !locked
        window.makeFirstResponder(locked ? lockScreen.button : webView)
    }

    func close(forgetLogin: Bool) {
        titleObservation = nil
        urlObservation = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        window.delegate = nil
        window.orderOut(nil)
        let view = webView
        view.loadHTMLString("", baseURL: nil)        // ends the page, so that it cannot write anything back
        guard forgetLogin else { return }
        let store = view.configuration.websiteDataStore
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) { _ = view }
        }
    }

    static func unreadCount(in title: String) -> Int {
        guard let open = title.firstIndex(of: "("), let close = title.firstIndex(of: ")"), open < close else { return 0 }
        return Int(title[title.index(after: open)..<close]) ?? 0
    }
    private func updateUnread(from title: String) {
        unread = Self.unreadCount(in: title)
        onUnread()
    }

    // Closing the window hides it (app keeps running for notifications)
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if account > 0 { Prefs.secondWindowOpen = false }
        sender.orderOut(nil)
        return false
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { applyQuiet(); applyTheme() }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "notify", let d = message.body as? [String: String] else { return }
        onNotification(self, d)
    }

    func isFacebook(_ url: URL) -> Bool {
        guard let h = url.host?.lowercased() else { return false }
        return h == "facebook.com" || h.hasSuffix(".facebook.com") || h == "messenger.com" || h.hasSuffix(".messenger.com")
    }
    func goHome() { webView.load(URLRequest(url: startURL)) }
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
}

extension ChatWindow: WKDownloadDelegate {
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
