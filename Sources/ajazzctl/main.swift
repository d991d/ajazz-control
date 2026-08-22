//
//  main.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Command-line tool and protocol probes.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import AjazzKit
import SportsKit

// A hand-rolled argument parser, deliberately: this tool needs to run the moment
// it is cloned, on a Mac that may have no network, with no package resolution.

struct Args {
    let command: String
    let positional: [String]
    private let flags: [String: String]
    private let switches: Set<String>

    init(_ argv: [String]) {
        var rest = argv
        command = rest.isEmpty ? "help" : rest.removeFirst()
        var positional: [String] = []
        var flags: [String: String] = [:]
        var switches: Set<String> = []
        var index = 0
        while index < rest.count {
            let token = rest[index]
            if token.hasPrefix("--") {
                let name = String(token.dropFirst(2))
                if let eq = name.firstIndex(of: "=") {
                    flags[String(name[name.startIndex..<eq])] = String(name[name.index(after: eq)...])
                } else if index + 1 < rest.count, !rest[index + 1].hasPrefix("--") {
                    flags[name] = rest[index + 1]
                    index += 1
                } else {
                    switches.insert(name)
                }
            } else {
                positional.append(token)
            }
            index += 1
        }
        self.positional = positional
        self.flags = flags
        self.switches = switches
    }

    func has(_ name: String) -> Bool { switches.contains(name) || flags[name] != nil }
    func string(_ name: String) -> String? { flags[name] }
    func int(_ name: String) -> Int? { flags[name].flatMap { Int($0, radix: 10) } }
    func hex(_ name: String) -> UInt16? {
        guard var text = flags[name] else { return nil }
        if text.hasPrefix("0x") || text.hasPrefix("0X") { text = String(text.dropFirst(2)) }
        return UInt16(text, radix: 16)
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
    exit(1)
}

let usage = """
ajazzctl — userspace control for AJAZZ AK980-family keyboards on macOS

Written by d991d · https://github.com/d991d/ajazz-control · MIT licensed

USAGE
  ajazzctl <command> [options]

DISCOVERY
  probe [--all]              List HID collections and flag the vendor control channel.
                             Start here. Run it once over USB-C, once over the 2.4 GHz
                             dongle, and compare.
  descriptor                 Dump the raw HID report descriptor of the control collection.

CONFIRMED COMMANDS  (byte layout verified on AK980-family hardware)
  time                       Sync the keyboard clock to this Mac's clock.
  timetest [--pause 6] [--variant N]
                             Sweep candidate RTC encodings and watch the panel.
  clockprobe                 Write a distinctive clock value to reveal the
                             field-to-byte-offset mapping.
  battery                    Read charge percentage.
  firmware                   Read firmware version.
  listen [--seconds 10]      Watch what the keyboard sends unprompted.

RGB  (derived from vendor-binary analysis — verify visually)
  modes                      List the 20 firmware lighting effects.
  rgb <mode> [--color <hex|name>] [--brightness 0-5] [--speed 0-5]
      [--direction left|down|up|right] [--rainbow]
  brightness <0-100>

SCREEN  (unverified — expect to experiment)
  screen <image.png|anim.gif>
      [--transport chunked-output|chunked-feature|bulk]
      [--width 240] [--height 135] [--header-bytes 0|256]
      [--little-endian] [--delay-ms 2] [--no-ack] [--dry-run]
  testpattern [same options]  Upload a labelled orientation/byte-order test image.
  screenfill <colour>        Fill the whole panel with one flat colour.

LIVE SPORT
  sports [--leagues eng.1,nfl,...] [--team "Man United"]
                             [--seconds 6] [--cards 3]   dwell per card, and how
                             many to rotate through
         [--seconds 6] [--no-f1] [--preview]
                             Fetch live scores and put them on the screen.
                             --preview writes PNGs instead, to check layouts.

KEYS
  key --layer 0 --row 2 --col 3 --code 0x0004
  layer <index>
  settings [--disable-winkey] [--disable-altf4] [--disable-alttab]
           [--fn-toggle] [--sleep-minutes N] [--response 1-5]

LOCK INDICATORS  (the Num/Caps/Scroll icons on the panel)
  leds --probe                Try each LED report id with Num Lock set, watching
                              the panel. Start here — macOS never sets the Num
                              Lock bit itself, so that icon is dark on a Mac.
  leds --num [--hold]         Turn the Num Lock icon on. --hold re-sends it every
                              second, since macOS reasserts its own LED state.
  leds --num --caps --id 1    Several at once, on a specific report id.
  leds                        All indicators off.

GLOBAL OPTIONS
  --vid 0x0c45  --pid 0x8009  --usage-page 0xff13   Override device matching.
  --trace                                           Print every byte sent and received.
  --dry-run                                         Build the frames, send nothing.

Nothing here installs a kernel extension or needs elevated privileges. All of it
talks to the keyboard's vendor HID collection from userspace.
"""

let args = Args(Array(CommandLine.arguments.dropFirst()))

func resolveProfile() -> DeviceProfile {
    DeviceProfile.ak980v2.withOverrides(
        vendorID: args.hex("vid"),
        productID: args.hex("pid"),
        usagePage: args.hex("usage-page")
    )
}

func tracer() -> ((String) -> Void)? {
    args.has("trace") ? { print($0) } : nil
}

func openKeyboard() throws -> Keyboard {
    let profile = resolveProfile()
    let keyboard = try Keyboard.open(profile: profile, trace: tracer(),
                                     seize: args.has("seize"))
    keyboard.useOutputReports = args.has("via-output")
    let collection = keyboard.transport.collection
    FileHandle.standardError.write(Data("""
    using: \(collection.product.isEmpty ? "(unnamed)" : collection.product) \
    [\(String(format: "%04x:%04x", collection.vendorID, collection.productID))] \
    usage \(String(format: "0x%04X/0x%04X", collection.primaryUsagePage, collection.primaryUsage)) \
    via \(collection.transport)

    """.utf8))
    return keyboard
}

func geometryFromArgs() -> TFT.Geometry {
    // Derive every fallback from the library's own defaults. Repeating literals
    // here once let a stale 0 shadow the corrected 256-byte header and silently
    // undo the fix.
    let base = TFT.Geometry()
    let rotation = TFT.Rotation(rawValue: args.string("rotate") ?? "") ?? base.rotation
    return TFT.Geometry(
        width: args.int("width") ?? base.width,
        height: args.int("height") ?? base.height,
        maxFrames: args.int("max-frames") ?? base.maxFrames,
        pixelHeaderBytes: args.int("header-bytes") ?? base.pixelHeaderBytes,
        // Little-endian is the confirmed default; --big-endian is the escape hatch.
        bigEndian: args.has("big-endian"),
        rotation: rotation
    )
}

// MARK: - Commands

func commandProbe() {
    let showAll = args.has("all")
    let collections = HIDDiscovery.enumerate()
    let interesting = collections.filter {
        showAll || DeviceProfile.candidateVendorIDs.contains($0.vendorID)
            || $0.product.lowercased().contains("ajazz")
            || $0.manufacturer.lowercased().contains("ajazz")
            || $0.isVendorDefined
    }
    if interesting.isEmpty {
        print("No candidate devices found. Try `ajazzctl probe --all` to see everything macOS enumerates.")
        return
    }
    print("Found \(interesting.count) HID collection(s):\n")
    for collection in interesting {
        let vendorFlag = collection.isVendorDefined ? "  <-- vendor-defined: this is the control channel" : ""
        let title = collection.product.isEmpty ? "(unnamed)" : collection.product
        print(String(format: "  %04x:%04x  ", collection.vendorID, collection.productID) + title)
        print("    manufacturer   : \(collection.manufacturer.isEmpty ? "(none)" : collection.manufacturer)")
        print("    transport      : \(collection.transport)  location 0x\(String(collection.locationID, radix: 16))")
        print(String(format: "    primary usage  : page 0x%04X usage 0x%04X",
                     collection.primaryUsagePage, collection.primaryUsage) + vendorFlag)
        if collection.usagePairs.count > 1 {
            let pairs = collection.usagePairs
                .map { String(format: "0x%04X/0x%04X", $0.usagePage, $0.usage) }
                .joined(separator: ", ")
            print("    all collections: \(pairs)")
        }
        print("    report sizes   : in \(collection.maxInputReportSize)  out \(collection.maxOutputReportSize)  feature \(collection.maxFeatureReportSize)")
        if let descriptor = collection.reportDescriptor {
            print("    descriptor     : \(descriptor.count) bytes")
        }
        print("")
    }

    // Bluetooth is a dead end for configuration; say so before anything else.
    let bluetoothLinks = interesting.filter {
        $0.vendorID == DeviceProfile.ak980pro.vendorID
            && ($0.productID == DeviceProfile.bluetoothProductID
                || $0.transport.lowercased().contains("bluetooth"))
    }
    if !bluetoothLinks.isEmpty {
        print("""
        The keyboard is on BLUETOOTH.

        Over Bluetooth macOS sees only the boot keyboard (usage page 0x0001,
        usage 0x0006). The vendor control collection is not exposed on this link,
        so no command in this tool can reach the firmware. Typing works;         configuration does not.

        Connect the USB-C cable or the 2.4 GHz dongle, switch the keyboard to that
        mode, and run `ajazzctl probe` again.

        """)
    }

    let expected = DeviceProfile.ak980pro
    if let match = interesting.first(where: {
        $0.vendorID == expected.vendorID && $0.productID == expected.productID
    }) {
        print("This matches the documented AK980 PRO identity (\(String(format: "%04x:%04x", expected.vendorID, expected.productID))).")
        if match.declares(usagePage: expected.controlUsagePage) || interesting.contains(where: { $0.declares(usagePage: expected.controlUsagePage) }) {
            print("Usage page 0xFF13 is present, so the documented protocol should apply as-is.")
        } else {
            print("Usage page 0xFF13 is NOT present. Note which vendor page is, and pass it with --usage-page.")
        }
    } else {
        print("No 0c45:8009 match. Your V2 uses different ids — note the vendor-defined line above")
        print("and re-run other commands with --vid / --pid / --usage-page set to it.")
    }
}

func commandDescriptor() throws {
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    guard let descriptor = keyboard.transport.collection.reportDescriptor else {
        print("This collection exposes no report descriptor.")
        return
    }
    print("HID report descriptor, \(descriptor.count) bytes:\n")
    print(HexDump.block([UInt8](descriptor)))
}

func commandTime() throws {
    if args.has("dry-run") {
        for frame in Wire.timeSyncSequence(from: Date()) { print(frame.hex) }
        return
    }
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    try keyboard.syncTime()
    print("Clock pushed. Look at the keyboard screen — if the time is right, the transport works.")
}

func reportQuery(_ label: String, _ result: Keyboard.QueryResult) {
    if let input = result.inputReport {
        print("  input report   : \(HexDump.line(input, limit: 20))")
    } else {
        print("  input report   : none within the timeout")
    }
    if let feature = result.featureReadback {
        print("  feature echo   : \(HexDump.line(feature, limit: 20))  (not an answer)")
    }
}

func commandBattery() throws {
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    let result = try keyboard.query(Wire.batteryQuery())
    print("Battery query:")
    reportQuery("battery", result)
    if let input = result.inputReport, let percent = Wire.parseBattery(input) {
        print("  → \(percent)%")
    } else {
        print("  → no plausible percentage. On USB power the firmware may simply")
        print("    not report one; try again on battery, or on the 2.4 GHz dongle.")
    }
}

func commandFirmware() throws {
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    let result = try keyboard.query(Wire.firmwareQuery())
    print("Firmware query:")
    reportQuery("firmware", result)
    if let input = result.inputReport, let version = Wire.parseFirmware(input) {
        print("  → \(version)")
    } else {
        print("  → no version in the reply.")
    }
}

/// Write a clock value chosen so the panel reveals the field mapping.
///
/// Every field gets a different single-digit value. Single digits are identical
/// in binary and BCD, so this isolates *where* each field is read from without
/// the encoding question confusing the result. Whatever the panel displays maps
/// directly back to a byte offset.
func commandClockProbe() throws {
    var parts = DateComponents()
    parts.year   = args.int("year")   ?? 2021
    parts.month  = args.int("month")  ?? 2
    parts.day    = args.int("day")    ?? 3
    parts.hour   = args.int("hour")   ?? 4
    parts.minute = args.int("minute") ?? 5
    parts.second = args.int("second") ?? 6

    guard let target = Calendar.current.date(from: parts) else {
        fail("could not build that date")
    }

    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    // Goes through the same corrected path as `time`: 35 ms pacing, readback
    // after each packet. If this moves the panel, clock sync works.
    try keyboard.syncTime(target)

    let shown = DateFormatter()
    shown.dateFormat = "yyyy/MM/dd  HH:mm:ss"
    print("""
    Wrote a deliberately wrong time so the result is unambiguous.

    The clock page should now read:

        \(shown.string(from: target))

    If it does, host clock sync works and `ajazzctl time` will keep it correct.
    If it still shows the real time, the write is not landing.
    """)
}

/// Sweep the candidate RTC encodings, pausing so the panel can be read between
/// each. Each variant writes a distinct hour and day, so the screen itself
/// reports which encoding the firmware accepted.
func commandTimeTest() throws {
    let pause = Double(args.int("pause") ?? 6)
    let only = args.int("variant")
    let keyboard = try openKeyboard()
    defer { keyboard.close() }

    let variants = only.flatMap { TimeVariant(rawValue: $0) }.map { [$0] } ?? TimeVariant.allCases

    print("""
    Sweeping \(variants.count) candidate RTC encodings.

    Put the keyboard on its CLOCK page and watch it. Each variant writes a
    different hour and day. Whichever numbers you see appear on the panel tell
    us which encoding works — note every one you see, not just the last.

    """)

    for variant in variants {
        print(String(format: "  [%d/8] %@", variant.rawValue, variant.name))
        print("        \(variant.rationale)")
        print("        → screen should read  \(variant.probeHour):11  on day \(variant.probeDay), June")
        for frame in variant.frames() {
            if variant.usesOutputReports {
                try keyboard.transport.writeOutput(frame)
            } else {
                try keyboard.transport.writeFeature(frame)
            }
            Thread.sleep(forTimeInterval: 0.006)
        }
        Thread.sleep(forTimeInterval: pause)
        print("")
    }

    print("""
    Sweep finished.

    Tell me which hour values you saw on the panel. If none of them appeared,
    the clock is driven by something outside this envelope entirely and a USB
    capture from the Windows software is the way to settle it.

    Restoring the real time with the baseline encoding now.
    """)
    try keyboard.syncTime()
}

/// Send exactly one screen header plus one chunk, four different ways, and
/// report anything that comes back. Isolates the acknowledgement question
/// without sitting through a 2324-packet upload.
func commandScreenPing() throws {
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    let transport = keyboard.transport
    transport.startListening()

    let geometry = geometryFromArgs()
    let total = TFT.chunkCount(streamBytes: geometry.pixelHeaderBytes + geometry.frameBytes)
    let header = TFT.chunkedHeader(totalChunks: total)
    let chunk = TFT.chunkedPayload(index: 0, bytes: ArraySlice([UInt8](repeating: 0xF0, count: 28)))

    func attempt(_ label: String, _ frame: Frame, feature: Bool) {
        print("\n--- \(label) ---")
        print("  sent    : \(HexDump.line(frame.bytes, limit: 12))")
        transport.flushInput()
        do {
            if feature { try transport.writeFeature(frame) } else { try transport.writeOutput(frame) }
        } catch {
            print("  write   : FAILED — \(error)")
            return
        }
        var got: [[UInt8]] = []
        for _ in 0..<10 {
            if let reply = transport.readInput(timeout: 0.03) { got.append(reply) }
        }
        if got.isEmpty {
            print("  input   : nothing")
        } else {
            for reply in got { print("  input   : \(HexDump.line(reply, limit: 12))") }
        }
        if let feat = try? transport.readFeature() {
            print("  feature : \(HexDump.line(feat, limit: 12))")
        }
    }

    print("Probing the screen endpoint. Expecting an echo of bytes 1-3.")
    attempt("header as OUTPUT report", header, feature: false)
    attempt("header as FEATURE report", header, feature: true)
    attempt("chunk 0 as OUTPUT report", chunk, feature: false)
    attempt("chunk 0 as FEATURE report", chunk, feature: true)

    print("""

    Reading this: an "input" line whose first three bytes match the sent frame's
    bytes 1-3 is the acknowledgement we need. A feature line that merely repeats
    what we sent is an echo of our own buffer, not an answer.
    """)
}

/// Watch the interrupt-IN endpoint. Whatever the keyboard volunteers when you
/// press keys, turn the knob or change modes shows up here — which is how we
/// learn the parts of the protocol no decompile covers.
func commandListen() throws {
    let seconds = Double(args.int("seconds") ?? 10)
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    print("Listening on the vendor collection for \(Int(seconds))s.")
    print("Press keys, turn the knob, change screen pages — anything the")
    print("keyboard sends back will appear below.\n")
    let reports = keyboard.transport.collectInput(duration: seconds)
    if reports.isEmpty {
        print("Nothing arrived. This collection may only speak when spoken to.")
    } else {
        for (index, report) in reports.enumerated() {
            print(String(format: "  %3d  ", index) + HexDump.line(report, limit: 24))
        }
        print("\n\(reports.count) report(s).")
    }
}

func commandModes() {
    print("Firmware lighting effects (opcode 0x13):\n")
    for mode in LightingMode.allCases {
        let label = mode.name.padding(toLength: 12, withPad: " ", startingAt: 0)
        print(String(format: "  0x%02X  ", mode.rawValue) + label + " " + mode.summary)
    }
}

func commandRGB() throws {
    guard let name = args.positional.first, let mode = LightingMode.named(name) else {
        fail("unknown lighting mode. Run `ajazzctl modes` for the list.")
    }
    let color = args.string("color").flatMap { RGB(hex: $0) } ?? RGB(red: 255, green: 255, blue: 255)
    let direction: Direction = {
        switch args.string("direction")?.lowercased() {
        case "down": return .down
        case "up": return .up
        case "right": return .right
        default: return .left
        }
    }()
    let frames = Wire.rgbModeSequence(
        mode: mode, red: color.red, green: color.green, blue: color.blue,
        rainbow: args.has("rainbow"),
        brightness: UInt8(args.int("brightness") ?? 5),
        speed: UInt8(args.int("speed") ?? 3),
        direction: direction)

    if args.has("dry-run") {
        for frame in frames { print(frame.hex) }
        return
    }
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    try keyboard.setLightingMode(mode, color: color, rainbow: args.has("rainbow"),
                                 brightness: UInt8(args.int("brightness") ?? 5),
                                 speed: UInt8(args.int("speed") ?? 3),
                                 direction: direction)
    print("Set lighting mode to \(mode.name).")
}

func commandBrightness() throws {
    guard let value = args.positional.first.flatMap({ Int($0) }) else {
        fail("usage: ajazzctl brightness <0-100>")
    }
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    try keyboard.setBrightness(UInt8(clamping: value))
    print("Brightness set to \(value).")
}

func transportModeFromArgs() -> Keyboard.ScreenTransport {
    switch args.string("transport")?.lowercased() {
    case "chunked-feature": return .chunkedFeature
    case "ff68", "bulk-collection": return .bulkCollection
    case "bulk-feature", "bf": return .bulkFeature
    case "split", "bulk-split": return .bulkSplit
    case "bulk": return .bulk
    case "chunked", "chunked-output": return .chunkedOutput
    // The split path is the only one the firmware commits on macOS: control
    // frames as feature reports on 0xFF13, 4 KiB pixel blocks as output reports
    // on 0xFF68. Confirmed by the save packet being ACCEPTED.
    default: return .bulkSplit
    }
}

func uploadFrames(_ requested: [DecodedFrame]) throws {
    let geometry = geometryFromArgs()

    // CONFIRMED on hardware: a single-frame upload is accepted, committed, and
    // then discarded — the panel never shows it. A four-frame animation renders
    // immediately. Every screen asset the vendor ships is multi-frame (its
    // default is 240x135 x 135 frames), so the firmware evidently treats the
    // buffer as an animation and a one-frame one as degenerate.
    //
    // Sending a still twice costs 3 seconds and makes it display.
    // Stills go up as a single frame with delay 0, which is what the frame
    // table expects. The earlier duplication was a workaround for the malformed
    // config packet and is no longer needed.
    // A delay byte holds at most 508 ms, so a longer dwell becomes repeated
    // frames. Bounded, because every repeat is another 65 KB up the wire.
    let budget = args.int("max-frames") ?? min(12, geometry.maxFrames)
    let frames = TFT.expandForDwell(requested, maxFrames: budget)
    let encoded = frames.map {
        TFT.encodeRGB565(rgba: $0.rgba, sourceWidth: $0.width, sourceHeight: $0.height, geometry: geometry)
    }
    let stream = TFT.buildStream(frames: encoded,
                                 delaysMilliseconds: frames.map(\.delayMilliseconds),
                                 geometry: geometry)
    let chunks = TFT.chunkCount(streamBytes: stream.count)
    let mode = transportModeFromArgs()
    // Per-chunk ACKs pace the transfer now; the delay is only a fallback for
    // when no acknowledgement arrives.
    let defaultDelayMs = (mode == .bulkSplit) ? 20 : 2
    let delay = Double(args.int("delay-ms") ?? defaultDelayMs) / 1000.0

    print("\(frames.count) frame(s), \(geometry.visualWidth)x\(geometry.visualHeight) "
          + "as seen (panel framebuffer \(geometry.width)x\(geometry.height), "
          + "rotate \(geometry.rotation.rawValue)), \(stream.count) bytes.")
    if mode == .bulkSplit {
        print("Split path: control on 0xFF13, \((stream.count + 4095) / 4096) blocks of 4 KiB on 0xFF68.")
    } else if mode == .bulkFeature {
        print("Bulk-over-feature path: \((stream.count + 63) / 64) packets of 64 bytes.")
    } else if mode == .bulk {
        print("Bulk path: \((stream.count + TFT.bulkChunkBytes - 1) / TFT.bulkChunkBytes) blocks of 4 KiB.")
    } else {
        let seconds = Double(chunks) * delay
        print("Chunked path: \(chunks) packets, roughly \(String(format: "%.0f", seconds))s (\(String(format: "%.1f", seconds / 60)) min).")
    }

    if args.has("dry-run") {
        print("\nDry run. First three packets:")
        print("  header: \(TFT.chunkedHeader(totalChunks: chunks).hex)")
        for index in 0..<min(2, chunks) {
            let start = index * TFT.chunkPayloadBytes
            let end = min(start + TFT.chunkPayloadBytes, stream.count)
            print("  chunk \(index): \(TFT.chunkedPayload(index: index, bytes: stream[start..<end]).hex)")
        }
        return
    }

    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    keyboard.progressLog = { message in
        FileHandle.standardError.write(Data(("  " + message + "\n").utf8))
    }
    keyboard.lcdIndex = UInt8(args.int("lcd") ?? 1)
    keyboard.configFormatByte = UInt8(args.int("cfg") ?? 3)
    keyboard.waitForScreenAck = !args.has("no-ack")
    keyboard.screenAckUnavailable = {
        FileHandle.standardError.write(Data("""

        The keyboard is not acknowledging packets, so this upload is running blind.

        Every screen packet is supposed to be answered by an input report echoing
        its header, and no input report has ever arrived on this Mac. That is
        almost always a missing permission:

            System Settings -> Privacy & Security -> Input Monitoring
            add Terminal, then quit and reopen Terminal

        Continuing without acknowledgement — expect a flickering or garbled panel.

        """.utf8))
    }
    var lastPercent = -1
    let attempts = args.int("retries") ?? 3
    var committed = false
    for attempt in 1...max(1, attempts) {
        if attempt > 1 {
            print("  retrying (\(attempt) of \(attempts)) — the firmware did not commit the last one")
            Thread.sleep(forTimeInterval: 0.4)
        }
        lastPercent = -1
        committed = try keyboard.uploadScreen(frames: frames, geometry: geometry,
                                              transportMode: mode, interChunkDelay: delay) { progress in
            let percent = Int(progress.fraction * 100)
            if percent != lastPercent {
                lastPercent = percent
                FileHandle.standardError.write(Data("\rsending… \(percent)%".utf8))
            }
        }
        FileHandle.standardError.write(Data("\n".utf8))
        if committed || mode != .bulkSplit { break }
    }

    if mode == .bulkSplit {
        print(committed
              ? "Committed. The firmware acknowledged the frame — look at the panel."
              : "Not committed. The firmware rejected the save; try --delay-ms 150.")
    } else {
        print("Sent. This path has no acknowledgement, so check the panel itself.")
    }
}

func commandScreen() throws {
    guard let path = args.positional.first else { fail("usage: ajazzctl screen <image>") }
    let geometry = geometryFromArgs()
    let frames = try ImageLoader.load(path: path, maxFrames: geometry.maxFrames)
    try uploadFrames(frames)
}

/// Ask the firmware which screen framings it will accept on the FEATURE
/// channel, using the status byte it returns as the answer.
///
/// Byte 3 of the read-back is 0x01 when a packet is accepted and 0xFF when it is
/// rejected — verified against commands known to work. That turns this from a
/// visual guessing game into a machine-readable question.
///
/// The candidate list is deliberately confined to opcodes already present in the
/// vendor binary. Sweeping unknown opcodes at a keyboard risks hitting something
/// like a firmware-update entry point, which is not a risk worth taking for
/// curiosity.
func commandScreenProbe() throws {
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    let transport = keyboard.transport

    func status(_ label: String, _ frame: Frame, prefix: [Frame] = []) {
        for pre in prefix {
            try? transport.writeFeature(pre)
            Thread.sleep(forTimeInterval: 0.035)
            _ = try? transport.readFeature()
        }
        do {
            try transport.writeFeature(frame)
        } catch {
            print(String(format: "  %-46s write failed", (label as NSString).utf8String != nil ? label : label))
            return
        }
        Thread.sleep(forTimeInterval: 0.035)
        guard let reply = try? transport.readFeature(), reply.count > 3 else {
            print("  \(label.padding(toLength: 46, withPad: " ", startingAt: 0)) no reply")
            return
        }
        let verdict: String
        switch reply[3] {
        case 0x01: verdict = "ACCEPTED"
        case 0xFF: verdict = "rejected"
        default:   verdict = String(format: "0x%02X ?", reply[3])
        }
        print("  \(label.padding(toLength: 46, withPad: " ", startingAt: 0)) \(verdict)")
    }

    let total = 2324

    print("Asking the firmware which screen framings it accepts.\n")

    var bare = Frame()
    bare[1] = 0x7F; bare[2] = 0x03; bare[4] = 0
    bare.setLE(UInt32(total), at: 5, width: 3)
    status("0x7F 0x03 bare (what the vendor writes)", bare)

    var commandFramed = Wire.command(0x7F)
    commandFramed[3] = 0x03
    commandFramed[5] = 0
    commandFramed.setLE(UInt32(total), at: 6, width: 3)
    status("0x04 0x7F 0x03 (command framing)", commandFramed)

    var bulkBare = Frame()
    bulkBare[1] = 0x72
    status("0x72 bare (bulk begin)", bulkBare)

    status("0x04 0x72 (bulk begin, command framing)", Wire.command(0x72))

    status("0x7F 0x03 bare, after 0x18", bare, prefix: [Wire.envelopeStart()])
    status("0x04 0x7F 0x03, after 0x18", commandFramed, prefix: [Wire.envelopeStart()])
    status("0x04 0x72, after 0x18", Wire.command(0x72), prefix: [Wire.envelopeStart()])

    print("""

    ACCEPTED on any line means the screen can be driven over feature reports,
    and the upload becomes a matter of using that framing. All rejected means
    the panel really does only listen on the output-report channel that macOS
    will not give us.
    """)
}

/// Fetch live scores and put them on the panel.
/// Ask every feed what it can see and print the raw answer.
///
/// When the panel shows a clock, the question is always the same: is nothing
/// actually on, or is a feed failing quietly? This separates the two.
func commandSportsDiagnose() throws {
    let competitions = args.string("leagues")?
        .split(separator: ",")
        .compactMap { Competition.named(String($0).trimmingCharacters(in: .whitespaces)) }
        ?? Competition.all

    let days = args.int("days") ?? 7
    let window = ESPNFeed.window(days: days)
    let feed = ESPNFeed()

    print("Today, then the next \(days) days (\(window)).\n")

    let semaphore = DispatchSemaphore(value: 0)
    Task {
        for competition in competitions {
            var line = competition.display.padding(toLength: 15, withPad: " ", startingAt: 0)
            do {
                let today = try await feed.fetch(competition)
                let live = today.filter(\.isLive).count
                let done = today.filter { if case .finished = $0.state { return true }; return false }.count
                let ahead = try await feed.fetch(competition, dates: window)
                    .filter { if case .scheduled = $0.state { return true }; return false }
                line += "today \(today.count)  (live \(live), finished \(done))   upcoming \(ahead.count)"
                print(line)
                for match in ahead.prefix(2) {
                    print("                 next: \(match.home.abbreviation) v \(match.away.abbreviation)  \(match.detail)")
                }
            } catch {
                print(line + "FAILED — \(error)")
            }
        }

        if !args.has("no-f1") {
            let f1 = F1Feed()
            do {
                let race = try await f1.lastRace()
                print("\nF1 last race: \(race.name) — " + race.positions.prefix(3)
                        .map { "\($0.position) \($0.driver)" }.joined(separator: ", "))
            } catch {
                print("\nF1 last race: FAILED — \(error)")
            }
            do {
                if let next = try await f1.nextEvent() {
                    print("F1 next: \(next.headline) — \(next.subtitle)")
                } else {
                    print("F1 next: nothing scheduled")
                }
            } catch {
                print("F1 next: FAILED — \(error)")
            }
        }
        semaphore.signal()
    }
    semaphore.wait()

    print("""

    If everything says 0 and nothing FAILED, there really is nothing on — the
    panel showing a clock is correct. Anything saying FAILED is a feed problem.
    """)
}

func commandSports() throws {
    let requested = args.string("leagues")?
        .split(separator: ",")
        .compactMap { Competition.named(String($0).trimmingCharacters(in: .whitespaces)) }

    var competitions = requested ?? [
        .premierLeague, .championsLeague, .europaLeague, .laLiga,
        .serieA, .bundesliga, .ligue1, .mls, .nfl, .nhl, .atp, .wta,
    ]
    if let team = args.string("team") {
        competitions = competitions.map { var c = $0; c.team = team; return c }
    }

    let service = ScoreboardService(competitions: competitions,
                                    includeF1: !args.has("no-f1"))
    let renderer = ScoreboardRenderer()

    let cards = runBlocking { await service.cards() }

    guard !cards.isEmpty else {
        print("Nothing to show.")
        return
    }

    print("\(cards.count) card(s):")
    for card in cards {
        switch card {
        case let .match(m):
            let score = (m.home.score).map { h in "\(h)-\(m.away.score ?? 0)" } ?? "vs"
            print("  [\(m.league)] \(m.home.abbreviation) \(score) \(m.away.abbreviation)  — \(m.detail)")
        case let .race(r):
            print("  [F1] \(r.name) — \(r.status)")
            for p in r.positions { print("      \(p.position). \(p.driver)  \(p.gap)") }
        case let .idle(i):
            print("  [idle] \(i.headline) — \(i.subtitle)")
        }
    }

    // Give each card a dwell, and keep the rotation short. Without this every
    // card carried delay 0, which the frame table stores as the minimum tick —
    // nine cards flashing past at 2 ms each, which looks exactly like a fault.
    let dwell = (args.int("seconds") ?? 6) * 1000
    let wanted = args.int("cards") ?? 3
    let frames = cards.prefix(max(1, wanted)).map { renderer.render($0).withDelay(dwell) }

    // --preview writes PNGs so layouts can be judged without the keyboard.
    if args.has("preview") {
        for (index, frame) in frames.enumerated() {
            let path = "sports-preview-\(index).png"
            if writePNG(frame, to: path) { print("wrote \(path)") }
        }
        return
    }

    // One card: send it. Several: send them as an animation so they cycle.
    let seconds = Double(args.int("seconds") ?? 6)
    let show = frames.count == 1
        ? [frames[0]]
        : frames.map { $0.withDelay(Int(seconds * 1000)) }
    print("")
    try uploadFrames(show)
}

func writePNG(_ frame: DecodedFrame, to path: String) -> Bool {
    let space = CGColorSpaceCreateDeviceRGB()
    let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    var pixels = frame.rgba
    guard let ctx = CGContext(data: &pixels, width: frame.width, height: frame.height,
                              bitsPerComponent: 8, bytesPerRow: frame.width * 4,
                              space: space, bitmapInfo: info),
          let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest)
}

func commandScreenFill() throws {
    let color = args.positional.first.flatMap { RGB(hex: $0) }
        ?? RGB(red: 255, green: 0, blue: 0)
    let geometry = geometryFromArgs()
    print("""
    Filling the entire panel with one flat colour.

    This is the crudest possible test: if any pixel data lands, the whole screen
    changes, and it stays changed. No need to catch it mid-upload.

    """)
    try uploadFrames([ImageLoader.solid(color, width: geometry.visualWidth, height: geometry.visualHeight)])
}

/// Upload a short animation rather than a still.
///
/// Every screen asset the vendor ships is a multi-frame GIF — its default is
/// 240x135 with 135 frames — and we have only ever sent single frames. If the
/// firmware requires an animation, a still would be accepted, committed and
/// then discarded, which is exactly the behaviour we are seeing.
func commandScreenRuler() throws {
    let geometry = geometryFromArgs()
    print("""
    Eight colour bands across the width, in this order:

        red  orange  yellow  green  cyan  blue  magenta  white

    with a black strip along the top edge.

    Count how many times the sequence appears across the screen — once means
    our row width is right, twice or three times gives us the exact ratio to
    correct by.

    """)
    try uploadFrames([ImageLoader.ruler(width: geometry.visualWidth, height: geometry.visualHeight)])
}

func commandScreenAnim() throws {
    let geometry = geometryFromArgs()
    let count = args.int("frames") ?? 4
    let delay = args.int("frame-ms") ?? 200
    let palette: [RGB] = [
        RGB(red: 255, green: 0, blue: 0),
        RGB(red: 0, green: 255, blue: 0),
        RGB(red: 0, green: 0, blue: 255),
        RGB(red: 255, green: 255, blue: 0),
    ]
    let frames = (0..<count).map { index in
        ImageLoader.solid(palette[index % palette.count],
                          width: geometry.visualWidth, height: geometry.visualHeight)
            .withDelay(delay)
    }
    print("""
    Uploading a \(count)-frame animation: solid red, green, blue, yellow,
    \(delay) ms apart.

    If the panel starts cycling colours, the firmware wanted an animation all
    along and a single still was never going to display.

    """)
    try uploadFrames(frames)
}

func commandTestPattern() throws {
    let geometry = geometryFromArgs()
    print("""
    Uploading a test pattern: red stripe on top, green on the left, blue on the right,
    and a red/green gradient body. Photograph the panel afterwards — where the stripes
    land tells us the row order, and whether the gradient is smooth tells us the byte order.

    """)
    try uploadFrames([ImageLoader.testPattern(width: geometry.visualWidth, height: geometry.visualHeight)])
}

func commandKey() throws {
    guard let row = args.int("row"), let column = args.int("col") else {
        fail("usage: ajazzctl key --layer 0 --row 2 --col 3 --code 0x0004")
    }
    let codeText = args.string("code") ?? "0"
    let code = codeText.hasPrefix("0x")
        ? UInt16(codeText.dropFirst(2), radix: 16) ?? 0
        : UInt16(codeText) ?? 0
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    try keyboard.remapKey(layer: UInt8(args.int("layer") ?? 0),
                          row: UInt8(row), column: UInt8(column), keycode: code)
    print("Remapped layer \(args.int("layer") ?? 0) row \(row) col \(column) to 0x\(String(code, radix: 16)).")
}

func commandLayer() throws {
    guard let index = args.positional.first.flatMap({ Int($0) }) else {
        fail("usage: ajazzctl layer <index>")
    }
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    try keyboard.transport.writeFeature(Wire.setLayer(UInt8(index)))
    print("Switched to layer \(index).")
}

func commandSettings() throws {
    let keyboard = try openKeyboard()
    defer { keyboard.close() }
    try keyboard.applySettings(
        disableWinKey: args.has("disable-winkey"),
        disableAltF4: args.has("disable-altf4"),
        disableAltTab: args.has("disable-alttab"),
        fnLayerToggle: args.has("fn-toggle"),
        sleepMinutes: UInt8(args.int("sleep-minutes") ?? 5),
        keyResponseLevel: UInt8(args.int("response") ?? 3))
    print("Settings batch sent.")
}

// MARK: - Awaiting from a synchronous command

/// Run an async operation from the synchronous world a command-line tool lives
/// in, and hand back its result.
///
/// The obvious version — declare `var result`, assign it inside a `Task`, wait
/// on a semaphore — is a data race, and from Swift 5.10 the compiler rejects it
/// outright: "mutation of captured var in concurrently-executing code". It
/// compiled locally on a newer toolchain and failed on CI, which is exactly the
/// kind of thing CI is for. Boxing the value in a reference type keeps the
/// assignment legal, and the semaphore still does the waiting.
/// Somewhere for the Task to put its answer. At file scope because Swift will
/// not let a type nested in a generic function use that function's `T`.
private final class ResultBox<T>: @unchecked Sendable {
    var value: T?
}

func runBlocking<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> T {
    let box = ResultBox<T>()
    let semaphore = DispatchSemaphore(value: 0)
    Task {
        box.value = await work()
        semaphore.signal()
    }
    semaphore.wait()
    return box.value!
}

// MARK: - Lock indicators

/// Drive the Num/Caps/Scroll icons on the panel by sending the boot keyboard's
/// LED report ourselves.
///
/// macOS never sets the Num Lock bit — it has no Num Lock — so on a Mac that
/// icon stays dark however much you press the key. Whether we can set it from
/// userspace is exactly what this command is for.
func commandLeds() throws {
    var state: LockIndicators.State = []
    if args.has("num")    { state.insert(.numLock) }
    if args.has("caps")   { state.insert(.capsLock) }
    if args.has("scroll") { state.insert(.scrollLock) }

    let profile = resolveProfile()

    if args.has("probe") {
        let wanted: LockIndicators.State = state.isEmpty ? .numLock : state
        print("Probing LED report ids with \(wanted.description) set.")
        print("Watch the panel — each id is held for a moment, then cleared.\n")
        LockIndicators.probe(wanted, profile: profile) { print($0) }
        print("""

        Which report id lit the icon? If none did, macOS is overwriting the LED
        state faster than we can set it, or the panel does not take its icons
        from the LED report at all.
        """)
        return
    }

    let id = UInt8(args.int("id") ?? 0)
    try LockIndicators.set(state, profile: profile, reportID: id, trace: tracer())
    print("LED report sent: \(state.description) (report id \(id)).")
    if !args.has("hold") { return }

    // macOS re-asserts its own LED state on the next keyboard event, so without
    // something holding the line the icon can flick straight back off.
    print("Holding — press ctrl-C to stop.")
    while true {
        Thread.sleep(forTimeInterval: 1.0)
        try? LockIndicators.set(state, profile: profile, reportID: id)
    }
}


// MARK: - Dispatch

do {
    switch args.command {
    case "probe":       commandProbe()
    case "descriptor":  try commandDescriptor()
    case "time":        try commandTime()
    case "timetest":    try commandTimeTest()
    case "clockprobe":  try commandClockProbe()
    case "battery":     try commandBattery()
    case "firmware":    try commandFirmware()
    case "listen":      try commandListen()
    case "screenping":  try commandScreenPing()
    case "modes":       commandModes()
    case "rgb":         try commandRGB()
    case "brightness":  try commandBrightness()
    case "screen":      try commandScreen()
    case "testpattern": try commandTestPattern()
    case "screenfill":  try commandScreenFill()
    case "sports":
        if args.has("diagnose") { try commandSportsDiagnose() } else { try commandSports() }
    case "screenanim":  try commandScreenAnim()
    case "screenruler": try commandScreenRuler()
    case "screenprobe": try commandScreenProbe()
    case "key":         try commandKey()
    case "layer":       try commandLayer()
    case "settings":    try commandSettings()
    case "leds":        try commandLeds()
    case "help", "--help", "-h": print(usage)
    default:
        print(usage)
        exit(args.command.isEmpty ? 0 : 2)
    }
} catch let error as HIDError {
    fail(error.description)
} catch {
    fail("\(error)")
}
