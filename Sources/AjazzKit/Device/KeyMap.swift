//
//  KeyMap.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  The 97-key layout, from the vendor's own XML.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// The AK980 V2's physical key map.
///
/// Generated from the vendor software's own `layouts/rgb-keyboard.xml`, so the
/// row/column matrix positions, HID usage codes and LED indices are the ones the
/// firmware itself uses — not a reconstruction.
///
/// 97 keys on a 6 x 19 matrix. `lightIndex` is sparse (1...123): the LED strip
/// has gaps where the layout has none, which is why the per-key buffer is larger
/// than the key count.
public struct KeyDefinition: Equatable {
    public let name: String
    /// HID usage code in the keyboard page, e.g. 0x29 for Escape.
    public let usage: UInt16
    public let keyIndex: Int
    public let lightIndex: Int
    public let row: Int
    public let column: Int
    /// True when the vendor UI refuses to remap this key on the Fn layer.
    public let fnLayerLocked: Bool
}

private func K(_ name: String, _ usage: UInt16, _ keyIndex: Int,
               _ lightIndex: Int, _ row: Int, _ column: Int,
               _ fnLocked: Bool) -> KeyDefinition {
    KeyDefinition(name: name, usage: usage, keyIndex: keyIndex,
                  lightIndex: lightIndex, row: row, column: column,
                  fnLayerLocked: fnLocked)
}

public enum AK980Layout {
    public static let rows = 6
    public static let columns = 19

    /// Highest LED index plus one - the size a per-key buffer must cover.
    public static var ledSlots: Int { (keys.map(\.lightIndex).max() ?? 0) + 1 }

    public static func key(named name: String) -> KeyDefinition? {
        keys.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public static func key(row: Int, column: Int) -> KeyDefinition? {
        keys.first { $0.row == row && $0.column == column }
    }

    public static let keys: [KeyDefinition] = [
        K("Esc", 0x29, 1, 1, 0, 0, false),
        K("F1", 0x3a, 2, 2, 0, 1, false),
        K("F2", 0x3b, 3, 3, 0, 2, false),
        K("F3", 0x3c, 4, 4, 0, 3, false),
        K("F4", 0x3d, 5, 5, 0, 4, false),
        K("F5", 0x3e, 6, 6, 0, 5, false),
        K("F6", 0x3f, 7, 7, 0, 6, false),
        K("F7", 0x40, 8, 8, 0, 7, false),
        K("F8", 0x41, 9, 9, 0, 8, false),
        K("F9", 0x42, 10, 10, 0, 9, false),
        K("F10", 0x43, 11, 11, 0, 10, false),
        K("F11", 0x44, 12, 12, 0, 11, false),
        K("F12", 0x45, 13, 13, 0, 12, false),
        K("del", 0x4c, 119, 119, 0, 14, false),
        K("~`", 0x35, 19, 19, 1, 0, false),
        K("!1", 0x1e, 20, 20, 1, 1, false),
        K("@2", 0x1f, 21, 21, 1, 2, false),
        K("#3", 0x20, 22, 22, 1, 3, false),
        K("$4", 0x21, 23, 23, 1, 4, false),
        K("%5", 0x22, 24, 24, 1, 5, false),
        K("^6", 0x23, 25, 25, 1, 6, false),
        K("&amp;7", 0x24, 26, 26, 1, 7, false),
        K("*8", 0x25, 27, 27, 1, 8, false),
        K("(9", 0x26, 28, 28, 1, 9, false),
        K(")0", 0x27, 29, 29, 1, 10, false),
        K("_-", 0x2d, 30, 30, 1, 11, false),
        K("+=", 0x2e, 31, 31, 1, 12, false),
        K("Backspace", 0x2a, 103, 103, 1, 13, false),
        K("home", 0x4a, 117, 117, 1, 14, false),
        K("Num", 0x53, 32, 32, 1, 15, false),
        K("//", 0x54, 33, 33, 1, 16, false),
        K("*", 0x55, 34, 34, 1, 17, false),
        K("-", 0x56, 122, 122, 1, 18, false),
        K("Tab", 0x2b, 37, 37, 2, 0, false),
        K("Q", 0x14, 38, 38, 2, 1, false),
        K("W", 0x1a, 39, 39, 2, 2, false),
        K("E", 0x8, 40, 40, 2, 3, false),
        K("R", 0x15, 41, 41, 2, 4, false),
        K("T", 0x17, 42, 42, 2, 5, false),
        K("Y", 0x1c, 43, 43, 2, 6, false),
        K("U", 0x18, 44, 44, 2, 7, false),
        K("I", 0xc, 45, 45, 2, 8, false),
        K("O", 0x12, 46, 46, 2, 9, false),
        K("P", 0x13, 47, 47, 2, 10, false),
        K("{[", 0x2f, 48, 48, 2, 11, false),
        K("}}", 0x30, 49, 49, 2, 12, false),
        K("|\\", 0x31, 67, 67, 2, 13, false),
        K("page up", 0x4b, 118, 118, 2, 14, false),
        K("7", 0x5f, 50, 50, 2, 15, false),
        K("8", 0x60, 51, 51, 2, 16, false),
        K("9", 0x61, 52, 52, 2, 17, false),
        K("+", 0x57, 123, 123, 2, 18, false),
        K("CapsLock", 0x39, 55, 55, 3, 0, false),
        K("A", 0x4, 56, 56, 3, 1, false),
        K("S", 0x16, 57, 57, 3, 2, false),
        K("D", 0x7, 58, 58, 3, 3, false),
        K("F", 0x9, 59, 59, 3, 4, false),
        K("G", 0xa, 60, 60, 3, 5, false),
        K("H", 0xb, 61, 61, 3, 6, false),
        K("J", 0xd, 62, 62, 3, 7, false),
        K("K", 0xe, 63, 63, 3, 8, false),
        K("L", 0xf, 64, 64, 3, 9, false),
        K(":;", 0x33, 65, 65, 3, 10, false),
        K("&quot;&apos;", 0x34, 66, 66, 3, 11, false),
        K("Enter", 0x28, 85, 85, 3, 13, false),
        K("page down", 0x4e, 121, 121, 3, 14, false),
        K("4", 0x5c, 68, 68, 3, 15, false),
        K("5", 0x5d, 69, 69, 3, 16, false),
        K("6", 0x5e, 70, 70, 3, 17, false),
        K("Shift_L", 0xe1, 73, 73, 4, 0, false),
        K("Z", 0x1d, 74, 74, 4, 2, false),
        K("X", 0x1b, 75, 75, 4, 3, false),
        K("C", 0x6, 76, 76, 4, 4, false),
        K("V", 0x19, 77, 77, 4, 5, false),
        K("B", 0x5, 78, 78, 4, 6, false),
        K("N", 0x11, 79, 79, 4, 7, false),
        K("M", 0x10, 80, 80, 4, 8, false),
        K(",&lt;", 0x36, 81, 81, 4, 9, false),
        K(".&gt;", 0x37, 82, 82, 4, 10, false),
        K("/?", 0x38, 83, 83, 4, 11, false),
        K("Shift_R", 0xe5, 84, 84, 4, 12, false),
        K("↑", 0x52, 101, 101, 4, 13, false),
        K("1", 0x59, 86, 86, 4, 15, false),
        K("2", 0x5a, 87, 87, 4, 16, false),
        K("3", 0x5b, 88, 88, 4, 17, false),
        K("Enter", 0x58, 106, 106, 4, 18, false),
        K("Ctrl_L", 0xe0, 91, 91, 5, 0, false),
        K("Win_L", 0xe3, 92, 92, 5, 1, false),
        K("Alt_L", 0xe2, 93, 93, 5, 2, false),
        K("Space", 0x2c, 94, 94, 5, 6, false),
        K("Fn", 0xAF, 96, 96, 5, 10, false),
        K("Ctrl_R", 0xE4, 98, 98, 5, 11, false),
        K("←", 0x50, 99, 99, 5, 12, false),
        K("↓", 0x51, 100, 100, 5, 13, false),
        K("→", 0x4f, 102, 102, 5, 14, false),
        K("0", 0x62, 104, 104, 5, 15, false),
        K(".", 0x63, 105, 105, 5, 17, false),
    ]
}
