//
//  TimeVariant.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Clock packets, wired and 2.4 GHz.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// Candidate encodings for the RTC write.
///
/// The four-packet `0x18 / 0x28 / data / 0x02` sequence is documented as
/// hardware-confirmed on the AK980 PRO, and the bytes we send decode correctly,
/// yet the V2's clock does not move. Rather than guess one change at a time,
/// each plausible difference is expressed here as a variant so a single sweep
/// can distinguish them on the panel.
///
/// Each variant writes a **distinct hour and day**, so the screen itself reports
/// which one the firmware accepted — no read-back required, which matters
/// because this device does not appear to answer queries at all.
public enum TimeVariant: Int, CaseIterable {
    case baseline = 1
    case withFinish = 2
    case bcd = 3
    case dataMagic04 = 4
    case lcdIndexZero = 5
    case lcdOpcode0C = 6
    case dataOnly = 7
    case outputReports = 8

    public var name: String {
        switch self {
        case .baseline:       return "baseline 4-packet"
        case .withFinish:     return "5-packet, with 0xF0 finish"
        case .bcd:            return "BCD-encoded fields"
        case .dataMagic04:    return "data packet leads with 0x04"
        case .lcdIndexZero:   return "LCD index 0 instead of 1"
        case .lcdOpcode0C:    return "LCD variant opcode 0x0C sub 0x10"
        case .dataOnly:       return "bare data packet, no envelope"
        case .outputReports:  return "baseline sent as output reports"
        }
    }

    public var rationale: String {
        switch self {
        case .baseline:
            return "what the documentation says works on the PRO"
        case .withFinish:
            return "lighting needs the 0xF0 terminator; maybe the RTC does too"
        case .bcd:
            return "a binary/BCD mismatch is invisible in a decompile"
        case .dataMagic04:
            return "every other command leads with 0x04; only this one is said not to"
        case .lcdIndexZero:
            return "the 1-based LCD index is an assumption"
        case .lcdOpcode0C:
            return "the vendor binary carries an unused LCD-specific time opcode"
        case .dataOnly:
            return "the envelope may be unnecessary and may even reset state"
        case .outputReports:
            return "0xFF13 declares output reports too; maybe the RTC listens there"
        }
    }

    public var usesOutputReports: Bool { self == .outputReports }

    /// The hour this variant writes. Reading the panel afterwards identifies it.
    public var probeHour: Int { rawValue }
    /// The day of month this variant writes, offset so it cannot be confused
    /// with the hour.
    public var probeDay: Int { rawValue + 10 }

    public func frames(minute: Int = 11, second: Int = 0) -> [Frame] {
        let hour = probeHour
        let day = probeDay
        let month = 6
        let year = 2026
        let weekday = 3

        func data(leading: UInt8 = 0x00, lcd: UInt8 = 0x01, bcd: Bool = false) -> Frame {
            Wire.timeData(year: year, month: month, day: day,
                          hour: hour, minute: minute, second: second,
                          weekday: weekday,
                          leadingByte: leading, lcdIndex: lcd, useBCD: bcd)
        }

        switch self {
        case .baseline, .outputReports:
            return [Wire.envelopeStart(), Wire.timePreamble(), data(), Wire.envelopeSave()]
        case .withFinish:
            return [Wire.envelopeStart(), Wire.timePreamble(), data(),
                    Wire.envelopeSave(), Wire.envelopeFinish()]
        case .bcd:
            return [Wire.envelopeStart(), Wire.timePreamble(), data(bcd: true),
                    Wire.envelopeSave()]
        case .dataMagic04:
            return [Wire.envelopeStart(), Wire.timePreamble(), data(leading: 0x04),
                    Wire.envelopeSave()]
        case .lcdIndexZero:
            return [Wire.envelopeStart(), Wire.timePreamble(), data(lcd: 0x00),
                    Wire.envelopeSave()]
        case .lcdOpcode0C:
            var preamble = Wire.command(0x0C)
            preamble[3] = 0x10
            return [Wire.envelopeStart(), preamble, data(), Wire.envelopeSave(),
                    Wire.envelopeFinish()]
        case .dataOnly:
            return [data()]
        }
    }
}
