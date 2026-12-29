import Carbon.HIToolbox
import Cocoa

/// A key plus modifiers. The key is stored by position (its key code), with the label it had when it was recorded.
struct Shortcut: Equatable {
    private static let relevantModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
    /// Keys whose character is invisible or a private-use code point.
    private static let namedKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Escape: "⎋",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Help: "Help",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        kVK_F20: "F20",
    ]

    let keyCode: Int
    let modifiers: NSEvent.ModifierFlags
    let keyLabel: String

    /// Nil unless the key press includes ⌃ or ⌥, or is a function key. A system-wide shortcut is taken away
    /// from every other app, so plain typing and everyday ⌘ and ⇧⌘ shortcuts are refused.
    init?(event: NSEvent) {
        keyCode = Int(event.keyCode)
        modifiers = event.modifierFlags.intersection(Self.relevantModifiers)
        guard !modifiers.isDisjoint(with: [.control, .option]) || Self.functionKeys.contains(keyCode) else { return nil }
        let character = event.characters(byApplyingModifiers: []) ?? ""
        keyLabel = Self.namedKeys[keyCode] ?? (character.isEmpty ? "Key \(keyCode)" : character.uppercased())
    }

    init?(propertyList: [String: Any]) {
        guard let keyCode = propertyList["keyCode"] as? Int,
              let modifiers = propertyList["modifiers"] as? Int,
              let keyLabel = propertyList["keyLabel"] as? String,
              (0...0xFFFF).contains(keyCode), modifiers >= 0 else { return nil }
        self.keyCode = keyCode
        self.modifiers = NSEvent.ModifierFlags(rawValue: UInt(modifiers)).intersection(Self.relevantModifiers)
        self.keyLabel = keyLabel
    }

    var propertyList: [String: Any] {
        ["keyCode": keyCode, "modifiers": Int(modifiers.rawValue), "keyLabel": keyLabel]
    }

    var displayString: String {
        var symbols = ""
        if modifiers.contains(.control) { symbols += "⌃" }
        if modifiers.contains(.option) { symbols += "⌥" }
        if modifiers.contains(.shift) { symbols += "⇧" }
        if modifiers.contains(.command) { symbols += "⌘" }
        return symbols + keyLabel
    }

    fileprivate var carbonModifiers: UInt32 {
        var flags = 0
        if modifiers.contains(.control) { flags |= controlKey }
        if modifiers.contains(.option) { flags |= optionKey }
        if modifiers.contains(.shift) { flags |= shiftKey }
        if modifiers.contains(.command) { flags |= cmdKey }
        return UInt32(flags)
    }
}

/// A single system-wide hot key. Carbon's hot key API is old but still supported, and unlike a global
/// event monitor it needs no permission of its own and keeps the key press from reaching the frontmost app.
final class HotKey {
    var onPress: () -> Void = {}
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue().onPress()
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        register(nil)
        if let handler { RemoveEventHandler(handler) }
    }

    /// Replaces the current hot key; nil just removes it. Returns false if macOS refuses the new one.
    @discardableResult
    func register(_ shortcut: Shortcut?) -> Bool {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard let shortcut else { return true }
        let id = EventHotKeyID(signature: 0x5475_636B /* "Tuck" */, id: 1)
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { NSLog("Tuck: could not register %@ (error %d)", shortcut.displayString, status) }
        return status == noErr
    }
}
