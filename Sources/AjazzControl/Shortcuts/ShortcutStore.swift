//
//  ShortcutStore.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Keeping the shortcuts, and making them actually happen.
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

@MainActor
final class ShortcutStore: ObservableObject {

    @Published var shortcuts: [Shortcut] {
        didSet { save(); reregister() }
    }

    /// Combinations the system refused, so the UI can say which and why.
    @Published private(set) var conflicting: Set<UUID> = []
    /// What ran most recently, as a bit of reassurance that a key did something.
    @Published private(set) var lastFired: String?

    /// Set by the app so a shortcut can reach the keyboard. The store has no
    /// business owning a device connection, so it borrows one.
    var onKeyboardStatus: (() -> Void)?

    private static let key = "kb.shortcuts"

    init() {
        if let data = UserDefaults.standard.data(forKey: ShortcutStore.key),
           let decoded = try? JSONDecoder().decode([Shortcut].self, from: data) {
            shortcuts = decoded
        } else {
            shortcuts = []
        }
        reregister()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(shortcuts) {
            UserDefaults.standard.set(data, forKey: ShortcutStore.key)
        }
    }

    // MARK: - Editing

    func add() {
        shortcuts.append(Shortcut(name: "", action: .launchApp(path: "")))
    }

    /// The three transport controls in one go, ready for keys to be recorded.
    func addMediaControls() {
        let existing = Set(shortcuts.compactMap { shortcut -> Shortcut.MediaCommand? in
            if case let .media(command) = shortcut.action { return command }
            return nil
        })
        for command in Shortcut.MediaCommand.allCases where !existing.contains(command) {
            shortcuts.append(Shortcut(name: command.title, action: .media(command: command)))
        }
    }

    func remove(_ shortcut: Shortcut) {
        shortcuts.removeAll { $0.id == shortcut.id }
    }

    func update(_ shortcut: Shortcut) {
        guard let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) else { return }
        shortcuts[index] = shortcut
    }

    /// True when two enabled shortcuts want the same combination — worth
    /// flagging in the UI, because only the first would ever fire.
    func isDuplicate(_ shortcut: Shortcut) -> Bool {
        shortcut.isBound && shortcuts.contains {
            $0.id != shortcut.id && $0.enabled && $0.isBound
                && $0.keyCode == shortcut.keyCode && $0.modifiers == shortcut.modifiers
        }
    }

    // MARK: - Registration

    private func reregister() {
        HotKeyCenter.shared.unregisterAll()
        var failed: Set<UUID> = []
        var claimed: Set<String> = []

        for shortcut in shortcuts where shortcut.enabled && shortcut.isBound {
            let fingerprint = "\(shortcut.keyCode)-\(shortcut.modifiers)"
            guard !claimed.contains(fingerprint) else {
                failed.insert(shortcut.id)
                continue
            }
            claimed.insert(fingerprint)

            let ok = HotKeyCenter.shared.register(keyCode: shortcut.keyCode,
                                                  modifiers: shortcut.modifiers) { [weak self] in
                self?.run(shortcut)
            }
            if !ok { failed.insert(shortcut.id) }
        }
        conflicting = failed
    }

    // MARK: - Running

    func run(_ shortcut: Shortcut) {
        lastFired = shortcut.displayName
        if case .keyboardStatus = shortcut.action {
            onKeyboardStatus?()
            return
        }
        ShortcutRunner.run(shortcut.action)
    }
}

/// Carrying out what a shortcut asks for.
enum ShortcutRunner {

    static func run(_ action: Shortcut.Action) {
        switch action {
        case let .launchApp(path):
            guard !path.isEmpty else { return }
            let url = URL(fileURLWithPath: path)
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)

        case let .open(target):
            let trimmed = target.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            // A bare path and a URL both arrive as text, so decide which this is:
            // anything with a scheme goes to the browser, everything else is
            // treated as a file on disk with ~ expanded.
            if let url = URL(string: trimmed), url.scheme != nil {
                NSWorkspace.shared.open(url)
            } else {
                let expanded = (trimmed as NSString).expandingTildeInPath
                NSWorkspace.shared.open(URL(fileURLWithPath: expanded))
            }

        case let .appleScript(source):
            guard !source.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            runScript(source)

        case let .media(command):
            runScript(mediaScript(command))

        case .keyboardStatus:
            // Handled by ShortcutStore, which can reach the device; there is
            // nothing sensible this static runner could do with it.
            break
        }
    }

    // MARK: - Music

    /// Drive whichever player is actually going.
    ///
    /// Sending to a fixed app would be wrong half the time, and macOS's own
    /// media keys are not something we can post without Accessibility
    /// permission. Asking the players directly avoids both problems: it needs
    /// only the one-tap Automation prompt, and it can tell which of them is
    /// playing before deciding who gets the command.
    ///
    /// The order matters. A player that is *playing* wins, because that is
    /// unambiguously the one you meant. Only when neither is playing does it
    /// fall back to whichever is open — so Play still starts something rather
    /// than doing nothing at all.
    private static func mediaScript(_ command: Shortcut.MediaCommand) -> String {
        let verb = command.verb
        return """
        set handled to false

        if application "Spotify" is running then
            tell application "Spotify"
                if player state is playing then
                    \(verb)
                    set handled to true
                end if
            end tell
        end if

        if not handled and application "Music" is running then
            tell application "Music"
                if player state is playing then
                    \(verb)
                    set handled to true
                end if
            end tell
        end if

        if not handled then
            if application "Spotify" is running then
                tell application "Spotify" to \(verb)
            else if application "Music" is running then
                tell application "Music" to \(verb)
            end if
        end if
        """
    }

    private static func runScript(_ source: String) {
        // Off the main thread: a script that waits on another app would
        // otherwise freeze the whole interface until it finished.
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            if let error {
                let message = error[NSAppleScript.errorMessage] as? String ?? "\(error)"
                NSLog("[Ajazz Control] script failed: %@", message)
            }
        }
    }
}
