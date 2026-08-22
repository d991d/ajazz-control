//
//  TFT.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Screen geometry, RGB565 encoding, chunking.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// The screen upload paths.
///
/// Everything in here is DECOMPILE-grade: nobody has captured a real TFT upload
/// yet, so the byte layouts below are the best available hypothesis rather than
/// established fact. The knobs (`ScreenGeometry`, `pixelHeaderBytes`, byte order)
/// exist precisely so we can walk the hypothesis space against real hardware
/// instead of rewriting code for each experiment.
public enum TFT {

    /// How the picture is arranged into the panel's framebuffer.
    ///
    /// `.none` is the confirmed setting for the AK980 V2: the framebuffer is
    /// 120x270 and maps straight onto the glass, which has non-square pixels —
    /// each buffer pixel is drawn wide and short. So a source image is simply
    /// resampled to 120x270 and written row-major. The halves/interleave cases
    /// below were hypotheses for a doubling that turned out to be caused by
    /// writing 240-wide rows, not by any bank arrangement.
    public enum Rotation: String, Sendable {
        case none
        case clockwise
        case counterClockwise
        /// The AK980 V2's actual arrangement.
        ///
        /// The framebuffer is 120 x 270 but the glass is 240 x 135 — the same
        /// 32 400 pixels, rearranged. Each screen row is assembled from **two
        /// consecutive buffer rows**: the even row supplies the left half, the
        /// odd row the right half.
        ///
        ///     buffer(x, y)  ->  screen((y mod 2) * 120 + x, y / 2)
        ///
        /// Evidence: writing a 240-wide picture drew it twice side by side, and
        /// squashing it to 120 x 270 drew two *identical* halves — which is
        /// exactly what happens when consecutive buffer rows hold the same
        /// source row.
        case interleavedHalves
        /// The buffer holds the screen as two stacked banks: the first half of
        /// the rows is the LEFT half of the screen, the second half the RIGHT.
        ///
        ///     buffer(x, y)  ->  screen(x + (y >= rows/2 ? 120 : 0), y mod (rows/2))
        case stackedHalves
        /// Same as `stackedHalves` with the two banks swapped.
        case stackedHalvesSwapped
        /// Two banks of 120 x 135 stacked in memory, holding **alternating
        /// screen columns**: the first bank is the even columns, the second the
        /// odd ones. A common two-lane LCD layout.
        ///
        ///     buffer(x, y)  ->  screen(2x + y/135, y mod 135)
        case columnInterleave
        /// `columnInterleave` with the banks swapped.
        case columnInterleaveSwapped
    }

    public struct Geometry: Sendable {
        /// Pixels per row. CONFIRMED **240** — the panel's natural landscape
        /// geometry, written row-major with no rearranging.
        ///
        /// A long detour is worth recording: for a while every upload appeared
        /// doubled side by side, and we chased bank layouts, rotations and
        /// column interleaves to explain it. The cause was **stale panel state**
        /// left by earlier experiments, not the pixel arrangement. Power-cycling
        /// the keyboard cleared it and 240x135 rendered sharply.
        ///
        /// If images ever come out doubled again, unplug and replug the
        /// keyboard before changing any geometry.
        public var width: Int
        /// Rows in the panel's framebuffer. CONFIRMED 135.
        public var height: Int
        public var maxFrames: Int
        /// Bytes of header before the pixels.
        ///
        /// The vendor object initialises `gif_headlength` to 256, and 256 is
        /// what works: the region holds the frame count at byte 0 and the
        /// per-frame delays from byte 1, and images render correctly with it.
        ///
        /// An earlier note here claimed the bulk path wanted 0 because 256
        /// shifted the image by half a row. That was the doubled-image era, and
        /// the real cause was stale panel state cleared by a power cycle.
        /// Left configurable, but do not change it to chase a rendering fault.
        public var pixelHeaderBytes: Int
        /// CONFIRMED little-endian: sending big-endian rendered red as purple
        /// and blue as green, exactly the swapped-byte signature.
        public var bigEndian: Bool
        public var rotation: Rotation

        public init(width: Int = 240, height: Int = 135, maxFrames: Int = 140,
                    pixelHeaderBytes: Int = 256, bigEndian: Bool = false,
                    rotation: Rotation = .none) {
            self.width = width
            self.height = height
            self.maxFrames = maxFrames
            self.pixelHeaderBytes = pixelHeaderBytes
            self.bigEndian = bigEndian
            self.rotation = rotation
        }

        public var frameBytes: Int { width * height * 2 }

        /// The picture's dimensions as a person looking at the keyboard sees it.
        /// With the panel rotated, this is the transpose of the framebuffer.
        public var visualWidth: Int {
            switch rotation {
            case .none: return width
            case .interleavedHalves, .stackedHalves, .stackedHalvesSwapped,
                 .columnInterleave, .columnInterleaveSwapped:
                return width * 2
            case .clockwise, .counterClockwise: return height
            }
        }

        public var visualHeight: Int {
            switch rotation {
            case .none: return height
            case .interleavedHalves, .stackedHalves, .stackedHalvesSwapped,
                 .columnInterleave, .columnInterleaveSwapped:
                return height / 2
            case .clockwise, .counterClockwise: return width
            }
        }

        public static let ak980 = Geometry()
    }

    /// The frame table stores each delay as one byte in units of 2 ms.
    ///
    /// The ceiling is **254**, not 255, and the missing value matters: the table
    /// is pre-filled with 0xFF to mark slots that hold no frame, so a delay byte
    /// of 0xFF is indistinguishable from padding. Asking for 510 ms produced
    /// exactly that, and the firmware rendered a torn panel — part of one frame
    /// over the remains of another.
    ///
    /// 508 ms it is. Anything longer is expressed as repeated frames; see
    /// `expandForDwell`.
    public static let delayUnitMilliseconds = 2
    public static let maxFrameDelayByte: UInt8 = 254
    public static let maxFrameDelayMilliseconds = Int(maxFrameDelayByte) * delayUnitMilliseconds

    public static let chunkPayloadBytes = 28
    public static let bulkChunkBytes = 4096
    public static let interChunkDelay: TimeInterval = 0.002

    /// Pacing for the split path. Per-chunk acknowledgements do the real
    /// pacing; this is the fallback for when none arrives, and 2ms is too
    /// tight for the 4 KiB blocks.
    public static let splitInterChunkDelay: TimeInterval = 0.020

    // MARK: - Pixel encoding

    /// RGBA8 → RGB565 in the panel's native orientation.
    ///
    /// The source image is whatever you want to *see*; this walks the panel's
    /// framebuffer (135 x 240) and pulls the matching source pixel, applying the
    /// rotation. Emitting the source directly is what produced the sheared,
    /// thrice-repeated image on the hardware.
    public static func encodeRGB565(
        rgba: [UInt8], sourceWidth: Int, sourceHeight: Int, geometry: Geometry
    ) -> [UInt8] {
        guard sourceWidth > 0, sourceHeight > 0 else { return [] }
        var out = [UInt8]()
        out.reserveCapacity(geometry.frameBytes)

        let vw = geometry.visualWidth
        let vh = geometry.visualHeight

        for py in 0..<geometry.height {
            for px in 0..<geometry.width {
                // Panel pixel -> position within the picture as seen by a viewer.
                let vx: Int
                let vy: Int
                switch geometry.rotation {
                case .none:
                    vx = px
                    vy = py
                case .clockwise:
                    vx = py
                    vy = geometry.width - 1 - px
                case .counterClockwise:
                    vx = geometry.height - 1 - py
                    vy = px
                case .interleavedHalves:
                    // Even buffer rows are the left half of a screen row, odd
                    // rows the right half.
                    vx = (py % 2) * geometry.width + px
                    vy = py / 2
                case .stackedHalves:
                    let bank = geometry.height / 2
                    vx = (py >= bank ? geometry.width : 0) + px
                    vy = py % bank
                case .stackedHalvesSwapped:
                    let bank = geometry.height / 2
                    vx = (py >= bank ? 0 : geometry.width) + px
                    vy = py % bank
                case .columnInterleave:
                    let rows = geometry.height / 2
                    vx = px * 2 + (py / rows)
                    vy = py % rows
                case .columnInterleaveSwapped:
                    let rows = geometry.height / 2
                    vx = px * 2 + (1 - py / rows)
                    vy = py % rows
                }

                // Viewer position -> source pixel, nearest neighbour.
                let sx = min(((vx * 2 + 1) * sourceWidth) / (2 * vw), sourceWidth - 1)
                let sy = min(((vy * 2 + 1) * sourceHeight) / (2 * vh), sourceHeight - 1)
                let pixel = (sy * sourceWidth + sx) * 4

                let r = UInt16(rgba[pixel + 0] >> 3) & 0x1F
                let g = UInt16(rgba[pixel + 1] >> 2) & 0x3F
                let b = UInt16(rgba[pixel + 2] >> 3) & 0x1F
                let value = (r << 11) | (g << 5) | b
                if geometry.bigEndian {
                    out.append(UInt8(value >> 8))
                    out.append(UInt8(value & 0xFF))
                } else {
                    out.append(UInt8(value & 0xFF))
                    out.append(UInt8(value >> 8))
                }
            }
        }
        return out
    }

    /// Repeat any frame that asks to be held longer than one delay byte allows.
    ///
    /// A scoreboard card wants to sit there for six seconds; the format tops out
    /// at 510 ms. Without this the delay silently clamps and every card flicks
    /// past in half a second. The fix is simply to send the same picture several
    /// times in a row.
    ///
    /// Each repeat costs a full frame of pixels — and upload time — so
    /// `maxFrames` is a hard ceiling. When the request does not fit, every
    /// frame's dwell is scaled down together rather than truncating the list,
    /// which keeps all the cards on screen and just shortens them.
    public static func expandForDwell(_ frames: [DecodedFrame],
                                      maxFrames: Int) -> [DecodedFrame] {
        // A still is a single frame with delay 0 and must stay that way.
        guard frames.count > 1, maxFrames > frames.count else { return frames }

        func repeats(for delay: Int) -> Int {
            guard delay > maxFrameDelayMilliseconds else { return 1 }
            return (delay + maxFrameDelayMilliseconds - 1) / maxFrameDelayMilliseconds
        }

        var counts = frames.map { repeats(for: $0.delayMilliseconds) }
        var total = counts.reduce(0, +)

        // Too many: shrink everything proportionally, never below one each.
        if total > maxFrames {
            let scale = Double(maxFrames) / Double(total)
            counts = counts.map { max(1, Int((Double($0) * scale).rounded(.down))) }
            total = counts.reduce(0, +)
            // Rounding down can leave room; hand it back to the longest cards.
            var index = 0
            while total < maxFrames, index < counts.count {
                counts[index] += 1
                total += 1
                index += 1
            }
        }

        var out: [DecodedFrame] = []
        out.reserveCapacity(total)
        for (frame, count) in zip(frames, counts) {
            let each = min(maxFrameDelayMilliseconds,
                           max(delayUnitMilliseconds, frame.delayMilliseconds / count))
            for _ in 0..<count { out.append(frame.withDelay(each)) }
        }
        return out
    }

    /// Assemble the byte stream: a 256-byte frame table followed by the frames.
    ///
    /// Header layout (confirmed against a Windows USB capture by
    /// aar-rafi/aks075-linux, same Sonix family and same DeviceDriver.exe):
    ///
    ///     byte 0        frame count, 1...255
    ///     byte 1+i      delay for frame i, in units of 2 ms, minimum 1
    ///     remainder     0xFF padding
    ///
    /// A still image is frame count 1 with delay 0 — it does not need to be
    /// duplicated, which is what we were doing to work around the malformed
    /// config packet.
    public static func buildStream(
        frames: [[UInt8]], delaysMilliseconds: [Int], geometry: Geometry
    ) -> [UInt8] {
        var stream = [UInt8](repeating: 0xFF, count: geometry.pixelHeaderBytes)
        if geometry.pixelHeaderBytes > 0 {
            stream[0] = UInt8(clamping: frames.count)
            if frames.count <= 1 {
                if stream.count > 1 { stream[1] = 0 }
            } else {
                for (index, delay) in delaysMilliseconds.enumerated() where 1 + index < stream.count {
                    // Never 0xFF: that is this table's padding byte, and a frame
                    // claiming it reads as "no frame here".
                    let ticks = max(1, delay / delayUnitMilliseconds)
                    stream[1 + index] = min(UInt8(clamping: ticks), maxFrameDelayByte)
                }
            }
        }
        for frame in frames { stream.append(contentsOf: frame) }
        return stream
    }

    // MARK: - Chunked path (opcode 0x7F 0x03)

    /// CONFIRMED against the vendor binary (fcn.004236b4).
    ///
    /// Note byte 4 is the LCD index **as-is**. The vendor reads its lcd field
    /// straight into this slot with no increment — unlike the time packet, which
    /// does add one. Published notes claim +1 here; they are wrong for this model.
    public static func chunkedHeader(totalChunks: Int, lcdIndex: UInt8 = 0) -> Frame {
        var frame = Frame()
        frame[1] = Wire.Op.screenChunkedBegin   // 0x7F
        frame[2] = 0x03
        frame[3] = 0x00
        frame[4] = lcdIndex
        frame.setLE(UInt32(totalChunks), at: 5, width: 3)
        frame.stampChecksum()
        return frame
    }

    /// Index is split oddly: high bits ride on the 0x80 marker byte, then low,
    /// then middle. Decoder: `idx = b2 | (b3 << 8) | ((b1 & 0x7F) << 16)`.
    public static func chunkedPayload(index: Int, bytes: ArraySlice<UInt8>) -> Frame {
        var frame = Frame()
        frame[1] = 0x80 | UInt8((index >> 16) & 0x7F)
        frame[2] = UInt8(index & 0xFF)
        frame[3] = UInt8((index >> 8) & 0xFF)
        for (offset, byte) in bytes.enumerated() where offset < chunkPayloadBytes {
            frame[4 + offset] = byte
        }
        frame.stampChecksum()
        return frame
    }

    public static func chunkCount(streamBytes: Int) -> Int {
        (streamBytes + chunkPayloadBytes - 1) / chunkPayloadBytes
    }

    // MARK: - Bulk path (opcode 0x72) — 143x faster, entirely unverified

    public static func bulkBegin(totalChunks: Int, lcdIndex: UInt8 = 0) -> Frame {
        var frame = Wire.command(Wire.Op.screenBulkBegin)
        frame[3] = lcdIndex + 1
        frame[9] = UInt8(totalChunks & 0xFF)
        frame[10] = UInt8((totalChunks >> 8) & 0xFF)
        return frame
    }

    /// A bulk block is 4097 raw bytes: one report id followed by 4 KiB of stream.
    public static func bulkBlocks(stream: [UInt8]) -> [[UInt8]] {
        stride(from: 0, to: stream.count, by: bulkChunkBytes).map { offset in
            var block = [UInt8](repeating: 0, count: bulkChunkBytes)
            let slice = stream[offset..<min(offset + bulkChunkBytes, stream.count)]
            for (i, byte) in slice.enumerated() { block[i] = byte }
            return block
        }
    }

    /// Rough wall-clock estimate so the CLI can warn before a ten-minute upload.
    public static func estimatedSeconds(chunks: Int) -> Double {
        Double(chunks) * interChunkDelay
    }
}
