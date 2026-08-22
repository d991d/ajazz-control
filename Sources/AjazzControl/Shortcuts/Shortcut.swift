//
//  Shortcut.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  A key combination bound to something the Mac should do.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Identifiable, Equatable {

    /// What pressing the combination does.
    ///
    /// Deliberately not "run any shell command". These three cover the cases
    /// people actually want from a macro key, and AppleScript reaches the rest
    /// through `do shell script` if you really need it — with the difference
    /// that you had to write it on purpose.
    enum Action: Codable, Equatable {
        case launchApp(path: String)
        case open(target: String)
        case appleScript(source: String)
        case media(command: MediaCommand)
        case keyboardStatus

        var summary: String {
            switch self {
            case let .launchApp(path):
                return (path as NSString).lastPathComponent
                    .replacingOccurrences(of: ".app", with: "")
            case let .open(target):
                return target
            case let .appleScript(source):
                let line = source.split(separator: "\n").first.map(String.init) ?? "script"
                return line.count > 44 ? String(line.prefix(44)) + "…" : line
            case let .media(command):
                return command.title
            case .keyboardStatus:
                return "Show status on the keyboard"
            }
        }

        var symbol: String {
            switch self {
            case .launchApp:   return "app.badge"
            case .open:        return "arrow.up.forward.square"
            case .appleScript: return "applescript"
            case let .media(command): return command.symbol
            case .keyboardStatus: return "info.circle"
            }
        }

        var label: String {
            switch self {
            case .launchApp:   return "Open app"
            case .open:        return "Open"
            case .appleScript: return "AppleScript"
            case .media:       return "Music"
            case .keyboardStatus: return "Keyboard status"
            }
        }
    }

    /// Transport controls, aimed at whichever player is actually going.
    enum MediaCommand: String, Codable, CaseIterable, Identifiable {
        case playPause
        case next
        case previous

        var id: String { rawValue }

        var title: String {
            switch self {
            case .playPause: return "Play / Pause"
            case .next:      return "Next track"
            case .previous:  return "Previous track"
            }
        }

        var symbol: String {
            switch self {
            case .playPause: return "playpause.fill"
            case .next:      return "forward.end.fill"
            case .previous:  return "backward.end.fill"
            }
        }

        /// The verb is spelled the same in both apps' dictionaries, which is the
        /// only reason one script can drive either.
        var verb: String {
            switch self {
            case .playPause: return "playpause"
            case .next:      return "next track"
            case .previous:  return "previous track"
            }
        }
    }

    var id = UUID()
    var name = ""
    /// Virtual key code, as NSEvent and Carbon both understand it.
    var keyCode: UInt32 = 0
    /// Carbon modifier mask — cmdKey, optionKey, controlKey, shiftKey.
    var modifiers: UInt32 = 0
    var action: Action = .launchApp(path: "")
    var enabled = true

    /// True when there is actually a key to listen for.
    var isBound: Bool { keyCode != 0 || modifiers != 0 }

    var displayName: String {
        name.isEmpty ? action.summary : name
    }

    // MARK: - Describing the combination

    /// "⌃⌥F13", the way macOS writes it everywhere else.
    var keyDescription: String {
        guard isBound else { return "not set" }
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey)  != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey)   != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey)     != 0 { text += "⌘" }
        return text + Shortcut.keyName(for: keyCode)
    }

    /// Virtual key codes are a fixed hardware table, not a character map, so
    /// there is no way around writing the interesting ones out.
    static func keyName(for code: UInt32) -> String {
        if let named = namedKeys[Int(code)] { return named }
        if let character = characterKeys[Int(code)] { return character }
        return "Key \(code)"
    }

    private static let namedKeys: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫",
        kVK_Escape: "⎋", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_LeftArrow: "←",
        kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
        kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12",
        // F13 upward is the interesting range: macOS ignores these by default,
        // so a remapped AK980 key sending one collides with nothing.
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16",
        kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    private static let characterKeys: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
        kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
        kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
        kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
        kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_Slash: "/",
        kVK_ANSI_Period: ".", kVK_ANSI_Comma: ",", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Quote: "'", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\",
        kVK_ANSI_Grave: "`",
    ]

    /// NSEvent's flags translated into what Carbon's hot-key API expects.
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        if flags.contains(.option)  { carbon |= UInt32(optionKey) }
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.shift)   { carbon |= UInt32(shiftKey) }
        return carbon
    }
}
