import Foundation
import SwiftUI
import AjazzKit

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

    init() {
        checkConnection()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkConnection() }
        }
    }

    // MARK: - Connection

    func checkConnection() {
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
    func uploadScreen(frames: [DecodedFrame], onFinish: (() -> Void)? = nil) {
        busy = true
        uploadProgress = 0
        lastMessage = "Uploading to screen…"
        Task {
            var message: String
            do {
                let committed = try await withKeyboard { [weak self] keyboard -> Bool in
                    try keyboard.pushScreen(frames: frames) { progress in
                        Task { @MainActor in self?.uploadProgress = progress.fraction }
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
            onFinish?()
        }
    }

    /// The scoreboard repainting itself. Quiet by design: it runs on a timer,
    /// so it neither takes over the status bar nor counts as the user painting
    /// over the panel.
    func pushScoreboard(frames: [DecodedFrame], syncClock: Bool) async -> Bool {
        do {
            return try await withKeyboard { keyboard -> Bool in
                if syncClock { try? keyboard.syncTime() }
                return try keyboard.pushScreen(frames: frames)
            }
        } catch {
            return false
        }
    }
}
