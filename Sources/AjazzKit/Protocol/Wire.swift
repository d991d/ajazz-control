//
//  Wire.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Opcodes and pure packet builders.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// Wire constants and pure frame builders.
///
/// Provenance is marked on every command:
///   • CONFIRMED  — observed working against physical AK980-family hardware.
///   • DECOMPILE  — derived from Ghidra analysis of the vendor DeviceDriver.exe.
///   • INFERRED   — extrapolated from a sibling command; treat as a hypothesis.
///
/// Nothing here performs I/O, so all of it is unit-testable without a keyboard.
public enum Wire {

    public static let payloadSize = 64
    /// The first *data* byte of most control frames. It looks like a report id
    /// and is named that way in some sources, but the HID report id is 0x00 —
    /// this 0x04 sits at wire byte 1.
    public static let frameMagic: UInt8 = 0x04

    // MARK: Opcodes (wire byte 2 on magic-0x04 frames)

    public enum Op {
        public static let getFirmwareVersion: UInt8 = 0x01
        public static let saveRTC: UInt8 = 0x02          // also "save screen state"
        public static let setKeycode: UInt8 = 0x05
        public static let settingsBatch: UInt8 = 0x07
        public static let setRgbStatic: UInt8 = 0x08
        public static let setRgbEffect: UInt8 = 0x09
        public static let setRgbBuffer: UInt8 = 0x0A
        public static let setRgbBrightness: UInt8 = 0x0B
        public static let setLayer: UInt8 = 0x0C
        public static let uploadMacro: UInt8 = 0x0D
        public static let commitEEPROM: UInt8 = 0x0E
        public static let setRgbMode: UInt8 = 0x13
        public static let startEnvelope: UInt8 = 0x18
        public static let setTime: UInt8 = 0x28
        public static let perKeyRgb: UInt8 = 0x20        // sub 0x01 = battery, sub 0x04 = per-key write
        public static let perKeyReadback: UInt8 = 0xF5
        public static let screenBulkBegin: UInt8 = 0x72
        public static let screenChunkedBegin: UInt8 = 0x7F
        public static let finishEnvelope: UInt8 = 0xF0
    }

    // MARK: - Envelope frames

    /// `00 04 <cmd> …` — the shape of nearly every control frame.
    public static func command(_ opcode: UInt8) -> Frame {
        var frame = Frame()
        frame[1] = frameMagic
        frame[2] = opcode
        return frame
    }

    /// CONFIRMED. Opens a multi-packet transaction.
    public static func envelopeStart() -> Frame { command(Op.startEnvelope) }

    /// CONFIRMED. Commits the transaction.
    public static func envelopeSave() -> Frame { command(Op.saveRTC) }

    /// DECOMPILE. Fifth packet on non-RTC commits (lighting, settings).
    public static func envelopeFinish() -> Frame { command(Op.finishEnvelope) }

    // MARK: - Time sync  (CONFIRMED on AK980 PRO hardware)

    public static func timePreamble() -> Frame {
        var frame = command(Op.setTime)
        frame[9] = 0x01   // "a data block follows, not an ack"
        return frame
    }

    /// Wire: `00 00 01 5A yy mm dd hh mm ss 00 dow … AA 55`
    /// Note byte 1 is 0x00 here, not the usual 0x04 — the 0x5A magic at byte 3
    /// is what the firmware discriminates on.
    /// Binary-coded decimal. Many RTC firmwares store time this way, and a
    /// binary-vs-BCD mismatch is invisible in a decompile but obvious on a panel.
    public static func bcd(_ value: Int) -> UInt8 {
        let clamped = max(0, min(99, value))
        return UInt8((clamped / 10) * 16 + clamped % 10)
    }

    public static func timeData(
        year: Int, month: Int, day: Int,
        hour: Int, minute: Int, second: Int,
        weekday: Int,
        leadingByte: UInt8 = 0x00,
        lcdIndex: UInt8 = 0x01,
        useBCD: Bool = false
    ) -> Frame {
        var frame = Frame()
        let encode: (Int) -> UInt8 = useBCD ? bcd : { UInt8(clamping: $0) }
        frame[1] = leadingByte
        frame[2] = lcdIndex
        frame[3] = 0x5A                       // magic
        let shortYear = max(0, min(99, year - 2000))
        frame[4] = useBCD ? bcd(shortYear)
                          : (year >= 2255 ? 0xFF : UInt8(max(0, min(255, year - 2000))))
        frame[5] = encode(month)
        frame[6] = encode(day)
        frame[7] = encode(hour)
        frame[8] = encode(minute)
        frame[9] = encode(second)
        frame[10] = 0x00
        frame[11] = weekday >= 0 && weekday <= 6 ? UInt8(weekday) : 0   // 0 = Sunday
        frame[63] = 0xAA
        frame[64] = 0x55
        return frame
    }

    public static func timeSyncSequence(from date: Date, calendar: Calendar = .current) -> [Frame] {
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second, .weekday], from: date)
        return [
            envelopeStart(),
            timePreamble(),
            timeData(
                year: parts.year ?? 2000,
                month: parts.month ?? 1,
                day: parts.day ?? 1,
                hour: parts.hour ?? 0,
                minute: parts.minute ?? 0,
                second: parts.second ?? 0,
                // Calendar's weekday is 1-based with Sunday = 1; the firmware wants 0-based.
                weekday: (parts.weekday ?? 1) - 1
            ),
            envelopeSave(),
        ]
    }

    // MARK: - Battery  (CONFIRMED)

    /// Wire: `00 00 20 01 …` — note byte 1 is 0x00, not 0x04. The device stays
    /// silent if the 0x04 magic is present.
    public static func batteryQuery() -> Frame {
        var frame = Frame()
        frame[2] = Op.perKeyRgb   // 0x20
        frame[3] = 0x01           // sub-command: charge level
        return frame
    }

    /// Battery percentage lives at payload byte 3 of the reply.
    public static func parseBattery(_ payload: [UInt8]) -> Int? {
        guard payload.count > 3 else { return nil }
        let percent = Int(payload[3])
        return (0...100).contains(percent) ? percent : nil
    }

    // MARK: - Firmware version  (DECOMPILE)

    public static func firmwareQuery() -> Frame { command(Op.getFirmwareVersion) }

    public static func parseFirmware(_ payload: [UInt8]) -> String? {
        guard payload.count > 4 else { return nil }
        return "\(payload[2]).\(payload[3]).\(payload[4])"
    }

    // MARK: - RGB lighting modes  (DECOMPILE)

    /// The DATA packet of the five-packet lighting envelope.
    ///
    /// CONFIRMED against the vendor binary (`DeviceDriver.exe` fcn.0042b190).
    /// Data packets do **not** carry the 0x04 frame magic — that byte belongs to
    /// command packets only. Here payload byte 0 is the mode id itself:
    ///
    ///     [0] mode  [1] R  [2] G  [3] B
    ///     [8] rainbow  [9] brightness  [10] speed  [11] direction
    ///     [14] 0xAA  [15] 0x55
    ///
    /// We previously shifted [0..3] by one and wrote the trailer backwards, which
    /// is why asking for `static` produced an animated effect: the firmware read
    /// the 0x04 magic as mode 0x04, "Glittering" — a random twinkle.
    public static func rgbModeData(
        mode: LightingMode,
        red: UInt8, green: UInt8, blue: UInt8,
        rainbow: Bool,
        brightness: UInt8,
        speed: UInt8,
        direction: Direction
    ) -> Frame {
        var frame = Frame()
        frame[1] = mode.rawValue
        frame[2] = red
        frame[3] = green
        frame[4] = blue
        frame[9] = rainbow ? 1 : 0
        frame[10] = min(brightness, 5)
        frame[11] = min(speed, 5)
        frame[12] = direction.rawValue
        frame[15] = 0xAA
        frame[16] = 0x55
        return frame
    }

    public static func rgbModeSequence(
        mode: LightingMode,
        red: UInt8 = 0xFF, green: UInt8 = 0xFF, blue: UInt8 = 0xFF,
        rainbow: Bool = false,
        brightness: UInt8 = 5,
        speed: UInt8 = 3,
        direction: Direction = .left
    ) -> [Frame] {
        // The 0x13 command packet carries a 1 at payload byte 8, exactly like the
        // 0x28 time preamble does — a "a data block follows" marker. We were
        // omitting it.
        var modeBegin = command(Op.setRgbMode)
        modeBegin[9] = 0x01
        return [
            envelopeStart(),
            modeBegin,
            rgbModeData(mode: mode, red: red, green: green, blue: blue,
                        rainbow: rainbow, brightness: brightness,
                        speed: speed, direction: direction),
            envelopeSave(),
            envelopeFinish(),
        ]
    }

    /// DECOMPILE. Solid colour for a zone.
    public static func rgbStatic(zone: UInt8, red: UInt8, green: UInt8, blue: UInt8) -> Frame {
        var frame = command(Op.setRgbStatic)
        frame[3] = zone
        frame[4] = red
        frame[5] = green
        frame[6] = blue
        return frame
    }

    /// DECOMPILE. Global brightness, 0…100.
    public static func rgbBrightness(_ value: UInt8) -> Frame {
        var frame = command(Op.setRgbBrightness)
        frame[3] = min(value, 100)
        return frame
    }

    // MARK: - Per-key RGB  (DECOMPILE)

    public enum PerKeyMode: UInt8 {
        case wired = 0x03
        case wireless = 0x08
    }

    /// Header of the three-step per-key upload.
    ///
    /// The mode byte sits at wire byte 9. The reference C++ implementation puts
    /// it at byte 10; its own protocol note disagrees with its code. We follow
    /// the note, and `--perkey-mode-offset` on the CLI lets us test the other.
    public static func perKeyHeader(_ mode: PerKeyMode, modeByteOffset: Int = 9) -> Frame {
        var frame = command(Op.perKeyRgb)
        frame[3] = 0x04          // sub-command: write per-key blob
        frame[modeByteOffset] = mode.rawValue
        return frame
    }

    /// Wired blob: one intensity byte per LED (monochrome).
    /// Wireless blob: four bytes per LED — reserved, R, G, B.
    public static func perKeyBlob(colors: [RGB], wireless: Bool, ledCount: Int) -> [UInt8] {
        if wireless {
            var blob = [UInt8](repeating: 0, count: ledCount * 4)
            for (index, color) in colors.prefix(ledCount).enumerated() {
                blob[index * 4 + 1] = color.red
                blob[index * 4 + 2] = color.green
                blob[index * 4 + 3] = color.blue
            }
            return blob
        } else {
            var blob = [UInt8](repeating: 0, count: ledCount)
            for (index, color) in colors.prefix(ledCount).enumerated() {
                blob[index] = color.intensity
            }
            return blob
        }
    }

    /// The blob goes out as bare 64-byte feature reports with no opcode framing;
    /// context comes entirely from the header sent first.
    public static func chunkBlob(_ blob: [UInt8]) -> [Frame] {
        stride(from: 0, to: blob.count, by: 64).map { offset in
            let slice = Array(blob[offset..<min(offset + 64, blob.count)])
            return Frame(bytes: [0x00] + slice)
        }
    }

    // MARK: - Key remap  (DECOMPILE)

    public static func setKeycode(layer: UInt8, row: UInt8, column: UInt8, keycode: UInt16) -> Frame {
        var frame = command(Op.setKeycode)
        frame[3] = layer
        frame[4] = row
        frame[5] = column
        frame[6] = UInt8(truncatingIfNeeded: keycode >> 8)
        frame[7] = UInt8(truncatingIfNeeded: keycode)
        return frame
    }

    public static func setLayer(_ index: UInt8) -> Frame {
        var frame = command(Op.setLayer)
        frame[3] = index
        return frame
    }

    public static func commitEEPROM() -> Frame { command(Op.commitEEPROM) }

    // MARK: - Macros  (DECOMPILE)

    /// Macro payloads go out in 56-byte slices.
    public static func macroChunks(slot: UInt8, data: [UInt8]) -> [Frame] {
        stride(from: 0, to: max(data.count, 1), by: 56).map { offset in
            let slice = Array(data[offset..<min(offset + 56, data.count)])
            var frame = command(Op.uploadMacro)
            frame[3] = slot
            frame[4] = UInt8(truncatingIfNeeded: offset >> 8)
            frame[5] = UInt8(truncatingIfNeeded: offset)
            frame[6] = UInt8(slice.count)
            for (i, byte) in slice.enumerated() { frame[7 + i] = byte }
            return frame
        }
    }

    // MARK: - Settings batch  (DECOMPILE)

    public static func settingsBatch(
        disableWinKey: Bool,
        disableAltF4: Bool,
        disableAltTab: Bool,
        fnLayerToggle: Bool,
        sleepMinutes: UInt8,
        keyResponseLevel: UInt8
    ) -> [Frame] {
        var data = command(Op.settingsBatch)
        data[3] = 0x10                    // sub-command: save batch
        data[7] = disableWinKey ? 1 : 0
        data[8] = disableAltF4 ? 1 : 0
        data[9] = disableAltTab ? 1 : 0
        data[10] = fnLayerToggle ? 1 : 0
        data[11] = sleepMinutes           // vendor enum: 0, 1, 3, 5, 10, 30
        data[13] = max(1, min(5, keyResponseLevel == 0 ? 3 : keyResponseLevel))
        data[19] = 0xAA
        data[20] = 0x55
        return [envelopeStart(), data, envelopeSave(), envelopeFinish()]
    }
}

public struct RGB: Equatable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Rec. 601 luma, used for the wired per-key path which is intensity-only.
    public var intensity: UInt8 {
        // Split out deliberately: as a single expression this defeats the
        // type checker's inference budget and fails to compile.
        let weightedRed: Int = 299 * Int(red)
        let weightedGreen: Int = 587 * Int(green)
        let weightedBlue: Int = 114 * Int(blue)
        let luma: Int = (weightedRed + weightedGreen + weightedBlue) / 1000
        return UInt8(min(255, luma))
    }

    public static let off = RGB(red: 0, green: 0, blue: 0)

    /// Parse `#RRGGBB`, `RRGGBB`, or a handful of names.
    public init?(hex string: String) {
        let named: [String: (UInt8, UInt8, UInt8)] = [
            "red": (255, 0, 0), "green": (0, 255, 0), "blue": (0, 0, 255),
            "white": (255, 255, 255), "black": (0, 0, 0), "off": (0, 0, 0),
            "cyan": (0, 255, 255), "magenta": (255, 0, 255), "yellow": (255, 255, 0),
            "orange": (255, 128, 0), "purple": (160, 0, 255), "pink": (255, 105, 180),
        ]
        if let match = named[string.lowercased()] {
            self.init(red: match.0, green: match.1, blue: match.2)
            return
        }
        var text = string
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            red: UInt8((value >> 16) & 0xFF),
            green: UInt8((value >> 8) & 0xFF),
            blue: UInt8(value & 0xFF)
        )
    }
}

public enum Direction: UInt8, CaseIterable, Sendable {
    case left = 0, down = 1, up = 2, right = 3
}
