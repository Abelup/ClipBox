import AppKit
import Carbon.HIToolbox
import Foundation

struct HotKeyCombo: Equatable, Codable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultCombo = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_V),
        carbonModifiers: UInt32(optionKey | shiftKey)
    )

    static let keyCodeDefaultsKey = "clipbox.hotkey.keyCode"
    static let modifiersDefaultsKey = "clipbox.hotkey.modifiers"

    static func load() -> HotKeyCombo {
        let d = UserDefaults.standard
        guard d.object(forKey: keyCodeDefaultsKey) != nil,
              d.object(forKey: modifiersDefaultsKey) != nil else {
            return .defaultCombo
        }
        guard let code = UInt32(exactly: d.integer(forKey: keyCodeDefaultsKey)), code <= 127,
              let mods = UInt32(exactly: d.integer(forKey: modifiersDefaultsKey)),
              validModifiers(mods) else { return .defaultCombo }
        return HotKeyCombo(keyCode: code, carbonModifiers: mods)
    }

    static func validModifiers(_ mods: UInt32) -> Bool {
        mods & UInt32(cmdKey | optionKey | controlKey) != 0
    }

    func save() {
        let d = UserDefaults.standard
        d.set(Int(keyCode), forKey: Self.keyCodeDefaultsKey)
        d.set(Int(carbonModifiers), forKey: Self.modifiersDefaultsKey)
    }

    var displayString: String {
        var out = ""
        if carbonModifiers & UInt32(controlKey) != 0 { out += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { out += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { out += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { out += "⌘" }
        out += Self.keyName(for: keyCode)
        return out
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    private static func keyName(for code: UInt32) -> String {
        let map: [UInt32: String] = [
            UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
            UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
            UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
            UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
            UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
            UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
            UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
            UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
            UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
            UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
            UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
            UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
            UInt32(kVK_ANSI_9): "9",
            UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "Tab"
        ]
        return map[code] ?? "Key\(code)"
    }
}

/// Global hotkey manager using Carbon RegisterEventHotKey (requires NO Accessibility permission).
final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let signature: OSType = 0x43424F58 // 'CBOX'
    private let hotKeyID: UInt32 = 1
    private(set) var currentCombo: HotKeyCombo = .load()
    var onTrigger: (() -> Void)?

    private static weak var sharedInstance: HotKeyManager?

    init() {
        Self.sharedInstance = self
    }

    deinit {
        unregister()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    @discardableResult
    func register(_ combo: HotKeyCombo? = nil) -> Bool {
        let target = combo ?? currentCombo
        guard HotKeyCombo.validModifiers(target.carbonModifiers) else { return false }
        if hotKeyRef != nil && currentCombo == target { return true }
        installHandlerIfNeeded()
        guard eventHandlerRef != nil else { return false }

        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: hotKeyID)
        let status = RegisterEventHotKey(
            target.keyCode,
            target.carbonModifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            return false
        }
        if let old = hotKeyRef, UnregisterEventHotKey(old) != noErr {
            UnregisterEventHotKey(ref)
            return false
        }
        hotKeyRef = ref
        currentCombo = target
        target.save()
        return true
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
            guard let event else { return noErr }
            var pressedID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &pressedID
            )
            if err == noErr, let mgr = HotKeyManager.sharedInstance, pressedID.signature == mgr.signature {
                DispatchQueue.main.async {
                    mgr.onTrigger?()
                }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &spec, nil, &eventHandlerRef)
    }
}
