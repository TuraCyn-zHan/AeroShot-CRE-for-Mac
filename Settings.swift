import Foundation
import Carbon.HIToolbox

// Carbon modifier flags (as used by RegisterEventHotKey)
let kModCmd: UInt32 = UInt32(cmdKey)
let kModOption: UInt32 = UInt32(optionKey)
let kModShift: UInt32 = UInt32(shiftKey)
let kModControl: UInt32 = UInt32(controlKey)

// Carbon virtual keycodes for a few common keys
let kKeyNames: [UInt32: String] = [
    0x00: "A", 0x0B: "B", 0x08: "C", 0x02: "D", 0x0E: "E", 0x03: "F", 0x05: "G",
    0x04: "H", 0x22: "I", 0x26: "J", 0x28: "K", 0x25: "L", 0x2E: "M", 0x2D: "N",
    0x1F: "O", 0x23: "P", 0x0C: "Q", 0x0F: "R", 0x01: "S", 0x11: "T", 0x20: "U",
    0x09: "V", 0x0D: "W", 0x07: "X", 0x10: "Y", 0x06: "Z",
    0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x17: "5", 0x16: "6",
    0x1A: "7", 0x1C: "8", 0x19: "9", 0x1D: "0",
    0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
    0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
    0x24: "Return", 0x30: "Tab", 0x31: "Space", 0x33: "Delete", 0x35: "Esc",
    0x7B: "←", 0x7C: "→", 0x7E: "↑", 0x7D: "↓",
]

final class Settings {
    static let shared = Settings()

    private let d = UserDefaults.standard

    // Save target
    var saveToClipboard: Bool { get { d.object(forKey: "saveToClipboard") as? Bool ?? false } set { d.set(newValue, forKey: "saveToClipboard") } }
    var saveDirectory: String { get { d.string(forKey: "saveDirectory") ?? NSHomeDirectory() + "/Desktop" } set { d.set(newValue, forKey: "saveDirectory") } }

    // Functional save variants (macOS)
    // "Active, for dark backgrounds" -> _b1.png ; "Inactive, for dark backgrounds" -> _b2.png
    // "Black window mask" -> _mask.png
    var saveActiveDark: Bool { get { d.object(forKey: "saveActiveDark") as? Bool ?? true } set { d.set(newValue, forKey: "saveActiveDark") } }
    var saveInactiveDark: Bool { get { d.object(forKey: "saveInactiveDark") as? Bool ?? true } set { d.set(newValue, forKey: "saveInactiveDark") } }
    var saveMask: Bool { get { d.object(forKey: "saveMask") as? Bool ?? false } set { d.set(newValue, forKey: "saveMask") } }
    var disableShadows: Bool { get { d.object(forKey: "disableShadows") as? Bool ?? false } set { d.set(newValue, forKey: "disableShadows") } }

    // Resize / canvas
    var resizeEnabled: Bool { get { d.object(forKey: "resizeEnabled") as? Bool ?? false } set { d.set(newValue, forKey: "resizeEnabled") } }
    var resizeW: Int { get { d.integer(forKey: "resizeW") != 0 ? d.integer(forKey: "resizeW") : 640 } set { d.set(newValue, forKey: "resizeW") } }
    var resizeH: Int { get { d.integer(forKey: "resizeH") != 0 ? d.integer(forKey: "resizeH") : 480 } set { d.set(newValue, forKey: "resizeH") } }
    var canvasEnabled: Bool { get { d.object(forKey: "canvasEnabled") as? Bool ?? false } set { d.set(newValue, forKey: "canvasEnabled") } }
    var canvasW: Int { get { d.integer(forKey: "canvasW") != 0 ? d.integer(forKey: "canvasW") : 1280 } set { d.set(newValue, forKey: "canvasW") } }
    var canvasH: Int { get { d.integer(forKey: "canvasH") != 0 ? d.integer(forKey: "canvasH") : 720 } set { d.set(newValue, forKey: "canvasH") } }

    // Cursor / delay
    var captureCursor: Bool { get { d.object(forKey: "captureCursor") as? Bool ?? false } set { d.set(newValue, forKey: "captureCursor") } }
    var delayEnabled: Bool { get { d.object(forKey: "delayEnabled") as? Bool ?? false } set { d.set(newValue, forKey: "delayEnabled") } }
    var delaySeconds: Int { get { d.integer(forKey: "delaySeconds") != 0 ? d.integer(forKey: "delaySeconds") : 3 } set { d.set(newValue, forKey: "delaySeconds") } }

    // Crop mode: true = keep window centered, false = remove all empty space
    var keepCentered: Bool { get { d.object(forKey: "keepCentered") as? Bool ?? false } set { d.set(newValue, forKey: "keepCentered") } }

    // Hotkey (default: ⌥⌘S)
    var hotkeyKeyCode: UInt32 { get { d.object(forKey: "hotkeyKeyCode") as? UInt32 ?? 0x01 } set { d.set(newValue, forKey: "hotkeyKeyCode") } }
    var hotkeyModifiers: UInt32 { get { d.object(forKey: "hotkeyModifiers") as? UInt32 ?? (kModOption | kModCmd) } set { d.set(newValue, forKey: "hotkeyModifiers") } }

    var hotkeyDisplay: String {
        var parts: [String] = []
        if hotkeyModifiers & kModControl != 0 { parts.append("Control") }
        if hotkeyModifiers & kModOption != 0 { parts.append("Option") }
        if hotkeyModifiers & kModShift != 0 { parts.append("Shift") }
        if hotkeyModifiers & kModCmd != 0 { parts.append("Command") }
        parts.append(kKeyNames[hotkeyKeyCode] ?? "?")
        return parts.joined(separator: " + ")
    }
}
