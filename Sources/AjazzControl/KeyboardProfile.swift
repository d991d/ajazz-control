//
//  KeyboardProfile.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Everything the keyboard has been told, kept so it can be told again.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import AjazzKit

/// The keyboard's configuration as the app believes it should be.
///
/// The keyboard does not keep this itself in any way we can rely on. Switching
/// between USB, Bluetooth and the 2.4 GHz dongle makes the firmware reload its
/// own defaults — the AJAZZ startup animation comes back and the picture you
/// uploaded is gone. Unplugging does the same.
///
/// So the Mac holds the intent, on disk rather than in memory, and replays it
/// whenever the keyboard reappears. That covers a mode switch, a reboot, and
/// quitting the app in between.
struct KeyboardProfile: Codable, Equatable {

    struct Lighting: Codable, Equatable {
        var mode: UInt8
        var red: UInt8
        var green: UInt8
        var blue: UInt8
        var rainbow: Bool
        var brightness: UInt8
        var speed: UInt8
        var direction: UInt8

        var lightingMode: LightingMode { LightingMode(rawValue: mode) ?? .staticColor }
        var colour: RGB { RGB(red: red, green: green, blue: blue) }
        var directionValue: Direction { Direction(rawValue: direction) ?? .left }
    }

    struct Behaviour: Codable, Equatable {
        var disableWin: Bool
        var disableAltF4: Bool
        var disableAltTab: Bool
        var fnToggle: Bool
        var sleepMinutes: UInt8
        var response: UInt8
    }

    var lighting: Lighting?
    var behaviour: Behaviour?
    /// Name of the image copied into our support folder. The original may be
    /// moved or deleted by the user, so we keep our own copy rather than a path
    /// into their Downloads folder.
    var screenFile: String?
    var syncClock = true

    // MARK: - Storage

    /// ~/Library/Application Support/AjazzControl
    static var storageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let directory = base.appendingPathComponent("AjazzControl", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory,
                                                 withIntermediateDirectories: true)
        return directory
    }

    var screenURL: URL? {
        screenFile.map { Self.storageDirectory.appendingPathComponent($0) }
    }

    private static let key = "kb.profile"

    static func load() -> KeyboardProfile {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(KeyboardProfile.self, from: data)
        else { return KeyboardProfile() }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: KeyboardProfile.key)
        }
    }

    /// Keep our own copy of an uploaded image, and return the stored filename.
    ///
    /// Copying rather than remembering a path: people move things out of
    /// Downloads, and a restore that fails because the original was tidied away
    /// would be worse than not offering one.
    static func storeScreen(from url: URL) -> String? {
        let name = "screen." + (url.pathExtension.isEmpty ? "png" : url.pathExtension)
        let destination = storageDirectory.appendingPathComponent(name)
        do {
            // Clear every previous copy: the extension may differ between a PNG
            // and a GIF, and two stale files would be ambiguous later.
            let existing = try? FileManager.default.contentsOfDirectory(
                at: storageDirectory, includingPropertiesForKeys: nil)
            for file in existing ?? [] where file.lastPathComponent.hasPrefix("screen.") {
                try? FileManager.default.removeItem(at: file)
            }
            try FileManager.default.copyItem(at: url, to: destination)
            return name
        } catch {
            return nil
        }
    }
}
