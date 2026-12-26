import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts through the Carbon hot key API, which needs no permission and sees only its own keys.
public final class Hotkeys {
    public static let shared = Hotkeys()
    private var actions: [UInt32: () -> Void] = [:], refs: [UInt32: EventHotKeyRef] = [:], installed = false
    /// Returns false when another app already owns the combination.
    @discardableResult
    public func register(_ id: UInt32, key: Int, modifiers: Int, _ action: @escaping () -> Void) -> Bool {
        if !installed { installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in var h = EventHotKeyID()
                GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &h)
                Hotkeys.shared.actions[h.id]?(); return noErr }, 1, &spec, nil, nil) }
        if let r = refs[id] { UnregisterEventHotKey(r) }
        actions[id] = action; var r: EventHotKeyRef?
        let ok = RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x494E5354, id: id), GetApplicationEventTarget(), 0, &r) == noErr
        refs[id] = r; return ok }
    public static let space = kVK_Space, t = kVK_ANSI_T, escape = kVK_Escape, controlOption = controlKey | optionKey
}
