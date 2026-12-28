import AppKit

/// Une touche seule (⌘ droite, fn…) ou une combinaison (⌥ Espace, F6…).
struct Shortcut: Codable, Equatable {
    var keyCode: Int64
    var modifiers: UInt64 = 0
    var label: String

    static let rightCommand = Shortcut(keyCode: 54, label: "⌘ droite")

    /// Touches utilisables seules : nom affiché et bit qui dit si elles sont enfoncées.
    static let modifierKeys: [Int64: (name: String, bit: UInt64)] = [
        54: ("⌘ droite", 0x10), 55: ("⌘ gauche", 0x08),
        61: ("⌥ droite", 0x40), 58: ("⌥ gauche", 0x20),
        62: ("⌃ droite", 0x2000), 59: ("⌃ gauche", 0x01),
        60: ("⇧ droite", 0x04), 56: ("⇧ gauche", 0x02),
        63: ("fn", 0x800000),
    ]
    static let functionKeys: [Int64: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
    static let modifierMask: UInt64 =
        CGEventFlags.maskCommand.rawValue | CGEventFlags.maskAlternate.rawValue
        | CGEventFlags.maskControl.rawValue | CGEventFlags.maskShift.rawValue

    var isModifierOnly: Bool { Self.modifierKeys[keyCode] != nil }

    /// Combinaison tapée dans la page Raccourci, ou nil si elle gênerait l'écriture normale.
    init?(event: NSEvent) {
        let code = Int64(event.keyCode)
        let flags = event.modifierFlags
        let function = Self.functionKeys[code]
        guard function != nil || flags.contains(.option) || flags.contains(.control) else { return nil }
        var name = ""
        if flags.contains(.control) { name += "⌃ " }
        if flags.contains(.option) { name += "⌥ " }
        if flags.contains(.shift) { name += "⇧ " }
        if flags.contains(.command) { name += "⌘ " }
        let key = event.charactersIgnoringModifiers?.uppercased() ?? ""
        name += function ?? (code == 49 ? "Espace" : key.isEmpty ? "Touche \(code)" : key)
        self.init(keyCode: code, modifiers: UInt64(flags.rawValue) & Self.modifierMask, label: name)
    }

    init(keyCode: Int64, modifiers: UInt64 = 0, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }
}

/// Surveille la touche de dictée et Échap dans toutes les apps. Demande l'accès Accessibilité.
@MainActor
final class Hotkey {
    var onDown: () -> Void = {}
    var onUp: () -> Void = {}
    /// Une autre touche a été tapée pendant l'appui : c'était un raccourci clavier, pas une dictée.
    var onOtherKey: () -> Void = {}
    /// Renvoie vrai si Échap a annulé une dictée ; la touche n'est alors pas transmise à l'app.
    var onEscape: () -> Bool = { false }
    /// Vrai pendant que la page Raccourci attend une nouvelle touche.
    var paused = false

    private var tap: CFMachPort?
    private var isDown = false

    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                let hotkey = Unmanaged<Hotkey>.fromOpaque(info!).takeUnretainedValue()
                let swallow = MainActor.assumeIsolated { hotkey.handle(type, event) }
                return swallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // Un relâchement a pu être manqué pendant la coupure.
            if isDown { isDown = false; onUp() }
            return false
        }
        guard !paused else { return false }
        let shortcut = Store.shared.shortcut
        let code = event.getIntegerValueField(.keyboardEventKeycode)

        if type == .keyDown, code == 53 { return onEscape() }

        if shortcut.isModifierOnly {
            if type == .flagsChanged, code == shortcut.keyCode {
                let pressed = event.flags.rawValue & Shortcut.modifierKeys[code]!.bit != 0
                if pressed != isDown {
                    isDown = pressed
                    pressed ? onDown() : onUp()
                }
            } else if type == .keyDown || (type == .flagsChanged && isDown) {
                onOtherKey()
            }
            return false
        }

        guard code == shortcut.keyCode else { return false }
        switch type {
        case .keyDown:
            if isDown { return true }
            guard event.flags.rawValue & Shortcut.modifierMask == shortcut.modifiers else { return false }
            isDown = true
            onDown()
            return true
        case .keyUp where isDown:
            isDown = false
            onUp()
            return true
        default:
            return false
        }
    }
}
