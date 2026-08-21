//
//  HIDDiscovery.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Enumerating HID collections through IOKit.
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

/// A single HID collection as macOS sees it. One physical keyboard normally
/// shows up as several of these: the boot keyboard, the consumer-control
/// collection, and — the one we actually want — the vendor-defined collection.
public struct HIDCollection {
    public let device: IOHIDDevice
    public let vendorID: UInt16
    public let productID: UInt16
    public let primaryUsagePage: UInt16
    public let primaryUsage: UInt16
    /// Every top-level collection this interface declares, not just the primary one.
    public let usagePairs: [(usagePage: UInt16, usage: UInt16)]
    public let manufacturer: String
    public let product: String
    public let serialNumber: String
    public let transport: String
    public let locationID: UInt32
    public let maxInputReportSize: Int
    public let maxOutputReportSize: Int
    public let maxFeatureReportSize: Int
    public let reportDescriptor: Data?

    public var isVendorDefined: Bool { primaryUsagePage >= 0xFF00 }

    /// True if any declared collection on this interface matches `usagePage`.
    public func declares(usagePage: UInt16) -> Bool {
        primaryUsagePage == usagePage || usagePairs.contains { $0.usagePage == usagePage }
    }
}

public enum HIDDiscovery {

    private static func intProp(_ device: IOHIDDevice, _ key: String) -> Int? {
        guard let value = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return (value as? NSNumber)?.intValue
    }

    private static func stringProp(_ device: IOHIDDevice, _ key: String) -> String {
        guard let value = IOHIDDeviceGetProperty(device, key as CFString) else { return "" }
        return (value as? String) ?? ""
    }

    private static func usagePairs(_ device: IOHIDDevice) -> [(UInt16, UInt16)] {
        guard let raw = IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString),
              let array = raw as? [[String: Any]] else { return [] }
        return array.compactMap { entry in
            guard let page = (entry[kIOHIDDeviceUsagePageKey] as? NSNumber)?.uint16Value,
                  let usage = (entry[kIOHIDDeviceUsageKey] as? NSNumber)?.uint16Value
            else { return nil }
            return (page, usage)
        }
    }

    private static func describe(_ device: IOHIDDevice) -> HIDCollection {
        HIDCollection(
            device: device,
            vendorID: UInt16(truncatingIfNeeded: intProp(device, kIOHIDVendorIDKey) ?? 0),
            productID: UInt16(truncatingIfNeeded: intProp(device, kIOHIDProductIDKey) ?? 0),
            primaryUsagePage: UInt16(truncatingIfNeeded: intProp(device, kIOHIDPrimaryUsagePageKey) ?? 0),
            primaryUsage: UInt16(truncatingIfNeeded: intProp(device, kIOHIDPrimaryUsageKey) ?? 0),
            usagePairs: usagePairs(device).map { (usagePage: $0.0, usage: $0.1) },
            manufacturer: stringProp(device, kIOHIDManufacturerKey),
            product: stringProp(device, kIOHIDProductKey),
            serialNumber: stringProp(device, kIOHIDSerialNumberKey),
            transport: stringProp(device, kIOHIDTransportKey),
            locationID: UInt32(truncatingIfNeeded: intProp(device, kIOHIDLocationIDKey) ?? 0),
            maxInputReportSize: intProp(device, kIOHIDMaxInputReportSizeKey) ?? 0,
            maxOutputReportSize: intProp(device, kIOHIDMaxOutputReportSizeKey) ?? 0,
            maxFeatureReportSize: intProp(device, kIOHIDMaxFeatureReportSizeKey) ?? 0,
            reportDescriptor: IOHIDDeviceGetProperty(device, "ReportDescriptor" as CFString) as? Data
        )
    }

    /// Enumerate every HID collection macOS can see, optionally filtered by VID/PID.
    public static func enumerate(vendorID: UInt16? = nil, productID: UInt16? = nil) -> [HIDCollection] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        var matching: [String: Any] = [:]
        if let vendorID { matching[kIOHIDVendorIDKey] = Int(vendorID) }
        if let productID { matching[kIOHIDProductIDKey] = Int(productID) }
        if matching.isEmpty {
            IOHIDManagerSetDeviceMatching(manager, nil)
        } else {
            IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        }
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)

        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        let result = set.map(describe).sorted {
            ($0.locationID, $0.primaryUsagePage, $0.primaryUsage)
                < ($1.locationID, $1.primaryUsagePage, $1.primaryUsage)
        }
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        return result
    }

    /// Find one specific collection by usage page *and* usage.
    ///
    /// `findControlCollection` deliberately falls back to anything vendor-defined;
    /// this does not. The boot keyboard is 0x0001/0x0006 and nothing else will do.
    public static func findCollection(
        vendorID: UInt16,
        productID: UInt16,
        usagePage: UInt16,
        usage: UInt16
    ) throws -> HIDCollection {
        let candidates = enumerate(vendorID: vendorID, productID: productID)
        guard !candidates.isEmpty else {
            throw HIDError.noMatchingDevice(vid: vendorID, pid: productID)
        }
        if let exact = candidates.first(where: {
            $0.primaryUsagePage == usagePage && $0.primaryUsage == usage
        }) { return exact }
        if let declared = candidates.first(where: {
            $0.usagePairs.contains { $0.usagePage == usagePage && $0.usage == usage }
        }) { return declared }
        throw HIDError.noVendorCollection(usagePage: usagePage)
    }

    /// Find the control collection for a device: the interface declaring `usagePage`.
    /// Falls back to any vendor-defined collection (0xFF00+) when the exact page is absent,
    /// because sibling models sometimes renumber it.
    public static func findControlCollection(
        vendorID: UInt16,
        productID: UInt16,
        usagePage: UInt16,
        allowVendorFallback: Bool = true
    ) throws -> HIDCollection {
        let candidates = enumerate(vendorID: vendorID, productID: productID)
        guard !candidates.isEmpty else {
            throw HIDError.noMatchingDevice(vid: vendorID, pid: productID)
        }
        if let exact = candidates.first(where: { $0.declares(usagePage: usagePage) }) {
            return exact
        }
        if allowVendorFallback, let vendorish = candidates.first(where: { $0.isVendorDefined }) {
            return vendorish
        }
        throw HIDError.noVendorCollection(usagePage: usagePage)
    }
}
