//
//  DeviceProfile.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  USB identities and what each link exposes.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation

/// What we know about a specific model, and how we know it. As of 2026-08-19
/// the V2's USB identity is confirmed against a physical unit; the per-command
/// byte layouts still carry their individual confidence levels (see Wire.swift).
public struct DeviceProfile: Sendable {
    public let name: String
    public let vendorID: UInt16
    public let productID: UInt16
    public let controlUsagePage: UInt16
    public let ledCount: Int
    public let screen: TFT.Geometry?
    public let verified: Bool

    public static let ak980pro = DeviceProfile(
        name: "AJAZZ AK980 PRO",
        vendorID: 0x0C45,          // Microdia / Sonix SN32F299
        productID: 0x8009,
        controlUsagePage: 0xFF13,
        ledCount: 128,
        screen: .ak980,
        verified: true
    )

    /// OBSERVED 2026-08-19 on Davood's unit over Bluetooth LE: the keyboard
    /// reports vendor 0x0C45 (matching the PRO) with product id 0xFEFE and a
    /// product string of "AK980 PRO-1". 0xFEFE is a generic BLE-HID product id,
    /// and over this link macOS sees only usage page 0x0001 usage 0x0006 — the
    /// boot keyboard. There is no vendor collection on Bluetooth, so no
    /// configuration command can work over it. Connect USB-C or the 2.4 GHz
    /// dongle for anything in this library to do something.
    public static let ak980v2Bluetooth = DeviceProfile(
        name: "AJAZZ AK980 V2 (Bluetooth — boot keyboard only)",
        vendorID: 0x0C45,
        productID: 0xFEFE,
        controlUsagePage: 0x0001,
        ledCount: 128,
        screen: nil,
        verified: false
    )

    /// INVESTIGATED 2026-08-21 on Davood's unit over the 2.4 GHz dongle.
    ///
    /// The dongle shares Bluetooth's product id, 0xFEFE, but is a different
    /// animal: it enumerates as "AJAZZ AK980 PRO 2.4G" over USB transport and
    /// **does** expose vendor collections, where Bluetooth exposes none.
    ///
    ///   0c45:fefe  usage page 0xFF59 usage 0x61   64-byte in + out
    ///   0c45:fefe  usage page 0xFF60 usage 0x61   32-byte in + out
    ///   0c45:fefe  usage page 0x000C usage 0x01   consumer controls
    ///   0c45:fefe  usage page 0x0001 usage 0x06   boot keyboard
    ///   0c45:fefe  usage page 0x0001 usage 0x02   mouse
    ///
    /// Both descriptors declare Input (0x81 0x02) and Output (0x91 0x02) and
    /// **no Feature report at all** — there is no 0xB1 item in either. Every
    /// control command we send over the cable is a feature report, so the wired
    /// path cannot work here whatever the opcodes are.
    ///
    /// Sending the same commands as output reports on both pages was tried with
    /// the keyboard demonstrably awake and typing: macOS accepted every write,
    /// the firmware ignored all of them, and nothing ever came back on the input
    /// pipe. The eight-variant RTC sweep was run over 0xFF59 too; none of the
    /// eight landed.
    ///
    /// So the channel is real and the framing is not ours. That agrees with the
    /// vendor binary, which carries separate wireless builders — macros go out
    /// as 0x0B 0x1C rather than 0x09 0x1C, and the clock carries an extra
    /// 0x0C 0x10. Settling it needs a USB capture of the Windows software
    /// driving the keyboard over the dongle; guessing has been exhausted.
    public static let ak980v2Dongle = DeviceProfile(
        name: "AJAZZ AK980 V2 (2.4 GHz — vendor channel present, framing unknown)",
        vendorID: 0x0C45,
        productID: 0xFEFE,
        controlUsagePage: 0xFF59,
        ledCount: 128,
        screen: nil,
        verified: false
    )

    /// CONFIRMED 2026-08-19 on Davood's unit over USB-C. The V2 is
    /// byte-for-byte the same USB identity as the documented PRO:
    ///
    ///   0c45:8009  usage page 0xFF13 usage 0x01   <- vendor control channel
    ///   0c45:8009  usage page 0xFF68 usage 0x61   <- second vendor collection
    ///   0c45:8009  usage page 0x0001 usage 0x06   <- boot keyboard
    ///   0c45:8009  usage page 0x000C usage 0x01   <- consumer controls
    ///
    /// It even reports its product string as "AK980 PRO". Every published
    /// protocol note for the PRO therefore applies unchanged.
    public static let ak980v2 = DeviceProfile(
        name: "AJAZZ AK980 V2",
        vendorID: 0x0C45,
        productID: 0x8009,
        controlUsagePage: 0xFF13,
        ledCount: 128,
        screen: .ak980,
        verified: true
    )

    /// The second vendor collection the keyboard exposes. Its purpose is
    /// unknown — a plausible candidate for the 4 KiB bulk screen path, which
    /// needs a transport the 0xFF13 collection may not provide. Reach it with
    /// `ajazzctl <command> --usage-page 0xff68`.
    public static let secondaryUsagePage: UInt16 = 0xFF68

    public static let known: [DeviceProfile] = [.ak980pro, .ak980v2, .ak980v2Bluetooth]

    /// Generic BLE-HID product id. Seeing this means we are on the Bluetooth
    /// link, where the vendor channel does not exist.
    public static let bluetoothProductID: UInt16 = 0xFEFE

    /// Vendor ids seen across the AJAZZ line. Used by `probe` to guess which of
    /// the many HID collections on the machine belong to a keyboard we care about.
    public static let candidateVendorIDs: [UInt16] = [
        0x0C45,   // Microdia — Sonix-based AK980 / AK820 Pro family
        0x3151,   // SONiX prefix used by the VIA-capable models
        0x8009,   // seen reported as a vendor id on some AK820 Pro units
        0x05AC,   // Apple — listed only so probe can point out false matches
    ]

    public func withOverrides(vendorID: UInt16? = nil, productID: UInt16? = nil,
                              usagePage: UInt16? = nil) -> DeviceProfile {
        DeviceProfile(
            name: name,
            vendorID: vendorID ?? self.vendorID,
            productID: productID ?? self.productID,
            controlUsagePage: usagePage ?? self.controlUsagePage,
            ledCount: ledCount,
            screen: screen,
            verified: verified
        )
    }
}
