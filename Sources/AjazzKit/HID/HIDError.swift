//
//  HIDError.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Errors, phrased for people rather than logs.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

public enum HIDError: Error, CustomStringConvertible {
    case noMatchingDevice(vid: UInt16?, pid: UInt16?)
    case noVendorCollection(usagePage: UInt16)
    case openFailed(IOReturn)
    case setReportFailed(IOReturn, reportID: UInt8, length: Int)
    case getReportFailed(IOReturn, reportID: UInt8)
    case notOpen
    case unsupportedImage(String)
    case invalidArgument(String)

    public var description: String {
        switch self {
        case let .noMatchingDevice(vid, pid):
            let v = vid.map { String(format: "0x%04x", $0) } ?? "any"
            let p = pid.map { String(format: "0x%04x", $0) } ?? "any"
            return """
            No matching HID device found (vid=\(v) pid=\(p)).
            Plug the keyboard in over USB-C — the 2.4 GHz dongle and Bluetooth expose
            different identities. Run `ajazzctl probe` to list everything present.
            """
        case let .noVendorCollection(usagePage):
            return String(
                format: """
                Device found, but no HID collection with usage page 0x%04X.
                That collection is the vendor control channel; without it we can only \
                see the boot keyboard, which ignores config commands. Run \
                `ajazzctl probe --all` and check which usage pages this model exposes.
                """, usagePage)
        case let .openFailed(code):
            return String(format: "IOHIDDeviceOpen failed (0x%08X). Another process may hold the device exclusively.", UInt32(bitPattern: code))
        case let .setReportFailed(code, reportID, length):
            return String(format: "IOHIDDeviceSetReport failed (0x%08X) for report id %d, %d bytes.", UInt32(bitPattern: code), Int(reportID), length)
        case let .getReportFailed(code, reportID):
            return String(format: "IOHIDDeviceGetReport failed (0x%08X) for report id %d.", UInt32(bitPattern: code), Int(reportID))
        case .notOpen:
            return "Device is not open."
        case let .unsupportedImage(path):
            return "Could not decode image at \(path)."
        case let .invalidArgument(msg):
            return "Invalid argument: \(msg)"
        }
    }
}
