import Carbon.HIToolbox
import Foundation

/// A global keyboard shortcut using Carbon's RegisterEventHotKey.
/// Unlike an event tap, this needs no Accessibility or Input Monitoring permission.
@MainActor
final class HotKey {
    static let shared = HotKey()

    /// ⌃⌥Space
    static let keyCode = UInt32(kVK_Space)
    static let modifiers = UInt32(controlKey | optionKey)
    static let display = "⌃⌥Space"

    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var isRegistered = false
    var action: (() -> Void)?

    /// Returns false if another app already uses the shortcut.
    @discardableResult
    func register() -> Bool {
        guard !isRegistered else { return true }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.shared.action?() } }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x4954_4343), id: 1) // 'ITCC'
        let status = RegisterEventHotKey(Self.keyCode, Self.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        isRegistered = status == noErr
        return isRegistered
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        isRegistered = false
    }
}
