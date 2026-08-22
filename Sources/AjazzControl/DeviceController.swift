//
//  DeviceController.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  The one serialised door to the keyboard.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import SwiftUI
import AppKit
import AjazzKit
import SportsKit

/// The single point of contact with the keyboard.
///
/// Every pane and the scoreboard alike go through this. Device I/O is blocking
/// and must not run on the main actor, so each command is dispatched to one
/// serial queue — the firmware cannot hold two conversations at once, and a
/// second handle opened while a screen upload is in flight makes both fail.
@MainActor
final class DeviceController: ObservableObject {

    enum Connection: Equatable {
        case searching
        case connected(product: String)
        case missing

        var isConnected: Bool { if case .connected = self { return true }; return false }
    }

    @Published private(set) var connection: Connection = .searching
    @Published private(set) var lastMessage = ""
    @Published private(set) var busy = false
    @Published private(set) var uploadProgress: Double?

    /// Bumped whenever something other than the scoreboard repaints the panel.
    /// The scoreboard skips uploads whose picture is already up there, so it
    /// needs to know when its picture has been painted over.
    @Published private(set) var screenGeneration = 0

    private let queue = DispatchQueue(label: "ajazz.device", qos: .userInitiated)
    private var pollTimer: Timer?

    /// When the panel was last written to.
    ///
    /// Sending a second screen envelope too soon after the last one leaves the
    /// firmware half-digesting the first, and the result is the doubled or
    /// smeared picture we spent a long evening blaming on pixel layout. Giving
    /// it a moment to settle costs a couple of seconds and avoids all of it.
    private var lastScreenWrite: Date?

    private func settleBeforeScreenWrite() async {
        guard let last = lastScreenWrite else { return }
        let elapsed = Date().timeIntervalSince(last)
        let quiet: TimeInterval = 2.0
        if elapsed < quiet {
            try? await Task.sleep(nanoseconds: UInt64((quiet - elapsed) * 1_000_000_000))
        }
    }

    // MARK: Lock indicators

    /// Keep the Num Lock icon on the panel lit.
    ///
    /// macOS never sets that bit — it has no Num Lock, and the numeric keypad is
    /// always numeric — so the icon is dark on a Mac unless we set it ourselves.
    ///
    /// Plain UserDefaults rather than @AppStorage: that wrapper is a
    /// DynamicProperty meant for views, and in an ObservableObject it reads and
    /// writes correctly but never publishes, so the UI would not follow it.
    @Published var forceNumLock: Bool {
        didSet {
            UserDefaults.standard.set(forceNumLock, forKey: "kb.forceNumLock")
            restartLocks()
        }
    }

    /// Which LED report id the keyboard listens on. 0 suits almost everything;
    /// `ajazzctl leds --probe` is how you find out if it does not.
    @Published var ledReportID: Int {
        didSet {
            UserDefaults.standard.set(ledReportID, forKey: "kb.ledReportID")
            restartLocks()
        }
    }

    private var lockSession: LockIndicators.Session?
    private var lockTimer: Timer?

    // MARK: Putting the screen back

    /// Everything the keyboard has been told, kept on disk.
    ///
    /// Switching between USB, Bluetooth and the 2.4 GHz dongle makes the
    /// firmware reload its own defaults — the startup animation returns and the
    /// picture is gone — and unplugging does the same. The keyboard keeps
    /// nothing we can rely on, so the Mac holds the intent and replays it. On
    /// disk rather than in memory, so it survives quitting the app too.
    @Published private(set) var profile = KeyboardProfile.load()

    /// Bumped every time the keyboard comes back after being away. The
    /// scoreboard watches this: its picture is gone too, and its usual "only
    /// upload when the score changes" rule would otherwise leave the panel
    /// showing the factory animation until someone scored.
    @Published private(set) var connectionGeneration = 0

    /// True while the live-sport rotation is running.
    ///
    /// It repaints itself after a reconnect, so restoring the stored picture on
    /// top of it would just be a wasted upload the scoreboard immediately paints
    /// over — and, if the picture is in the rotation, a duplicate of a card that
    /// is already there.
    var scoreboardOwnsScreen = false

    /// Announce on the panel when the cable takes over.
    @Published var showStatusOnConnect: Bool {
        didSet {
            UserDefaults.standard.set(showStatusOnConnect, forKey: "kb.statusOnConnect")
        }
    }

    /// Put the last image back when the keyboard reappears.
    @Published var restoreScreenOnReconnect: Bool {
        didSet {
            UserDefaults.standard.set(restoreScreenOnReconnect,
                                      forKey: "kb.restoreScreen")
        }
    }

    init() {
        let defaults = UserDefaults.standard
        forceNumLock = defaults.bool(forKey: "kb.forceNumLock")
        ledReportID = defaults.integer(forKey: "kb.ledReportID")
        restoreScreenOnReconnect = defaults.object(forKey: "kb.restoreScreen") as? Bool ?? true
        // Off by default. It is a nicety, and it costs an extra screen upload on
        // every reconnect — and this panel does not enjoy being written to twice
        // in quick succession.
        showStatusOnConnect = defaults.object(forKey: "kb.statusOnConnect") as? Bool ?? false

        checkConnection()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            // Unwrap here rather than inside the Task: a weak capture is a
            // mutable binding, and reading one from concurrent code is an error
            // from Swift 5.10 on.
            guard let self else { return }
            Task { @MainActor in self.checkConnection() }
        }
        restartLocks()
    }

    // MARK: - Lock indicators

    private func restartLocks() {
        lockTimer?.invalidate()
        lockTimer = nil
        if let session = lockSession {
            // Hand the LEDs back to macOS rather than leaving ours latched on.
            try? session.write(macOSLockState())
            session.close()
            lockSession = nil
        }
        guard forceNumLock else { return }

        lockSession = try? LockIndicators.Session(reportID: UInt8(clamping: ledReportID))
        refreshLocks()
        // macOS reasserts its own LED state on the next keyboard event, so ours
        // has to be put back. Every 1.5s is often enough not to be noticed and
        // rare enough to cost anything.
        lockTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.refreshLocks() }
        }
    }

    private func refreshLocks() {
        guard forceNumLock, let session = lockSession else { return }
        // Send macOS's own idea of the other locks alongside ours, so we are not
        // fighting it over Caps Lock — only adding the bit it refuses to set.
        try? session.write(macOSLockState().union(.numLock))
    }

    /// What macOS currently believes, so we can agree with it about everything
    /// except Num Lock.
    private func macOSLockState() -> LockIndicators.State {
        NSEvent.modifierFlags.contains(.capsLock) ? .capsLock : []
    }

    // MARK: - Connection

    func checkConnection() {
        let wasConnected = connection.isConnected
        let collections = HIDDiscovery.enumerate(vendorID: DeviceProfile.ak980v2.vendorID,
                                                 productID: DeviceProfile.ak980v2.productID)
        if let match = collections.first(where: { $0.declares(usagePage: 0xFF13) }) {
            let name = match.product.isEmpty ? "AK980 V2" : match.product
            if connection != .connected(product: name) {
                connection = .connected(product: name)
            }
        } else {
            // Bluetooth exposes only the boot keyboard, so a paired-but-wireless
            // keyboard is genuinely unreachable rather than merely idle.
            connection = .missing
        }

        if !wasConnected, connection.isConnected {
            connectionGeneration += 1
            if showStatusOnConnect {
                showStatusCard(thenRestore: true)
            } else {
                restoreProfile()
            }
            restartLocks()   // the LED session died with the old connection
        }
    }

    // MARK: - Saying hello on the panel

    /// Put a card on the panel saying the cable is live and the Mac is driving.
    ///
    /// This is the only connection state that can ever be announced, and the
    /// reason is worth writing down: on Bluetooth and the 2.4 GHz dongle there
    /// is no channel to write to, so at the moment you would most want to be
    /// told "you are on Bluetooth now", the ability to say so is exactly what
    /// has just been lost. The firmware reloads its own animation instead.
    ///
    /// Everything on the card comes from the Mac. The keyboard answers no
    /// queries at all — firmware and battery both return the oracle's 0xFF, and
    /// the vendor collection never sends an unsolicited report — so there is no
    /// battery level and no Mac/Windows layout state to show. A card with two
    /// true lines beats one with four where two are invented.
    func showStatusCard(seconds: Double = 4, thenRestore: Bool = false) {
        guard connection.isConnected else { return }

        let product: String
        if case let .connected(name) = connection { product = name } else { product = "AK980 V2" }

        let stamp = DateFormatter()
        stamp.dateFormat = "EEE d MMM  HH:mm"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"

        let card = ScoreboardRenderer().renderStatus(
            headline: "USB  ·  CONNECTED",
            detail: product + " on this Mac",
            footer: stamp.string(from: Date()) + "   ·   Ajazz Control " + version)

        Task {
            await settleBeforeScreenWrite()
            busy = true
            lastMessage = "Saying hello…"
            _ = try? await withKeyboard { keyboard -> Bool in
                try keyboard.pushScreen(frames: [card])
            }
            lastScreenWrite = Date()
            busy = false
            lastMessage = ""

            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard connection.isConnected else { return }

            if thenRestore {
                restoreProfile(force: true)
            } else if scoreboardOwnsScreen {
                // Nudge the scoreboard into repainting over the card.
                connectionGeneration += 1
            } else {
                restoreProfile(force: true)
            }
        }
    }

    /// Tell the keyboard everything again after it reappears.
    ///
    /// Nothing happens immediately: the device enumerates a good while before
    /// the firmware will accept a screen upload, and pushing into that window
    /// simply fails. Two and a half seconds is enough.
    ///
    /// Order matters. Lighting first, because it is instant and shows the user
    /// something is happening; the screen last, because it takes seconds and
    /// would otherwise hold everything else up.
    func restoreProfile(force: Bool = false) {
        guard force || restoreScreenOnReconnect else { return }
        let profile = self.profile
        guard profile.lighting != nil || profile.behaviour != nil
                || profile.screenFile != nil else { return }

        busy = true
        lastMessage = "Setting the keyboard back up…"
        Task {
            if !force { try? await Task.sleep(nanoseconds: 2_500_000_000) }
            guard connection.isConnected else {
                busy = false
                lastMessage = ""
                return
            }

            var restored: [String] = []

            if let lighting = profile.lighting {
                let ok = (try? await withKeyboard { keyboard in
                    try keyboard.setLightingMode(lighting.lightingMode,
                                                 color: lighting.colour,
                                                 rainbow: lighting.rainbow,
                                                 brightness: lighting.brightness,
                                                 speed: lighting.speed,
                                                 direction: lighting.directionValue)
                }) != nil
                if ok { restored.append("lighting") }
            }

            if let behaviour = profile.behaviour {
                let ok = (try? await withKeyboard { keyboard in
                    try keyboard.applySettings(disableWinKey: behaviour.disableWin,
                                               disableAltF4: behaviour.disableAltF4,
                                               disableAltTab: behaviour.disableAltTab,
                                               fnLayerToggle: behaviour.fnToggle,
                                               sleepMinutes: behaviour.sleepMinutes,
                                               keyResponseLevel: behaviour.response)
                }) != nil
                if ok { restored.append("settings") }
            }

            if profile.syncClock {
                _ = try? await withKeyboard { keyboard in try keyboard.syncTime() }
                restored.append("clock")
            }

            if !scoreboardOwnsScreen,
               let url = profile.screenURL,
               FileManager.default.fileExists(atPath: url.path),
               let frames = try? ImageLoader.load(path: url.path, maxFrames: 140) {
                // Lighting and the clock have just gone out; let the firmware
                // finish with those before handing it a megabyte of pixels.
                await settleBeforeScreenWrite()
                uploadProgress = 0
                let ok = (try? await withKeyboard { [weak self] keyboard -> Bool in
                    try keyboard.pushScreen(frames: frames) { progress in
                        guard let self else { return }
                        let fraction = progress.fraction
                        Task { @MainActor in self.uploadProgress = fraction }
                    }
                }) ?? false
                uploadProgress = nil
                lastScreenWrite = Date()
                if ok { restored.append("screen") }
            }

            busy = false
            lastMessage = restored.isEmpty
                ? "Could not set the keyboard back up"
                : "Restored " + restored.joined(separator: ", ") + " ✓"
        }
    }

    // MARK: - The one door

    /// Serialised access to an open keyboard. Nothing in the app should call
    /// `Keyboard.open` directly; going through here is what keeps two
    /// conversations from overlapping.
    nonisolated func withKeyboard<T>(_ work: @escaping (Keyboard) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let keyboard = try Keyboard.open(profile: .ak980v2)
                    defer { keyboard.close() }
                    let value = try work(keyboard)
                    continuation.resume(returning: value)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Run a block against the keyboard, reporting progress and failures in the
    /// status bar.
    private func perform(_ label: String,
                         _ work: @escaping (Keyboard) throws -> Void) {
        busy = true
        lastMessage = label + "…"
        Task {
            var message: String
            do {
                try await withKeyboard(work)
                message = label + " ✓"
            } catch let error as HIDError {
                message = error.description
            } catch {
                message = "\(error)"
            }
            busy = false
            lastMessage = message
            checkConnection()
        }
    }

    // MARK: - Lighting

    func applyLighting(mode: LightingMode, color: RGB, rainbow: Bool,
                       brightness: UInt8, speed: UInt8, direction: Direction) {
        profile.lighting = KeyboardProfile.Lighting(
            mode: mode.rawValue, red: color.red, green: color.green, blue: color.blue,
            rainbow: rainbow, brightness: brightness, speed: speed,
            direction: direction.rawValue)
        profile.save()

        perform("Lighting: \(mode.name)") { keyboard in
            try keyboard.setLightingMode(mode, color: color, rainbow: rainbow,
                                         brightness: brightness, speed: speed,
                                         direction: direction)
        }
    }

    // MARK: - Clock

    func syncClock() {
        perform("Clock sync") { try $0.syncTime() }
    }

    // MARK: - Per-key colour

    func applyPerKey(colours: [RGB], wireless: Bool) {
        perform("Per-key colours") { keyboard in
            try keyboard.setPerKeyColors(colours, wireless: wireless)
        }
    }

    // MARK: - Settings

    func applySettings(disableWin: Bool, disableAltF4: Bool, disableAltTab: Bool,
                       fnToggle: Bool, sleepMinutes: UInt8, response: UInt8) {
        profile.behaviour = KeyboardProfile.Behaviour(
            disableWin: disableWin, disableAltF4: disableAltF4,
            disableAltTab: disableAltTab, fnToggle: fnToggle,
            sleepMinutes: sleepMinutes, response: response)
        profile.save()

        perform("Settings") { keyboard in
            try keyboard.applySettings(disableWinKey: disableWin,
                                       disableAltF4: disableAltF4,
                                       disableAltTab: disableAltTab,
                                       fnLayerToggle: fnToggle,
                                       sleepMinutes: sleepMinutes,
                                       keyResponseLevel: response)
        }
    }

    // MARK: - Screen

    /// The user putting their own picture on the panel.
    func uploadScreen(frames: [DecodedFrame], sourceURL: URL? = nil,
                      onFinish: (() -> Void)? = nil) {
        // Keep our own copy so a restore still works after the original is moved.
        if let sourceURL, let stored = KeyboardProfile.storeScreen(from: sourceURL) {
            profile.screenFile = stored
            profile.save()
        }
        busy = true
        uploadProgress = 0
        lastMessage = "Uploading to screen…"
        Task {
            var message: String
            await settleBeforeScreenWrite()
            do {
                // The progress callback fires on the device queue and hops to
                // the main actor to update the bar. It takes an unowned-style
                // constant rather than reading the weak binding from inside the
                // Task, which Swift 5.10 rejects as a concurrent read of a var.
                let committed = try await withKeyboard { [weak self] keyboard -> Bool in
                    try keyboard.pushScreen(frames: frames) { progress in
                        guard let self else { return }
                        let fraction = progress.fraction
                        Task { @MainActor in self.uploadProgress = fraction }
                    }
                }
                message = committed
                    ? "Screen updated ✓"
                    : "The keyboard did not confirm the image"
            } catch let error as HIDError {
                message = error.description
            } catch {
                message = "\(error)"
            }
            busy = false
            uploadProgress = nil
            lastMessage = message
            screenGeneration += 1
            lastScreenWrite = Date()
            onFinish?()
        }
    }

    /// How many frames a scoreboard upload may use.
    ///
    /// Holding a card for six seconds means repeating it twelve times, because
    /// one delay byte tops out at 510 ms — and every repeat is another 65 KB up
    /// the wire, each 4 KB block individually acknowledged by the firmware.
    /// That is what the "LOADING 0-100%" sweep on the panel is showing.
    ///
    /// Twelve frames is the compromise: roughly half the transfer of the
    /// twenty-four it started at, and still 2-3 seconds a card across a
    /// three-card rotation. `expandForDwell` shortens the dwell to fit rather
    /// than dropping cards, and a lone card stays a single frame — which is why
    /// following one team uploads almost instantly.
    static let scoreboardFrameBudget = 12

    /// The scoreboard repainting itself. Quiet by design: it runs on a timer,
    /// so it neither takes over the status bar nor counts as the user painting
    /// over the panel.
    func pushScoreboard(frames: [DecodedFrame], syncClock: Bool) async -> Bool {
        await settleBeforeScreenWrite()
        defer { lastScreenWrite = Date() }
        do {
            return try await withKeyboard { keyboard -> Bool in
                if syncClock { try? keyboard.syncTime() }
                return try keyboard.pushScreen(frames: frames,
                                               maxFrames: DeviceController.scoreboardFrameBudget)
            }
        } catch {
            return false
        }
    }
}
