//
//  LightingMode.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  The 20 effects, and the off-by-one correction.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// The 20 lighting effects built into the firmware, addressed by opcode 0x13.
///
/// CONFIRMED on hardware 2026-08-19, and cross-checked against the vendor's own
/// English string table (`language/1033.lan`, ids 521–540).
///
/// The subtlety that costs you an afternoon: the vendor UI lists "LED Off"
/// **last**, but on the wire it is **0x00**, and every other effect is its UI
/// position plus one. The published AJAZZ protocol notes elsewhere have this
/// table shifted by one — they put Static at 0x00 and LED Off at 0x13.
///
/// Evidence: sending 0x00 turns the backlight off; 0x04 gives a random twinkle
/// ("Glittering"); 0x06 gives the rainbow blanket ("Colourful"). All three were
/// observed on a physical AK980 V2.
public enum LightingMode: UInt8, CaseIterable, Sendable {
    case off         = 0x00
    case staticColor = 0x01
    case singleOn    = 0x02
    case singleOff   = 0x03
    case glittering  = 0x04
    case fluttering  = 0x05
    case colourful   = 0x06
    case breath      = 0x07
    case spectrum    = 0x08
    case outward     = 0x09
    case scrolling   = 0x0A
    case rolling     = 0x0B
    case rotating    = 0x0C
    case explode     = 0x0D
    case launch      = 0x0E
    case ripples     = 0x0F
    case flowing     = 0x10
    case pulsating   = 0x11
    case tilt        = 0x12
    case shuttle     = 0x13

    /// Matches the vendor's own label, lowercased and hyphenated.
    public var name: String {
        switch self {
        case .off:         return "off"
        case .staticColor: return "static"
        case .singleOn:    return "single-on"
        case .singleOff:   return "single-off"
        case .glittering:  return "glittering"
        case .fluttering:  return "fluttering"
        case .colourful:   return "colourful"
        case .breath:      return "breath"
        case .spectrum:    return "spectrum"
        case .outward:     return "outward"
        case .scrolling:   return "scrolling"
        case .rolling:     return "rolling"
        case .rotating:    return "rotating"
        case .explode:     return "explode"
        case .launch:      return "launch"
        case .ripples:     return "ripples"
        case .flowing:     return "flowing"
        case .pulsating:   return "pulsating"
        case .tilt:        return "tilt"
        case .shuttle:     return "shuttle"
        }
    }

    public var summary: String {
        switch self {
        case .off:         return "backlight off"
        case .staticColor: return "all keys steady in one colour"
        case .singleOn:    return "light only the key you press"
        case .singleOff:   return "extinguish only the key you press"
        case .glittering:  return "random twinkle"
        case .fluttering:  return "drifting pixels"
        case .colourful:   return "rainbow blanket"
        case .breath:      return "fade in and out"
        case .spectrum:    return "colour-cycling rings"
        case .outward:     return "wave outward from centre"
        case .scrolling:   return "horizontal scroll"
        case .rolling:     return "slow rolling glow"
        case .rotating:    return "rotating accents"
        case .explode:     return "burst from the struck key"
        case .launch:      return "trail launched from the struck key"
        case .ripples:     return "ripple from the struck key"
        case .flowing:     return "continuous flow"
        case .pulsating:   return "layered pulse"
        case .tilt:        return "diagonal sweep"
        case .shuttle:     return "shuttle back and forth"
        }
    }

    /// Effects that respond to an explicit colour. The rest generate their own.
    public var usesColor: Bool {
        switch self {
        case .staticColor, .singleOn, .singleOff, .breath, .pulsating: return true
        default: return false
        }
    }

    public static func named(_ text: String) -> LightingMode? {
        let needle = text.lowercased()
        if needle.hasPrefix("0x"), let value = UInt8(needle.dropFirst(2), radix: 16) {
            return LightingMode(rawValue: value)
        }
        if let value = UInt8(needle), let mode = LightingMode(rawValue: value) {
            return mode
        }
        return allCases.first { $0.name == needle }
    }
}
