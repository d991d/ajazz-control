//
//  ProtocolTests.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Packet builders checked against known-good bytes.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import XCTest
@testable import AjazzKit

/// These lock in the byte layouts so a refactor cannot silently move an offset.
/// Expected values are transcribed from the protocol notes, not from our own
/// builders — otherwise the test would only prove the code equals itself.
final class ProtocolTests: XCTestCase {

    func testFrameIsWireSized() {
        XCTAssertEqual(Frame().bytes.count, 65)
        XCTAssertEqual(Frame().payload.count, 64)
    }

    func testCommandFrameShape() {
        let frame = Wire.command(0x18)
        XCTAssertEqual(frame[0], 0x00, "HID report id is unnumbered")
        XCTAssertEqual(frame[1], 0x04, "frame magic")
        XCTAssertEqual(frame[2], 0x18, "opcode")
    }

    func testTimeDataLayout() {
        // 2026-08-19 is a Wednesday -> weekday 3 with Sunday = 0.
        let frame = Wire.timeData(year: 2026, month: 8, day: 19,
                                      hour: 14, minute: 30, second: 5, weekday: 3)
        XCTAssertEqual(frame[1], 0x00)
        XCTAssertEqual(frame[2], 0x01)
        XCTAssertEqual(frame[3], 0x5A)
        XCTAssertEqual(frame[4], 26)
        XCTAssertEqual(frame[5], 8)
        XCTAssertEqual(frame[6], 19)
        XCTAssertEqual(frame[7], 14)
        XCTAssertEqual(frame[8], 30)
        XCTAssertEqual(frame[9], 5)
        XCTAssertEqual(frame[11], 3)
        XCTAssertEqual(frame[63], 0xAA)
        XCTAssertEqual(frame[64], 0x55)
    }

    func testTimeYearSaturates() {
        XCTAssertEqual(Wire.timeData(year: 1970, month: 1, day: 1, hour: 0,
                                         minute: 0, second: 0, weekday: 0)[4], 0)
        XCTAssertEqual(Wire.timeData(year: 2300, month: 1, day: 1, hour: 0,
                                         minute: 0, second: 0, weekday: 0)[4], 0xFF)
    }

    func testTimeSequenceIsFourPackets() {
        let frames = Wire.timeSyncSequence(from: Date())
        XCTAssertEqual(frames.count, 4)
        XCTAssertEqual(frames[0][2], Wire.Op.startEnvelope)
        XCTAssertEqual(frames[1][2], Wire.Op.setTime)
        XCTAssertEqual(frames[1][9], 0x01)
        XCTAssertEqual(frames[3][2], Wire.Op.saveRTC)
    }

    func testBatteryQueryOmitsFrameMagic() {
        // Hardware-confirmed: the device stays silent if byte 1 carries 0x04.
        let frame = Wire.batteryQuery()
        XCTAssertEqual(frame[1], 0x00)
        XCTAssertEqual(frame[2], 0x20)
        XCTAssertEqual(frame[3], 0x01)
    }

    func testBatteryParsingRejectsNonsense() {
        var payload = [UInt8](repeating: 0, count: 64)
        payload[3] = 87
        XCTAssertEqual(Wire.parseBattery(payload), 87)
        payload[3] = 200
        XCTAssertNil(Wire.parseBattery(payload))
        XCTAssertNil(Wire.parseBattery([0, 1]))
    }

    /// Transcribed from the vendor binary (fcn.0042b190), not from our builder.
    /// Data packets carry no 0x04 magic: payload byte 0 is the mode itself.
    ///
    /// `breath` is 0x07, not the 0x06 this once asserted. The Windows UI lists
    /// "LED Off" last, which makes every effect look one lower than it is; on
    /// the wire Off is 0x00 and the rest shift up. Confirmed on hardware.
    func testLightingDataLayout() {
        let frame = Wire.rgbModeData(mode: .breath, red: 0x11, green: 0x22, blue: 0x33,
                                     rainbow: true, brightness: 9, speed: 9, direction: .up)
        XCTAssertEqual(frame[1], 0x07, "mode id sits at payload byte 0, not the frame magic")
        XCTAssertEqual(frame[2], 0x11, "red")
        XCTAssertEqual(frame[3], 0x22, "green")
        XCTAssertEqual(frame[4], 0x33, "blue")
        XCTAssertEqual(frame[5], 0x00, "nothing follows blue")
        XCTAssertEqual(frame[9], 1)
        XCTAssertEqual(frame[10], 5, "brightness clamps at 5")
        XCTAssertEqual(frame[11], 5, "speed clamps at 5")
        XCTAssertEqual(frame[12], 2)
        XCTAssertEqual(frame[15], 0xAA, "trailer is AA then 55, not 55 then AA")
        XCTAssertEqual(frame[16], 0x55)
    }

    func testLightingSequenceIsFivePackets() {
        let frames = Wire.rgbModeSequence(mode: .rotating, red: 0, green: 0, blue: 0)
        XCTAssertEqual(frames.count, 5)
        XCTAssertEqual(frames[0][2], Wire.Op.startEnvelope)
        XCTAssertEqual(frames[1][2], Wire.Op.setRgbMode)
        XCTAssertEqual(frames[1][9], 0x01, "0x13 carries the data-follows marker")
        XCTAssertEqual(frames[2][1], LightingMode.rotating.rawValue)
        XCTAssertEqual(frames[3][2], Wire.Op.saveRTC)
        XCTAssertEqual(frames[4][2], Wire.Op.finishEnvelope)
    }

    /// The time-data packet was checked byte-for-byte against fcn.00423920 (the
    /// USB path) and matches exactly. Locking it in so nobody "fixes" it later.
    func testTimeDataMatchesVendorBinary() {
        let frame = Wire.timeData(year: 2026, month: 8, day: 19,
                                  hour: 14, minute: 30, second: 5, weekday: 3)
        let payload = frame.payload
        XCTAssertEqual(payload[0], 0x00)
        XCTAssertEqual(payload[1], 0x01, "LCD index, 1-based")
        XCTAssertEqual(payload[2], 0x5A)
        XCTAssertEqual(payload[3], 26)
        XCTAssertEqual(payload[4], 8)
        XCTAssertEqual(payload[5], 19)
        XCTAssertEqual(payload[6], 14)
        XCTAssertEqual(payload[7], 30)
        XCTAssertEqual(payload[8], 5)
        XCTAssertEqual(payload[9], 0)
        XCTAssertEqual(payload[10], 3)
        XCTAssertEqual(payload[62], 0xAA)
        XCTAssertEqual(payload[63], 0x55)
    }

    func testSettingsBatchTrailer() {
        let frames = Wire.settingsBatch(disableWinKey: true, disableAltF4: false,
                                            disableAltTab: true, fnLayerToggle: true,
                                            sleepMinutes: 10, keyResponseLevel: 0)
        let data = frames[1]
        XCTAssertEqual(data[2], 0x07)
        XCTAssertEqual(data[3], 0x10)
        XCTAssertEqual(data[7], 1)
        XCTAssertEqual(data[8], 0)
        XCTAssertEqual(data[9], 1)
        XCTAssertEqual(data[10], 1)
        XCTAssertEqual(data[11], 10)
        XCTAssertEqual(data[13], 3, "zero response level falls back to the vendor default")
        XCTAssertEqual(data[19], 0xAA)
        XCTAssertEqual(data[20], 0x55)
    }

    func testKeycodeIsBigEndian() {
        let frame = Wire.setKeycode(layer: 1, row: 2, column: 3, keycode: 0xABCD)
        XCTAssertEqual(frame[3], 1)
        XCTAssertEqual(frame[4], 2)
        XCTAssertEqual(frame[5], 3)
        XCTAssertEqual(frame[6], 0xAB)
        XCTAssertEqual(frame[7], 0xCD)
    }

    func testPerKeyWirelessBlobLayout() {
        let colors = [RGB(red: 1, green: 2, blue: 3), RGB(red: 4, green: 5, blue: 6)]
        let blob = Wire.perKeyBlob(colors: colors, wireless: true, ledCount: 3)
        XCTAssertEqual(blob.count, 12)
        XCTAssertEqual(Array(blob[0..<8]), [0, 1, 2, 3, 0, 4, 5, 6])
        XCTAssertEqual(Array(blob[8..<12]), [0, 0, 0, 0], "unset LEDs stay dark")
    }

    func testBlobChunksCarryNoOpcode() {
        let blob = [UInt8](repeating: 0xAB, count: 130)
        let frames = Wire.chunkBlob(blob)
        XCTAssertEqual(frames.count, 3)
        XCTAssertEqual(frames[0][0], 0x00)
        XCTAssertEqual(frames[0][1], 0xAB, "first payload byte is data, not an opcode")
        XCTAssertEqual(frames[2][3], 0x00, "short final chunk is zero-padded")
    }

    func testMacroChunkOffsets() {
        let frames = Wire.macroChunks(slot: 2, data: [UInt8](repeating: 7, count: 120))
        XCTAssertEqual(frames.count, 3)
        XCTAssertEqual(frames[1][3], 2)
        XCTAssertEqual(frames[1][4], 0x00)
        XCTAssertEqual(frames[1][5], 56)
        XCTAssertEqual(frames[1][6], 56)
        XCTAssertEqual(frames[2][6], 8, "trailing chunk reports its real length")
    }
}

final class TFTTests: XCTestCase {

    func testChunkIndexEncodingRoundTrips() {
        for index in [0, 1, 255, 256, 65_535, 65_536, 324_099] {
            let frame = TFT.chunkedPayload(index: index, bytes: ArraySlice<UInt8>())
            XCTAssertEqual(frame[1] & 0x80, 0x80, "chunk marker must be set")
            let decoded = Int(frame[2]) | (Int(frame[3]) << 8) | (Int(frame[1] & 0x7F) << 16)
            XCTAssertEqual(decoded, index)
        }
    }

    func testHeaderCarries24BitChunkCount() {
        let frame = TFT.chunkedHeader(totalChunks: 0x012345)
        XCTAssertEqual(frame[1], 0x7F)
        XCTAssertEqual(frame[2], 0x03)
        XCTAssertEqual(frame[4], 0, "LCD index goes in as-is, not +1")
        XCTAssertEqual(frame[5], 0x45)
        XCTAssertEqual(frame[6], 0x23)
        XCTAssertEqual(frame[7], 0x01)
    }

    func testChecksumIsSumOfEveryOtherByte() {
        var frame = Frame()
        frame[1] = 0x10
        frame[2] = 0x20
        frame.stampChecksum()
        XCTAssertEqual(frame[32], 0x30)
    }

    func testRGB565EncodingSize() {
        let geometry = TFT.Geometry()
        let rgba = [UInt8](repeating: 0xFF, count: 4 * 4 * 4)
        let encoded = TFT.encodeRGB565(rgba: rgba, sourceWidth: 4, sourceHeight: 4, geometry: geometry)
        XCTAssertEqual(encoded.count, geometry.frameBytes)
        XCTAssertEqual(encoded[0], 0xFF, "white is 0xFFFF in RGB565")
        XCTAssertEqual(encoded[1], 0xFF)
    }

    func testRGB565ByteOrderIsSwitchable() {
        let rgba: [UInt8] = [0xFF, 0x00, 0x00, 0xFF]   // pure red -> 0xF800
        // Byte order is explicit on both sides: the default is little-endian,
        // so asking for big-endian has to be spelled out.
        let big = TFT.encodeRGB565(rgba: rgba, sourceWidth: 1, sourceHeight: 1,
                                   geometry: TFT.Geometry(width: 1, height: 1, bigEndian: true))
        XCTAssertEqual(Array(big.prefix(2)), [0xF8, 0x00])
        let little = TFT.encodeRGB565(rgba: rgba, sourceWidth: 1, sourceHeight: 1,
                                      geometry: TFT.Geometry(width: 1, height: 1, bigEndian: false))
        XCTAssertEqual(Array(little.prefix(2)), [0x00, 0xF8])
    }

    /// Hardware-confirmed geometry.
    ///
    /// This test previously asserted a portrait 135x240 framebuffer with the
    /// picture written rotated and no pixel header. All three were wrong — they
    /// date from the period when uploads came out doubled and we blamed the
    /// pixel arrangement. The real cause was stale panel state that a power
    /// cycle cleared, and plain landscape 240x135 with a 256-byte header
    /// renders correctly.
    func testConfirmedPanelGeometry() {
        let g = TFT.Geometry()
        XCTAssertEqual(g.width, 240, "framebuffer row width")
        XCTAssertEqual(g.height, 135, "framebuffer rows")
        XCTAssertEqual(g.visualWidth, 240, "landscape as viewed")
        XCTAssertEqual(g.visualHeight, 135)
        XCTAssertEqual(g.pixelHeaderBytes, 256, "frame table precedes the pixels")
        XCTAssertFalse(g.bigEndian, "little-endian confirmed on hardware")
        XCTAssertEqual(g.frameBytes, 64_800)
    }

    /// The picture is written straight through, row-major, with no rearranging:
    /// the left edge of the source is the left edge of the framebuffer.
    func testLandscapeSourceMapsStraightThrough() {
        let g = TFT.Geometry()
        // 2x1 source: left pixel red, right pixel blue.
        let rgba: [UInt8] = [255, 0, 0, 255,  0, 0, 255, 255]
        let out = TFT.encodeRGB565(rgba: rgba, sourceWidth: 2, sourceHeight: 1, geometry: g)
        XCTAssertEqual(out.count, g.frameBytes)
        func pixel(_ px: Int, _ py: Int) -> UInt16 {
            let i = (py * g.width + px) * 2
            return UInt16(out[i]) | (UInt16(out[i + 1]) << 8)   // little-endian
        }
        XCTAssertEqual(pixel(0, 0), 0xF800, "the left edge stays on the left")
        XCTAssertEqual(pixel(g.width - 1, 0), 0x001F, "the right edge stays on the right")
    }

    /// One delay byte holds at most 510 ms, so a longer dwell has to become
    /// repeated frames rather than silently clamping.
    func testLongDwellBecomesRepeatedFrames() {
        let red = DecodedFrame(rgba: [255, 0, 0, 255], width: 1, height: 1,
                               delayMilliseconds: 6000)
        let blue = DecodedFrame(rgba: [0, 0, 255, 255], width: 1, height: 1,
                                delayMilliseconds: 6000)

        let expanded = TFT.expandForDwell([red, blue], maxFrames: 24)
        XCTAssertEqual(expanded.count, 24, "six seconds each needs twelve frames each")
        for frame in expanded {
            XCTAssertLessThanOrEqual(frame.delayMilliseconds, TFT.maxFrameDelayMilliseconds)
        }
        let total = expanded.reduce(0) { $0 + $1.delayMilliseconds }
        XCTAssertEqual(total, 12_000, "the whole loop still lasts twelve seconds")

        // Over budget: every card shrinks together rather than any being dropped.
        let four = TFT.expandForDwell([red, blue, red, blue], maxFrames: 24)
        XCTAssertEqual(four.count, 24)

        // A still is one frame and must stay one frame.
        let still = DecodedFrame(rgba: [0, 0, 0, 255], width: 1, height: 1,
                                 delayMilliseconds: 0)
        XCTAssertEqual(TFT.expandForDwell([still], maxFrames: 24).count, 1)
    }

    /// 0xFF is the frame table's padding byte, so no real frame may encode to
    /// it — a delay that did was read as "no frame here" and tore the panel.
    func testDelayNeverCollidesWithThePaddingByte() {
        let geometry = TFT.Geometry(width: 1, height: 1, pixelHeaderBytes: 8)
        let stream = TFT.buildStream(frames: [[0, 0], [0, 0]],
                                     delaysMilliseconds: [10_000, 600],
                                     geometry: geometry)
        XCTAssertEqual(stream[1], TFT.maxFrameDelayByte, "a huge delay clamps to 254")
        XCTAssertNotEqual(stream[1], 0xFF)
        XCTAssertNotEqual(stream[2], 0xFF)
        XCTAssertEqual(TFT.maxFrameDelayMilliseconds, 508)
    }

    func testHeaderRegionCarriesFrameCountAndDelays() {
        let geometry = TFT.Geometry(width: 2, height: 1, pixelHeaderBytes: 8)
        let stream = TFT.buildStream(frames: [[1, 2, 3, 4], [5, 6, 7, 8]],
                                     delaysMilliseconds: [100, 60], geometry: geometry)
        XCTAssertEqual(stream[0], 2, "frame count")
        XCTAssertEqual(stream[1], 50, "delay is stored in 2 ms units")
        XCTAssertEqual(stream[2], 30)
        XCTAssertEqual(Array(stream[8...]), [1, 2, 3, 4, 5, 6, 7, 8])
    }

    func testColorParsing() {
        XCTAssertEqual(RGB(hex: "#FF8000"), RGB(red: 255, green: 128, blue: 0))
        XCTAssertEqual(RGB(hex: "cyan"), RGB(red: 0, green: 255, blue: 255))
        XCTAssertNil(RGB(hex: "nope"))
    }

    func testIntensityIsLuma() {
        XCTAssertEqual(RGB(red: 255, green: 255, blue: 255).intensity, 255)
        XCTAssertEqual(RGB.off.intensity, 0)
    }
}
