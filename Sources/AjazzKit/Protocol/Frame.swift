//
//  Frame.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  The 65-byte wire frame.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// A control frame in the vendor's own byte numbering.
///
/// Index 0 is the HID report id (always 0x00 on this family). Indices 1…64 are
/// the 64-byte payload. Keeping the report id in the array means every offset
/// quoted in the protocol notes can be typed literally, which removes a whole
/// class of off-by-one bugs — the exact class that bit the reference C++
/// implementation more than once.
public struct Frame: Equatable {
    public static let wireSize = 65

    public private(set) var bytes: [UInt8]

    public init() {
        bytes = [UInt8](repeating: 0, count: Frame.wireSize)
    }

    public init(bytes: [UInt8]) {
        var padded = bytes
        if padded.count < Frame.wireSize {
            padded.append(contentsOf: [UInt8](repeating: 0, count: Frame.wireSize - padded.count))
        }
        self.bytes = Array(padded.prefix(Frame.wireSize))
    }

    public subscript(index: Int) -> UInt8 {
        get { bytes[index] }
        set { bytes[index] = newValue }
    }

    public var reportID: UInt8 { bytes[0] }
    public var payload: [UInt8] { Array(bytes[1...]) }

    /// Write a little-endian integer of `width` bytes starting at `offset`.
    public mutating func setLE(_ value: UInt32, at offset: Int, width: Int) {
        for i in 0..<width {
            bytes[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * UInt32(i)))
        }
    }

    /// The vendor's output-report helper stores `sum(all bytes) & 0xFF` at wire
    /// byte 32 immediately before writing. Whether the firmware validates it is
    /// unknown; we reproduce it because sending a wrong checksum is strictly
    /// worse than sending a right one that gets ignored.
    public mutating func stampChecksum(at offset: Int = 32) {
        bytes[offset] = 0
        let sum = bytes.reduce(UInt32(0)) { $0 + UInt32($1) }
        bytes[offset] = UInt8(truncatingIfNeeded: sum)
    }

    public var hex: String { HexDump.line(bytes, limit: 65) }
}
