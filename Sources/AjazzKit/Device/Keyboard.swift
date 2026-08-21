//
//  Keyboard.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Command surface: lighting, clock, keys, screen.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// High-level device API. Every method names its own confidence level in the
/// docs so callers know which results to trust and which to verify.
public final class Keyboard {

    public let profile: DeviceProfile
    public let transport: HIDTransport

    /// Delay before each write in a multi-packet envelope.
    ///
    /// CONFIRMED: `layouts/rgb-keyboard.xml` declares `<cmd_delaytime value="35"/>`
    /// and the vendor's write helper sleeps that long *before* every report. We
    /// were using 4 ms, which is nearly ten times too fast.
    public var interFrameDelay: TimeInterval = 0.035

    /// After certain writes the vendor performs a feature-report read and checks
    /// that payload byte 3 came back as 1. Whether the firmware needs the read to
    /// advance its state machine is unproven, so we reproduce it rather than
    /// assume it is decorative.
    public var performReadback = true

    /// Send control commands as OUTPUT reports instead of FEATURE reports.
    ///
    /// Diagnostic. The vendor uses feature reports for lighting and the clock but
    /// **output** reports for the screen, and our output reports appear to be
    /// going somewhere other than the vendor collection on macOS. Driving a
    /// command we can see the result of — the backlight — through the output
    /// path tells us whether output reports reach the firmware at all.
    public var useOutputReports = false

    /// Narration for long transfers, so a failure is visible while it happens
    /// rather than guessed at afterwards.
    public var progressLog: ((String) -> Void)?

    /// Which screen slot the upload targets.
    ///
    /// The panel has several pages — a status page, the AJAZZ logo, and what
    /// looks like a user-image page. The bulk-begin packet carries a slot index
    /// and we do not yet know the numbering: the vendor's chunked header writes
    /// its lcd field as-is, while the published notes claim +1. Since the
    /// firmware commits the frame either way, the slot is the likely reason an
    /// accepted image never appears.
    public var lcdIndex: UInt8 = 1

    /// Payload byte 2 of the `0x04 0x72` config packet.
    ///
    /// The reference implementation for the 128x128 AKS075 uses 0x03 and calls
    /// it confirmed by USB capture. This model's own software never sends 0x72
    /// at all — it uses the chunked 0x7F path — so the byte may select a frame
    /// geometry that does not match a 240x135 panel. Exposed so it can be swept.
    public var configFormatByte: UInt8 = 0x03

    @discardableResult
    private func writeAndAck(_ frame: Frame, expectAck: Bool) throws -> Bool {
        Thread.sleep(forTimeInterval: interFrameDelay)
        if useOutputReports {
            try transport.writeOutput(frame)
        } else {
            try transport.writeFeature(frame)
        }
        guard expectAck, performReadback else { return true }
        Thread.sleep(forTimeInterval: interFrameDelay)
        guard let reply = try? transport.readFeature(), reply.count > 3 else { return false }
        return reply[3] == 1
    }

    public init(profile: DeviceProfile, transport: HIDTransport) {
        self.profile = profile
        self.transport = transport
    }

    public static func open(profile: DeviceProfile, trace: ((String) -> Void)? = nil,
                            seize: Bool = false) throws -> Keyboard {
        let collection = try HIDDiscovery.findControlCollection(
            vendorID: profile.vendorID,
            productID: profile.productID,
            usagePage: profile.controlUsagePage
        )
        let transport = HIDTransport(collection: collection)
        transport.traceHandler = trace
        transport.seizeOnOpen = seize
        try transport.open()
        return Keyboard(profile: profile, transport: transport)
    }

    /// Lazily-opened handle on the second vendor collection (usage page 0xFF68).
    ///
    /// CONFIRMED 2026-08-19 by report-size inspection: 0xFF13 carries 64-byte
    /// input/output/feature reports, while 0xFF68 declares **4096-byte output
    /// reports and no feature reports at all**. 4096 is exactly the bulk screen
    /// block size, which makes this the transport the bulk path needs — and
    /// explains why the reference implementation could never wire it up from
    /// the single 0xFF13 handle.
    private var secondaryTransport: HIDTransport?

    public func openSecondary() throws -> HIDTransport {
        if let existing = secondaryTransport { return existing }
        let collection = try HIDDiscovery.findControlCollection(
            vendorID: profile.vendorID,
            productID: profile.productID,
            usagePage: DeviceProfile.secondaryUsagePage,
            allowVendorFallback: false
        )
        let handle = HIDTransport(collection: collection)
        handle.traceHandler = transport.traceHandler
        handle.seizeOnOpen = transport.seizeOnOpen
        try handle.open()
        secondaryTransport = handle
        return handle
    }

    public func close() {
        secondaryTransport?.close()
        secondaryTransport = nil
        transport.close()
    }

    /// Send an envelope. `ackMask` says which packets the vendor follows with a
    /// feature read; nil means "read after every one".
    private func sendFeature(_ frames: [Frame], ackMask: [Bool]? = nil) throws {
        for (index, frame) in frames.enumerated() {
            let expect = ackMask.map { index < $0.count ? $0[index] : true } ?? true
            try writeAndAck(frame, expectAck: expect)
        }
    }

    // MARK: - Confirmed surfaces

    /// Push the host clock to the keyboard's RTC. This is the one command with a
    /// hardware-confirmed byte layout, which makes it the right first test:
    /// if the screen clock jumps to the right time, the transport is correct.
    public func syncTime(_ date: Date = Date()) throws {
        try sendFeature(Wire.timeSyncSequence(from: date))
    }

    public struct QueryResult {
        public let inputReport: [UInt8]?
        public let featureReadback: [UInt8]?
    }

    /// Send a query and gather every answer the device offers.
    ///
    /// The real reply arrives as an **input report** on the interrupt-IN
    /// endpoint. The feature read-back is captured too, but only for comparison:
    /// it echoes the request and is not an answer, however much it looks like one.
    public func query(_ frame: Frame, timeout: TimeInterval = 0.5) throws -> QueryResult {
        transport.startListening()
        transport.flushInput()
        try transport.writeFeature(frame)
        let input = transport.readInput(timeout: timeout)
        let feature = try? transport.readFeature()
        return QueryResult(inputReport: input, featureReadback: feature)
    }

    /// Battery charge, 0…100, or nil if the device did not answer with a
    /// plausible percentage. Never invents a number.
    public func batteryPercent() throws -> Int? {
        let result = try query(Wire.batteryQuery())
        if let input = result.inputReport, let percent = Wire.parseBattery(input) {
            return percent
        }
        return nil
    }

    public func firmwareVersion() throws -> String? {
        let result = try query(Wire.firmwareQuery())
        if let input = result.inputReport { return Wire.parseFirmware(input) }
        return nil
    }

    // MARK: - Decompile-derived surfaces

    public func setLightingMode(
        _ mode: LightingMode,
        color: RGB = RGB(red: 255, green: 255, blue: 255),
        rainbow: Bool = false,
        brightness: UInt8 = 5,
        speed: UInt8 = 3,
        direction: Direction = .left
    ) throws {
        // Vendor readback pattern for the lighting envelope: yes, yes, no, yes, no.
        try sendFeature(
            Wire.rgbModeSequence(
                mode: mode, red: color.red, green: color.green, blue: color.blue,
                rainbow: rainbow, brightness: brightness, speed: speed, direction: direction),
            ackMask: [true, true, false, true, false])
    }

    public func setBrightness(_ value: UInt8) throws {
        try sendFeature([Wire.rgbBrightness(value)])
    }

    public func setPerKeyColors(_ colors: [RGB], wireless: Bool, modeByteOffset: Int = 9) throws {
        let blob = Wire.perKeyBlob(colors: colors, wireless: wireless, ledCount: profile.ledCount)
        try transport.writeFeature(Wire.perKeyHeader(wireless ? .wireless : .wired,
                                                         modeByteOffset: modeByteOffset))
        Thread.sleep(forTimeInterval: interFrameDelay)
        for frame in Wire.chunkBlob(blob) {
            try transport.writeFeature(frame)
            Thread.sleep(forTimeInterval: 0.002)
        }
        try transport.writeFeature(Wire.envelopeSave())
    }

    public func remapKey(layer: UInt8, row: UInt8, column: UInt8, keycode: UInt16, commit: Bool = true) throws {
        try sendFeature([Wire.setKeycode(layer: layer, row: row, column: column, keycode: keycode)])
        if commit { try sendFeature([Wire.commitEEPROM()]) }
    }

    public func uploadMacro(slot: UInt8, data: [UInt8], commit: Bool = true) throws {
        try sendFeature(Wire.macroChunks(slot: slot, data: data))
        if commit { try sendFeature([Wire.commitEEPROM()]) }
    }

    public func applySettings(
        disableWinKey: Bool = false,
        disableAltF4: Bool = false,
        disableAltTab: Bool = false,
        fnLayerToggle: Bool = false,
        sleepMinutes: UInt8 = 5,
        keyResponseLevel: UInt8 = 3
    ) throws {
        try sendFeature(Wire.settingsBatch(
            disableWinKey: disableWinKey,
            disableAltF4: disableAltF4,
            disableAltTab: disableAltTab,
            fnLayerToggle: fnLayerToggle,
            sleepMinutes: sleepMinutes,
            keyResponseLevel: keyResponseLevel))
    }

    // MARK: - Screen (unverified — expect to iterate)

    public enum ScreenTransport: String {
        /// What the decompile says: output reports, 28 bytes of pixel per packet.
        case chunkedOutput
        /// Same packets sent as feature reports. Every command we have *confirmed*
        /// on this device uses feature reports, so this is a plausible correction.
        case chunkedFeature
        /// Same 28-byte chunks, but sent to the 0xFF68 collection instead.
        case bulkCollection
        /// The bulk opcode 0x72 over FEATURE reports, with the pixel stream as
        /// bare 64-byte feature reports. Begin is accepted, payload is not.
        case bulkFeature
        /// The vendor's actual split: control frames as feature reports on
        /// 0xFF13, pixel blocks as 4 KiB output reports on 0xFF68.
        case bulkSplit
        /// 4 KiB blocks. Roughly 143x faster, and completely unproven.
        case bulk
    }

    /// Poll for the per-packet echo during screen uploads, as the vendor does.
    public var waitForScreenAck = true

    /// Called once if the acknowledgement never arrives, so the caller can tell
    /// the user why instead of silently degrading.
    public var screenAckUnavailable: (() -> Void)?

    public struct UploadProgress {
        public let sent: Int
        public let total: Int
        public var fraction: Double { total == 0 ? 1 : Double(sent) / Double(total) }
    }

    /// Put an image or animation on the panel.
    ///
    /// This is the call every part of the app should use. `uploadScreen` still
    /// exposes each transport for probing, but only the split path commits on
    /// macOS, and the firmware occasionally drops a save and needs the whole
    /// transfer repeated — so the retry lives here rather than in every caller.
    @discardableResult
    public func pushScreen(frames: [DecodedFrame],
                           geometry: TFT.Geometry = .ak980,
                           retries: Int = 3,
                           maxFrames: Int? = nil,
                           progress: ((UploadProgress) -> Void)? = nil) throws -> Bool {
        // A delay byte cannot express more than 510 ms, so anything asking to be
        // held longer becomes repeated frames. Doing it here means no caller has
        // to know that, and none of them can forget.
        let frames = TFT.expandForDwell(frames, maxFrames: maxFrames ?? geometry.maxFrames)

        for attempt in 1...max(1, retries) {
            if attempt > 1 { Thread.sleep(forTimeInterval: 0.4) }
            if try uploadScreen(frames: frames, geometry: geometry,
                                transportMode: .bulkSplit,
                                interChunkDelay: TFT.splitInterChunkDelay,
                                progress: progress) {
                return true
            }
        }
        return false
    }

    /// Upload frames to the panel over a chosen transport.
    ///
    /// Prefer `pushScreen` — this is the probing entry point, and every
    /// transport but `.bulkSplit` is here because it was tried and found not to
    /// commit on macOS. Keeping them costs a flag rather than a rewrite the
    /// next time the firmware changes.
    @discardableResult
    public func uploadScreen(
        frames: [DecodedFrame],
        geometry: TFT.Geometry,
        transportMode: ScreenTransport = .bulkSplit,
        interChunkDelay: TimeInterval = TFT.splitInterChunkDelay,
        progress: ((UploadProgress) -> Void)? = nil
    ) throws -> Bool {
        guard !frames.isEmpty else { throw HIDError.invalidArgument("no frames to upload") }

        let encoded = frames.map {
            TFT.encodeRGB565(rgba: $0.rgba, sourceWidth: $0.width,
                             sourceHeight: $0.height, geometry: geometry)
        }
        let stream = TFT.buildStream(
            frames: encoded,
            delaysMilliseconds: frames.map(\.delayMilliseconds),
            geometry: geometry)

        switch transportMode {
        case .chunkedOutput, .chunkedFeature, .bulkCollection:
            let useFeature = (transportMode == .chunkedFeature)
            // The vendor drives the screen through a different device object
            // than lighting and the clock. 0xFF68 is the only other vendor
            // collection and it declares 4096-byte output reports, so it is the
            // obvious candidate for the pixel channel.
            let sink = (transportMode == .bulkCollection) ? try openSecondary() : transport
            let total = TFT.chunkCount(streamBytes: stream.count)
            transport.startListening()

            // The vendor treats every screen packet as a synchronous handshake:
            // write, then poll for an input report echoing bytes 1-3 of the
            // request, up to 20 times at 10 ms. Firing blind overruns the
            // firmware. See fcn.0044fa90 in DeviceDriver.exe.
            var ackFailures = 0
            var ackAbandoned = !waitForScreenAck

            func send(_ frame: Frame) throws {
                transport.flushInput()
                if useFeature { try sink.writeFeature(frame) } else { try sink.writeOutput(frame) }
                guard !ackAbandoned else {
                    if interChunkDelay > 0 { Thread.sleep(forTimeInterval: interChunkDelay) }
                    return
                }
                Thread.sleep(forTimeInterval: 0.005)
                for _ in 0..<20 {
                    if let reply = transport.readInput(timeout: 0.02), reply.count > 2,
                       reply[0] == frame[1], reply[1] == frame[2], reply[2] == frame[3] {
                        ackFailures = 0
                        return
                    }
                    Thread.sleep(forTimeInterval: 0.01)
                }
                ackFailures += 1
                // If nothing ever answers, the input endpoint is unavailable to
                // us — almost always missing Input Monitoring permission. Say so
                // once and carry on unacknowledged rather than crawling.
                if ackFailures >= 3 {
                    ackAbandoned = true
                    screenAckUnavailable?()
                }
            }

            try send(TFT.chunkedHeader(totalChunks: total))

            for index in 0..<total {
                let start = index * TFT.chunkPayloadBytes
                let end = min(start + TFT.chunkPayloadBytes, stream.count)
                try send(TFT.chunkedPayload(index: index, bytes: stream[start..<end]))
                if index % 32 == 0 || index == total - 1 {
                    progress?(UploadProgress(sent: index + 1, total: total))
                }
            }
            try transport.writeFeature(Wire.envelopeSave())
            return false   // no acknowledgement on this path

        case .bulkFeature:
            // CONFIRMED via the status oracle: `04 72` is ACCEPTED on the feature
            // channel, while every 0x7F chunked framing is rejected. macOS refuses
            // to deliver output reports to this device at all, so the chunked path
            // the vendor uses is unavailable to us — but this one is not.
            //
            // Payload shape follows the per-key RGB upload, which is the other
            // bulk transfer in this protocol: header, then raw 64-byte feature
            // reports carrying the data with no opcode framing, then save.
            let blockSize = 4096
            let blocks = (stream.count + blockSize - 1) / blockSize

            let startOK = try writeAndAck(Wire.envelopeStart(), expectAck: true)
            var begin = Wire.command(Wire.Op.screenBulkBegin)
            begin[3] = 0x01                                  // LCD index, 1-based
            begin[9] = UInt8(blocks & 0xFF)
            begin[10] = UInt8((blocks >> 8) & 0xFF)
            let beginOK = try writeAndAck(begin, expectAck: true)
            progressLog?("envelope start \(startOK ? "accepted" : "REJECTED"), "
                         + "bulk begin (\(blocks) blocks) \(beginOK ? "accepted" : "REJECTED")")

            var sent = 0
            var rejected = 0
            for offset in stride(from: 0, to: stream.count, by: 64) {
                let slice = Array(stream[offset..<min(offset + 64, stream.count)])
                let frame = Frame(bytes: [0x00] + slice)
                try transport.writeFeature(frame)
                // Sample the status early rather than after 1000 packets: if the
                // firmware is rejecting the payload we want to know immediately.
                if sent < 3 {
                    Thread.sleep(forTimeInterval: 0.01)
                    if let reply = try? transport.readFeature(), reply.count > 3 {
                        progressLog?("data packet \(sent): status 0x"
                                     + String(format: "%02X", reply[3]))
                        if reply[3] == 0xFF { rejected += 1 }
                    }
                } else if interChunkDelay > 0 {
                    Thread.sleep(forTimeInterval: interChunkDelay)
                }
                sent += 1
                if sent % 64 == 0 || offset + 64 >= stream.count {
                    progress?(UploadProgress(sent: sent, total: (stream.count + 63) / 64))
                }
            }
            let saveOK = try writeAndAck(Wire.envelopeSave(), expectAck: true)
            progressLog?("sent \(sent) data packets, save \(saveOK ? "accepted" : "REJECTED")"
                         + (rejected > 0 ? " — early data packets were rejected" : ""))
            return saveOK

        case .bulkSplit:
            // Byte-for-byte the sequence confirmed by USB capture on this Sonix
            // family (aar-rafi/aks075-linux, same DeviceDriver.exe):
            //
            //   START      04 18 ...                      feature, 0xFF13
            //   IMAGE_CFG  04 72 03 ... [8..9]=chunks     feature, 0xFF13
            //   DATA       4096-byte output reports       0xFF68, ACK after each
            //   SAVE       04 02 ...                      feature, 0xFF13
            //
            // No FINISH. Sending 04 F0 restarts the GIF player and the image
            // does not persist.
            let blockSize = 4096
            let blocks = (stream.count + blockSize - 1) / blockSize

            let startOK = try writeAndAck(Wire.envelopeStart(), expectAck: true)

            var config = Wire.command(Wire.Op.screenBulkBegin)   // 04 72
            config[3] = configFormatByte    // payload[2] — frame-format selector
            config[9] = UInt8(blocks & 0xFF)
            config[10] = UInt8((blocks >> 8) & 0xFF)
            let configOK = try writeAndAck(config, expectAck: true)
            progressLog?("start \(startOK ? "ok" : "REJECTED"), "
                         + String(format: "config 04 72 %02X ", configFormatByte)
                         + "(\(blocks) chunks) \(configOK ? "ok" : "REJECTED")")

            let bulk = try openSecondary()
            bulk.startListening()

            var acked = 0
            for index in 0..<blocks {
                let begin = index * blockSize
                let end = min(begin + blockSize, stream.count)
                var block = Array(stream[begin..<end])
                if block.count < blockSize {
                    // The final chunk is padded with 0xFF, not zero.
                    block.append(contentsOf: [UInt8](repeating: 0xFF, count: blockSize - block.count))
                }

                bulk.flushInput()
                try bulk.writeRaw(block, reportID: 0, feature: false)

                // The per-chunk read-back is not optional: without it the data
                // does not commit to flash. The device answers 01 5A 02 00.
                if let reply = bulk.readInput(timeout: 0.3) {
                    acked += 1
                    if index < 2 {
                        progressLog?("chunk \(index) ack \(HexDump.line(reply, limit: 6))")
                    }
                } else if interChunkDelay > 0 {
                    Thread.sleep(forTimeInterval: interChunkDelay)
                }

                progress?(UploadProgress(sent: index + 1, total: blocks))
            }
            progressLog?("\(acked)/\(blocks) chunks acknowledged")

            let saveOK = try writeAndAck(Wire.envelopeSave(), expectAck: true)
            progressLog?("save \(saveOK ? "ACCEPTED" : "rejected")")
            return saveOK

        case .bulk:
            // Control frames are feature reports, which only 0xFF13 accepts.
            // The 4 KiB payload blocks are output reports, which only 0xFF68 is
            // sized for. So the bulk path genuinely spans both collections.
            let blocks = TFT.bulkBlocks(stream: stream)
            let bulk = try openSecondary()
            try transport.writeFeature(Wire.envelopeStart())
            Thread.sleep(forTimeInterval: interFrameDelay)
            try transport.writeFeature(TFT.bulkBegin(totalChunks: blocks.count))
            Thread.sleep(forTimeInterval: interFrameDelay)
            for (index, block) in blocks.enumerated() {
                try bulk.writeRaw(block, reportID: 0, feature: false)
                progress?(UploadProgress(sent: index + 1, total: blocks.count))
                Thread.sleep(forTimeInterval: 0.002)
            }
            try transport.writeFeature(Wire.envelopeSave())
            return false   // fire-and-forget path
        }
    }
}
