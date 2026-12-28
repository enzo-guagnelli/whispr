import AppKit

/// Une ou plusieurs touches à presser ensemble : fn, ⌃ + ⌥, fn + P + L…
struct Shortcut: Codable, Equatable {
    struct Key: Codable, Equatable {
        let code: Int64
        let name: String
        /// Le nom vient du code quand c'est possible : un réglage ancien peut contenir un nom en français.
        var label: String { Shortcut.modifierKeys[code]?.name ?? (code == 49 ? "Space" : name) }
    }

    let keys: [Key]
    var label: String { keys.map(\.label).joined(separator: " + ") }

    static let rightCommand = Shortcut(keys: [Key(code: 54, name: "⌘ right")])

    /// Touches de modification : nom affiché et bit qui dit si elles sont enfoncées.
    static let modifierKeys: [Int64: (name: String, bit: UInt64)] = [
        54: ("⌘ right", 0x10), 55: ("⌘ left", 0x08),
        61: ("⌥ right", 0x40), 58: ("⌥ left", 0x20),
        62: ("⌃ right", 0x2000), 59: ("⌃ left", 0x01),
        60: ("⇧ right", 0x04), 56: ("⇧ left", 0x02),
        63: ("fn", 0x800000),
    ]
    static let functionKeys: [Int64: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    var modifiers: Set<Int64> { Set(keys.map(\.code)).filter { Self.modifierKeys[$0] != nil } }
    var otherKeys: Set<Int64> { Set(keys.map(\.code)).subtracting(modifiers) }

    /// Des lettres seules, ou avec seulement ⌘ ou ⇧, gêneraient l'écriture et les raccourcis des autres apps.
    var isAllowed: Bool {
        let letters = otherKeys.filter { Self.functionKeys[$0] == nil }
        return !keys.isEmpty && (letters.isEmpty || !modifiers.isDisjoint(with: [58, 61, 59, 62, 63]))
    }

    init(keys: [Key]) { self.keys = keys }

    private enum CodingKeys: String, CodingKey { case keys, keyCode, label }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let keys = try values.decodeIfPresent([Key].self, forKey: .keys) {
            self.keys = keys
        } else {
            // Réglage de la toute première version, qui n'acceptait qu'une touche.
            keys = [Key(code: try values.decode(Int64.self, forKey: .keyCode),
                        name: try values.decode(String.self, forKey: .label))]
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(keys, forKey: .keys)
    }
}

/// Suit les touches enfoncées et dit quand le raccourci commence, finit ou est interrompu.
struct ShortcutTracker {
    enum Change { case none, down, up, interrupted }

    private var modifiers = Set<Int64>()
    private var others = Set<Int64>()
    private var isDown = false
    /// Après une interruption, il faut tout relâcher avant de recommencer.
    private var blocked = false

    mutating func press(_ code: Int64, _ shortcut: Shortcut) -> Change {
        let isModifier = Shortcut.modifierKeys[code] != nil
        let belongs = shortcut.keys.contains { $0.code == code }
        if isModifier { modifiers.insert(code) } else if belongs { others.insert(code) }
        if !belongs {
            // Une autre touche pendant l'appui : c'était un raccourci clavier, pas une dictée.
            blocked = !modifiers.isEmpty || !others.isEmpty
            defer { isDown = false }
            return isDown ? .interrupted : .none
        }
        guard !isDown, !blocked, modifiers == shortcut.modifiers, others == shortcut.otherKeys else { return .none }
        isDown = true
        return .down
    }

    mutating func release(_ code: Int64) -> Change {
        let known = modifiers.remove(code) != nil || others.remove(code) != nil
        if modifiers.isEmpty, others.isEmpty { blocked = false }
        guard known, isDown else { return .none }
        isDown = false
        return .up
    }

    /// Une touche ordinaire du raccourci n'est retenue que si ses touches de modification sont tenues.
    func shouldSwallow(_ code: Int64, _ shortcut: Shortcut) -> Bool {
        !blocked && shortcut.otherKeys.contains(code) && modifiers == shortcut.modifiers
    }

    mutating func reset() -> Change {
        defer { self = ShortcutTracker() }
        return isDown ? .up : .none
    }
}

/// Surveille le raccourci et Échap dans toutes les apps. Demande l'accès Accessibilité.
@MainActor
final class Hotkey {
    var onDown: () -> Void = {}
    var onUp: () -> Void = {}
    var onInterrupted: () -> Void = {}
    /// Renvoie vrai si Échap a annulé une dictée ; la touche n'est alors pas transmise à l'app.
    var onEscape: () -> Bool = { false }
    /// Vrai pendant que la page Raccourci attend de nouvelles touches.
    var paused = false { didSet { tracker = ShortcutTracker() } }

    private var tap: CFMachPort?
    private var tracker = ShortcutTracker()
    private var swallowed = Set<Int64>()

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
            // Des relâchements ont pu être manqués pendant la coupure.
            notify(tracker.reset())
            return false
        }
        guard !paused else { return false }
        let shortcut = Store.shared.shortcut
        let code = event.getIntegerValueField(.keyboardEventKeycode)

        switch type {
        case .flagsChanged:
            guard let key = Shortcut.modifierKeys[code] else { return false }
            let pressed = event.flags.rawValue & key.bit != 0
            notify(pressed ? tracker.press(code, shortcut) : tracker.release(code))
            return false
        case .keyDown:
            if code == 53, onEscape() { return true }
            let swallow = swallowed.contains(code) || tracker.shouldSwallow(code, shortcut)
            if swallow { swallowed.insert(code) }
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                notify(tracker.press(code, shortcut))
            }
            return swallow
        case .keyUp:
            notify(tracker.release(code))
            return swallowed.remove(code) != nil
        default:
            return false
        }
    }

    private func notify(_ change: ShortcutTracker.Change) {
        switch change {
        case .none: break
        case .down: onDown()
        case .up: onUp()
        case .interrupted: onInterrupted()
        }
    }
}
