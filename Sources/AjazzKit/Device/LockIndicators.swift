//
//  LockIndicators.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Driving the Num/Caps/Scroll Lock icons on the TFT panel.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import IOKit
import IOKit.hid

/// The lock icons on the panel are not decided by the keyboard. They come from
/// the standard boot-keyboard **LED output report**, which the host sends —
/// one byte, one bit per indicator, straight out of the HID spec.
///
/// macOS only ever sets the Caps Lock bit. It has no concept of Num Lock at all:
/// Apple keyboards have Clear where Num Lock sits, and the numeric keypad is
/// always numeric. So the Num Lock icon on an AK980 never lights on a Mac, while
/// the same keyboard on Windows toggles it happily.
///
/// Nothing stops *us* sending that report ourselves, which is what this does.
public enum LockIndicators {

    public struct State: OptionSet, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        // HID Usage Tables, LED page (0x08), usages 1-5.
        public static let numLock    = State(rawValue: 1 << 0)
        public static let capsLock   = State(rawValue: 1 << 1)
        public static let scrollLock = State(rawValue: 1 << 2)
        public static let compose    = State(rawValue: 1 << 3)
        public static let kana       = State(rawValue: 1 << 4)

        public var description: String {
            var parts: [String] = []
            if contains(.numLock)    { parts.append("num") }
            if contains(.capsLock)   { parts.append("caps") }
            if contains(.scrollLock) { parts.append("scroll") }
            if contains(.compose)    { parts.append("compose") }
            if contains(.kana)       { parts.append("kana") }
            return parts.isEmpty ? "none" : parts.joined(separator: "+")
        }
    }

    /// The boot keyboard, which is where LED reports go. Not the vendor
    /// collection — that one ignores them.
    public static func bootKeyboard(profile: DeviceProfile) throws -> HIDCollection {
        try HIDDiscovery.findCollection(vendorID: profile.vendorID,
                                        productID: profile.productID,
                                        usagePage: 0x0001,
                                        usage: 0x0006)
    }

    /// Send an LED report.
    ///
    /// `reportID` is the one genuinely uncertain part. Most boot keyboards use 0;
    /// a composite device that multiplexes several logical keyboards onto one
    /// interface uses a real id, and the report then has to carry it. `probe`
    /// below tries the plausible ones rather than guessing.
    public static func set(_ state: State,
                           profile: DeviceProfile = .ak980v2,
                           reportID: UInt8 = 0,
                           trace: ((String) -> Void)? = nil) throws {
        let collection = try bootKeyboard(profile: profile)
        let transport = HIDTransport(collection: collection)
        transport.traceHandler = trace
        try transport.open()
        defer { transport.close() }
        try transport.writeRaw([state.rawValue], reportID: reportID, feature: false)
    }

    /// A held-open connection to the boot keyboard, for re-asserting the LED
    /// state without paying for an open and close every time.
    ///
    /// macOS rewrites the LED report whenever its own idea of the lock state
    /// changes, so anything we set has to be set again afterwards. Reopening the
    /// device once a second to do that would be wasteful and noisy in the logs.
    public final class Session {
        private let transport: HIDTransport
        public let reportID: UInt8

        public init(profile: DeviceProfile = .ak980v2,
                    reportID: UInt8 = 0,
                    trace: ((String) -> Void)? = nil) throws {
            self.reportID = reportID
            transport = HIDTransport(collection: try LockIndicators.bootKeyboard(profile: profile))
            transport.traceHandler = trace
            try transport.open()
        }

        public func write(_ state: State) throws {
            try transport.writeRaw([state.rawValue], reportID: reportID, feature: false)
        }

        public func close() { transport.close() }

        deinit { transport.close() }
    }

    /// Try each plausible report id and report which ones the system accepted.
    ///
    /// A successful write is not proof the icon moved — macOS may overwrite the
    /// LED state a moment later — so this is meant to be run while watching the
    /// panel.
    public static func probe(_ state: State,
                             profile: DeviceProfile = .ak980v2,
                             ids: [UInt8] = [0, 1, 2],
                             hold: TimeInterval = 1.5,
                             log: (String) -> Void) {
        guard let collection = try? bootKeyboard(profile: profile) else {
            log("No boot keyboard collection (0x0001/0x0006) on this device.")
            return
        }
        log("boot keyboard: \(collection.product.isEmpty ? "(unnamed)" : collection.product)"
            + "  max output report \(collection.maxOutputReportSize) byte(s)")

        let transport = HIDTransport(collection: collection)
        do { try transport.open() } catch {
            log("Could not open it: \(error). On macOS this usually means the app"
                + " needs Input Monitoring permission.")
            return
        }
        defer { transport.close() }

        for id in ids {
            do {
                try transport.writeRaw([state.rawValue], reportID: id, feature: false)
                log("  report id \(id): ACCEPTED — watch the panel for \(state.description)")
                Thread.sleep(forTimeInterval: hold)
                try? transport.writeRaw([0], reportID: id, feature: false)
                Thread.sleep(forTimeInterval: 0.4)
            } catch {
                log("  report id \(id): rejected (\(error))")
            }
        }
    }
}
