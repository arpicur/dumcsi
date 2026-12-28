// System-wide shortcut. Carbon hot keys need no Accessibility permission.
import Cocoa
import Carbon.HIToolbox

final class HotKey {
    /// The D and M keys are in the same place on Hungarian, Slovak and English keyboards.
    static let choices: [(id: String, label: String, key: Int, modifiers: Int)] = [
        ("ctrl-opt-d", "⌃⌥D", kVK_ANSI_D, controlKey | optionKey),
        ("ctrl-opt-m", "⌃⌥M", kVK_ANSI_M, controlKey | optionKey),
        ("ctrl-opt-cmd-d", "⌃⌥⌘D", kVK_ANSI_D, controlKey | optionKey | cmdKey),
        ("opt-space", "⌥Space", kVK_Space, optionKey),
    ]
    var onPress: () -> Void = {}
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Registers the chosen shortcut; false when macOS refuses it.
    @discardableResult func apply() -> Bool {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
        guard let c = Self.choices.first(where: { $0.id == Prefs.hotKey }) else { return true }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
                let hotKey = Unmanaged<HotKey>.fromOpaque(me!).takeUnretainedValue()
                DispatchQueue.main.async { hotKey.onPress() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x44554D43), id: 1)     // "DUMC"
        return RegisterEventHotKey(UInt32(c.key), UInt32(c.modifiers), id, GetApplicationEventTarget(), 0, &ref) == noErr
    }
}
