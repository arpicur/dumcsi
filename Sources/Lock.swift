// Lock: covers the chats until Touch ID or the Mac's password opens them.
// It keeps other people at this Mac away from the messages; it does not encrypt anything.
import Cocoa
import LocalAuthentication

final class Lock {
    private(set) var locked = false
    var onChange: (Bool) -> Void = { _ in }
    var inCall: () -> Bool = { false }
    /// Asks macOS for Touch ID or the password; replaced only by the tests.
    var authenticate: (String, @escaping (Bool, Error?) -> Void) -> Void = { reason, done in
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, error in
            DispatchQueue.main.async { done(ok, error) }
        }
    }
    private var asking = false
    private var prompted = false
    private var inactiveSince: Date?

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(self, selector: #selector(systemLocked), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(systemLocked),
                                                            name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        lockNow()
    }
    @objc private func systemLocked() { lockNow() }

    func lockNow() {
        guard Prefs.lock, !locked else { return }
        locked = true
        prompted = false
        onChange(true)
    }

    func resignedActive() { inactiveSince = Date() }
    func becameActive() {
        lockIfIdle()                 // the timer may be late after sleep
        inactiveSince = nil
        promptOnce()
    }
    func lockIfIdle() { if shouldLock(now: Date(), systemIdle: Self.systemIdle) { lockNow() } }
    func shouldLock(now: Date, systemIdle: TimeInterval) -> Bool {
        guard Prefs.lock, !locked, !asking, !inCall() else { return false }
        let limit = Double(Prefs.lockMinutes) * 60
        return systemIdle >= limit || now.timeIntervalSince(inactiveSince ?? now) >= limit
    }
    private static var systemIdle: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Asks by itself once per lock; after a cancel, the button on the lock screen asks again.
    func promptOnce() {
        guard locked, !prompted else { return }
        unlock()
    }
    func unlock(then: @escaping () -> Void = {}) {
        guard locked else { return then() }
        guard !asking else { return }
        prompted = true
        confirm(L("az üzeneteid megnyitása")) { [weak self] ok in
            guard ok, let self = self else { return }
            self.locked = false
            self.inactiveSince = NSApp.isActive ? nil : Date()
            self.onChange(false)
            then()
        }
    }
    func whenUnlocked(_ then: @escaping () -> Void) { unlock(then: then) }

    /// Also asked before the lock is switched on or off.
    func confirm(_ reason: String, _ done: @escaping (Bool) -> Void) {
        guard !asking else { return done(false) }
        asking = true
        authenticate(reason) { [weak self] ok, error in
            self?.asking = false
            // No password on this Mac account: nothing could ever open the lock
            done(ok || (error as? LAError)?.code == .passcodeNotSet)
        }
    }
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }
}

final class LockScreen: NSView {
    var onUnlock: () -> Void = {}
    let button = NSButton(title: "", target: nil, action: nil)

    init() {
        super.init(frame: .zero)
        let img = NSImageView(image: NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) ?? NSImage())
        img.symbolConfiguration = .init(pointSize: 44, weight: .regular)
        img.contentTintColor = .secondaryLabelColor
        let label = NSTextField(labelWithString: L("A Dumcsi zárolva van"))
        label.font = .systemFont(ofSize: 20, weight: .semibold)
        button.title = L("Feloldás")
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.keyEquivalent = "\r"
        button.target = self
        button.action = #selector(pressed)
        let stack = NSStackView(views: [img, label, button])
        stack.orientation = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isOpaque: Bool { true }
    override func draw(_ dirtyRect: NSRect) { NSColor.windowBackgroundColor.setFill(); bounds.fill() }
    @objc private func pressed() { onUnlock() }
}
