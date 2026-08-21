//
//  HIDTransport.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Feature and output reports over IOHIDManager.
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

/// Thin, honest wrapper around IOHIDDevice report I/O.
///
/// Everything the AK980 family understands is a HID **report id 0** (unnumbered)
/// report carrying a 64-byte payload. On Windows the vendor app passes a 65-byte
/// buffer whose byte 0 is the report id; macOS wants the report id as a separate
/// argument and the payload without it. `Frame` stores the Windows-style 65-byte
/// wire view so the byte offsets in the protocol docs line up 1:1, and this
/// transport strips byte 0 on the way out.
public final class HIDTransport {

    public let collection: HIDCollection
    private var isOpen = false
    /// Set from the CLI to print every byte we push. Reverse engineering is
    /// unforgiving; being able to see the wire matters more than tidy output.
    public var traceHandler: ((String) -> Void)?

    public init(collection: HIDCollection) {
        self.collection = collection
    }

    /// Take the collection out of macOS's normal HID event routing.
    ///
    /// Without this, output reports we send to a vendor collection get dispatched
    /// through the system HID path and land on the boot keyboard's LED report
    /// instead — observed directly: the same RGB command works as a feature
    /// report and does nothing as an output report, while the num-lock indicator
    /// blinks. Seizing detaches the collection so reports go where addressed.
    ///
    /// Only ever seize a **vendor** collection. Seizing the boot keyboard would
    /// stop typing working for as long as we hold it.
    public var seizeOnOpen = false

    public func open() throws {
        guard !isOpen else { return }
        if collection.isVendorDefined, seizeOnOpen {
            let seized = IOHIDDeviceOpen(collection.device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
            if seized == kIOReturnSuccess {
                isOpen = true
                traceHandler?("   opened with SEIZE on usage page 0x\(String(collection.primaryUsagePage, radix: 16))")
                return
            }
            traceHandler?("   seize failed (0x\(String(UInt32(bitPattern: seized), radix: 16))), falling back to a normal open")
        }
        let result = IOHIDDeviceOpen(collection.device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else { throw HIDError.openFailed(result) }
        isOpen = true
    }

    public func close() {
        if listening {
            IOHIDDeviceUnscheduleFromRunLoop(
                collection.device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            listening = false
        }
        if let buffer = inputBuffer {
            buffer.deallocate()
            inputBuffer = nil
        }
        guard isOpen else { return }
        IOHIDDeviceClose(collection.device, IOOptionBits(kIOHIDOptionsTypeNone))
        isOpen = false
    }

    deinit { close() }

    // MARK: - Writing

    /// Send a frame as a FEATURE report. This is the transport the vendor uses for
    /// every control command whose effect we have confirmed on hardware.
    public func writeFeature(_ frame: Frame) throws {
        try send(frame, reportType: kIOHIDReportTypeFeature, label: "FEATURE")
    }

    /// Send a frame as an OUTPUT report, padded to the collection's declared
    /// output-report size.
    ///
    /// This matters: 0xFF13 declares 64-byte output reports but 0xFF68 declares
    /// **4096**, and a HID write must match the declared length. The vendor does
    /// the same thing — its write helper mallocs a full-size report buffer and
    /// copies only the meaningful leading bytes into it.
    public func writeOutput(_ frame: Frame) throws {
        guard isOpen else { throw HIDError.notOpen }
        var payload = frame.payload
        let declared = collection.maxOutputReportSize
        if declared > payload.count {
            payload.append(contentsOf: [UInt8](repeating: 0, count: declared - payload.count))
        }
        traceHandler?("→ OUTPUT  id=\(frame.reportID) len=\(payload.count)  \(HexDump.line(payload, limit: 24))")
        let result = payload.withUnsafeBufferPointer { buffer -> IOReturn in
            IOHIDDeviceSetReport(
                collection.device,
                kIOHIDReportTypeOutput,
                CFIndex(frame.reportID),
                buffer.baseAddress!,
                CFIndex(payload.count)
            )
        }
        guard result == kIOReturnSuccess else {
            throw HIDError.setReportFailed(result, reportID: frame.reportID, length: payload.count)
        }
    }

    private func send(_ frame: Frame, reportType: IOHIDReportType, label: String) throws {
        guard isOpen else { throw HIDError.notOpen }
        let reportID = frame.reportID
        let payload = frame.payload
        traceHandler?("→ \(label) id=\(reportID) len=\(payload.count)  \(HexDump.line(payload, limit: 24))")
        let result = payload.withUnsafeBufferPointer { buffer -> IOReturn in
            IOHIDDeviceSetReport(
                collection.device,
                reportType,
                CFIndex(reportID),
                buffer.baseAddress!,
                CFIndex(payload.count)
            )
        }
        guard result == kIOReturnSuccess else {
            throw HIDError.setReportFailed(result, reportID: reportID, length: payload.count)
        }
    }

    /// Write raw bytes with an explicit length — used by the 4 KiB bulk TFT path,
    /// which does not fit the 64-byte frame model.
    public func writeRaw(_ bytes: [UInt8], reportID: UInt8 = 0, feature: Bool) throws {
        guard isOpen else { throw HIDError.notOpen }
        let reportType: IOHIDReportType = feature ? kIOHIDReportTypeFeature : kIOHIDReportTypeOutput
        traceHandler?("→ RAW\(feature ? "F" : "O") id=\(reportID) len=\(bytes.count)  \(HexDump.line(bytes, limit: 24))")
        let result = bytes.withUnsafeBufferPointer { buffer -> IOReturn in
            IOHIDDeviceSetReport(
                collection.device,
                reportType,
                CFIndex(reportID),
                buffer.baseAddress!,
                CFIndex(bytes.count)
            )
        }
        guard result == kIOReturnSuccess else {
            throw HIDError.setReportFailed(result, reportID: reportID, length: bytes.count)
        }
    }

    // MARK: - Reading via input reports

    /// Collects input reports delivered on the interrupt-IN endpoint.
    ///
    /// The 0xFF13 report descriptor declares a 64-byte **Input** report
    /// (`09 02 81 02`) alongside the output and feature ones. That is how the
    /// firmware answers a query. `IOHIDDeviceGetReport(kIOHIDReportTypeFeature)`
    /// does NOT reach it — it reads back the feature buffer, which echoes the
    /// request with a placeholder byte, and looks convincingly like a real reply
    /// until you notice the answer never changes.
    private final class InputSink {
        var reports: [[UInt8]] = []
    }

    private let sink = InputSink()
    private var inputBuffer: UnsafeMutablePointer<UInt8>?
    private var listening = false

    public func startListening(reportSize: Int = Wire.payloadSize) {
        guard !listening else { return }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: reportSize)
        buffer.initialize(repeating: 0, count: reportSize)
        inputBuffer = buffer

        IOHIDDeviceRegisterInputReportCallback(
            collection.device,
            buffer,
            reportSize,
            { context, _, _, _, _, report, reportLength in
                guard let context, reportLength > 0 else { return }
                let sink = Unmanaged<InputSink>.fromOpaque(context).takeUnretainedValue()
                sink.reports.append(Array(UnsafeBufferPointer(start: report, count: reportLength)))
            },
            Unmanaged.passUnretained(sink).toOpaque()
        )
        IOHIDDeviceScheduleWithRunLoop(
            collection.device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        listening = true
    }

    /// Discard anything already queued, so a reply cannot be confused with an
    /// earlier one.
    public func flushInput() {
        sink.reports.removeAll()
    }

    /// Wait for the next input report. Returns nil on timeout rather than
    /// fabricating an answer.
    @discardableResult
    public func readInput(timeout: TimeInterval = 0.5) -> [UInt8]? {
        startListening()
        let deadline = Date().addingTimeInterval(timeout)
        while sink.reports.isEmpty && Date() < deadline {
            CFRunLoopRunInMode(.defaultMode, 0.01, true)
        }
        guard !sink.reports.isEmpty else { return nil }
        let report = sink.reports.removeFirst()
        traceHandler?("← INPUT   len=\(report.count)  \(HexDump.line(report, limit: 24))")
        return report
    }

    /// Drain everything that arrives over `duration`. Useful for watching what
    /// the keyboard volunteers when you press a key or turn the knob.
    public func collectInput(duration: TimeInterval) -> [[UInt8]] {
        startListening()
        let deadline = Date().addingTimeInterval(duration)
        while Date() < deadline {
            CFRunLoopRunInMode(.defaultMode, 0.05, true)
        }
        let all = sink.reports
        sink.reports.removeAll()
        return all
    }

    // MARK: - Reading via feature reports

    /// Read a FEATURE report back. Returns the payload without the report id byte.
    public func readFeature(reportID: UInt8 = 0, length: Int = Wire.payloadSize) throws -> [UInt8] {
        guard isOpen else { throw HIDError.notOpen }
        var buffer = [UInt8](repeating: 0, count: length)
        var actual = CFIndex(length)
        let result = buffer.withUnsafeMutableBufferPointer { pointer -> IOReturn in
            IOHIDDeviceGetReport(
                collection.device,
                kIOHIDReportTypeFeature,
                CFIndex(reportID),
                pointer.baseAddress!,
                &actual
            )
        }
        guard result == kIOReturnSuccess else {
            throw HIDError.getReportFailed(result, reportID: reportID)
        }
        let received = Array(buffer.prefix(max(0, Int(actual))))
        traceHandler?("← FEATURE id=\(reportID) len=\(received.count)  \(HexDump.line(received, limit: 24))")
        return received
    }
}

public enum HexDump {
    public static func line(_ bytes: [UInt8], limit: Int = 32) -> String {
        let shown = bytes.prefix(limit).map { String(format: "%02x", $0) }.joined(separator: " ")
        return bytes.count > limit ? "\(shown) … (+\(bytes.count - limit))" : shown
    }

    public static func block(_ bytes: [UInt8], width: Int = 16) -> String {
        stride(from: 0, to: bytes.count, by: width).map { offset in
            let slice = Array(bytes[offset..<min(offset + width, bytes.count)])
            let hex = slice.map { String(format: "%02x", $0) }.joined(separator: " ")
            let ascii = slice.map { $0 >= 0x20 && $0 < 0x7F ? String(UnicodeScalar($0)) : "." }.joined()
            let padded = hex.padding(toLength: max(hex.count, width * 3 - 1), withPad: " ", startingAt: 0)
            return String(format: "%08x  ", UInt32(offset)) + padded + "  |" + ascii + "|"
        }.joined(separator: "\n")
    }
}
