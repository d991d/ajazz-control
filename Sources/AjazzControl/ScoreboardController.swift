//
//  ScoreboardController.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Polls the sports feeds and repaints the panel.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import SwiftUI
import AjazzKit
import SportsKit

@MainActor
final class ScoreboardController: ObservableObject {

    @Published var settings: ScoreboardSettings { didSet { settings.save(); restart() } }
    @Published private(set) var status = "Starting…"
    @Published private(set) var lastPush: Date?
    @Published private(set) var keyboardFound = false

    /// All device I/O belongs to the DeviceController, so the scoreboard's
    /// timer cannot collide with a pane the user is using.
    private weak var device: DeviceController?
    private var screenGeneration = 0
    private var connectionGeneration = 0

    private var loop: Task<Void, Never>?
    /// What the scoreboard last put on the panel. Uploading takes a couple of
    /// seconds and writes to flash, so we only push when the content changes.
    private var lastSignature: String?
    private var lastClockSync: Date?

    init() {
        settings = ScoreboardSettings.load()
    }

    /// Hand the controller its device. Starting the loop waits for this: a tick
    /// without a device would do nothing but report a failure.
    func attach(to device: DeviceController) {
        guard self.device == nil else { return }
        self.device = device
        screenGeneration = device.screenGeneration
        connectionGeneration = device.connectionGeneration
        restart()
    }

    // MARK: - Loop

    private func restart() {
        loop?.cancel()
        guard let device else { return }
        device.scoreboardOwnsScreen = settings.enabled
        guard settings.enabled else {
            status = "Paused"
            return
        }
        // Settings changed, so whatever is on the panel may no longer be what
        // these settings ask for.
        lastSignature = nil
        loop = Task { [weak self] in
            while !Task.isCancelled {
                // Take a strong reference for the length of one pass. Reading
                // the weak binding from the nested MainActor.run closure is a
                // concurrent read of a var, which Swift 5.10 rejects; and if the
                // controller has gone, there is nothing left to poll for.
                guard let self else { return }
                await self.tick()
                let seconds = await MainActor.run { self.settings.refreshSeconds }
                try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            }
        }
    }

    /// Force a repaint, whatever is currently on the panel.
    func refreshNow() {
        lastSignature = nil
        Task { await tick() }
    }

    private func tick() async {
        guard let device else { return }

        // Someone else painted the panel — a picture from the Screen pane, say.
        // The scoreboard's last image is gone, so it has to send again even
        // though the scores have not moved.
        if device.screenGeneration != screenGeneration {
            screenGeneration = device.screenGeneration
            lastSignature = nil
        }

        // The keyboard has been away — unplugged, or switched to Bluetooth and
        // back. The firmware reloaded its startup animation while it was gone,
        // so our card is no longer up there however unchanged the score is.
        if device.connectionGeneration != connectionGeneration {
            connectionGeneration = device.connectionGeneration
            lastSignature = nil
        }

        let settings = self.settings
        let service = ScoreboardService(competitions: settings.competitions,
                                        includeF1: settings.includeF1)
        var cards = await service.cards()

        if !settings.idleClock {
            cards = cards.filter { if case .idle = $0 { return false }; return true }
        }
        guard !cards.isEmpty else {
            status = "Nothing on"
            return
        }

        status = summary(of: cards)

        // The picture is part of what is on screen, so toggling it has to count
        // as a change — otherwise nothing would repaint until a score moved.
        let pictureTag = settings.includeMyPicture
            ? (device.profile.screenFile ?? "none") : "off"
        let signature = pictureTag + "|" + cards.map(signatureFor).joined(separator: "|")
        guard signature != lastSignature else { return }

        let renderer = ScoreboardRenderer()
        let dwell = settings.cardSeconds * 1000

        // Your own picture joins the rotation rather than being replaced by it.
        // When it is in, the sport gets two slots instead of three: you asked
        // for the picture to have screen time, so something has to give it up.
        var frames: [DecodedFrame] = []
        if let picture = myPictureFrame() {
            frames.append(picture.withDelay(dwell))
            frames += cards.prefix(2).map { renderer.render($0).withDelay(dwell) }
        } else {
            frames += cards.map { renderer.render($0).withDelay(dwell) }
        }

        // One thing on screen is a still, not a one-frame animation.
        if frames.count == 1 { frames = [frames[0].withDelay(0)] }

        let syncClock = settings.syncClockHourly
            && (lastClockSync.map { Date().timeIntervalSince($0) > 3600 } ?? true)

        let ok = await device.pushScoreboard(frames: frames, syncClock: syncClock)

        keyboardFound = ok
        if ok {
            lastSignature = signature
            screenGeneration = device.screenGeneration
            connectionGeneration = device.connectionGeneration
            lastPush = Date()
            if syncClock { lastClockSync = Date() }
        } else {
            status = "Keyboard not connected"
            // Do not remember the signature: retry once it is plugged back in.
            lastSignature = nil
        }
    }

    /// The stored picture as a single frame, when it is meant to be in the
    /// rotation.
    ///
    /// One frame, deliberately: an animated GIF sharing the screen with scores
    /// would eat the whole frame budget and leave nothing for the matches. On
    /// its own, with live sport switched off, it still animates in full.
    private func myPictureFrame() -> DecodedFrame? {
        guard settings.includeMyPicture,
              let url = device?.profile.screenURL,
              FileManager.default.fileExists(atPath: url.path),
              let loaded = try? ImageLoader.load(path: url.path, maxFrames: 1)
        else { return nil }
        return loaded.first
    }

    // MARK: - Presentation

    private func summary(of cards: [Card]) -> String {
        guard let first = cards.first else { return "Nothing on" }
        let extra = cards.count > 1 ? "  +\(cards.count - 1)" : ""
        switch first {
        case let .match(m):
            if let h = m.home.score, let a = m.away.score {
                return "\(m.home.abbreviation) \(h)–\(a) \(m.away.abbreviation)\(extra)"
            }
            return "\(m.home.abbreviation) vs \(m.away.abbreviation)\(extra)"
        case let .race(r):
            return "F1 · " + (r.positions.first.map { "\($0.driver)" } ?? r.name) + extra
        case let .idle(i):
            return i.headline
        }
    }

    /// Two cards with the same signature look identical on the panel.
    private func signatureFor(_ card: Card) -> String {
        switch card {
        case let .match(m):
            return "\(m.league)/\(m.home.abbreviation)\(m.home.score ?? -1)"
                + "-\(m.away.abbreviation)\(m.away.score ?? -1)/\(m.detail)"
        case let .race(r):
            return "f1/\(r.name)/\(r.status)/" + r.positions.map(\.driver).joined(separator: ",")
        case let .idle(i):
            // No time component: the idle card is static, so it uploads once
            // and stays. Including the minute here is what used to drive a
            // full-screen re-upload every sixty seconds.
            return "idle/\(i.headline)/\(i.subtitle)"
        }
    }
}
