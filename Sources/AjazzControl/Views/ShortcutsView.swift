//
//  ShortcutsView.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Binding key combinations to things the Mac should do.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import SwiftUI
import AppKit
import Carbon.HIToolbox

struct ShortcutsView: View {
    @EnvironmentObject private var store: ShortcutStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Header("Shortcuts",
                       "Bind a key combination to an app, a file, or a script.")

                HStack {
                    Button {
                        store.add()
                    } label: {
                        Label("Add a shortcut", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        store.addMediaControls()
                    } label: {
                        Label("Add music controls", systemImage: "playpause")
                    }

                    Spacer()

                    if let fired = store.lastFired {
                        Text("Last run: \(fired)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                if store.shortcuts.isEmpty {
                    EmptyShortcuts()
                } else {
                    ForEach(store.shortcuts) { shortcut in
                        ShortcutRow(shortcut: shortcut)
                    }
                }

                DedicatedKeysNote()
            }
            .padding(24)
        }
    }
}

private struct EmptyShortcuts: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nothing bound yet.").font(.headline)
            Text("""
            A shortcut listens for one key combination and does one thing — \
            opens an app, opens a file or a web page, or runs a short \
            AppleScript. It works wherever you are, whatever has focus.
            """)
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// The bit that makes this a *keyboard* feature rather than a generic hot-key
/// utility, so it is worth spelling out.
private struct DedicatedKeysNote: View {
    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                Label("Turning an AK980 key into a macro key", systemImage: "keyboard")
                    .font(.callout).bold()
                Text("""
                macOS ignores F13 to F20 entirely — nothing is bound to them and \
                nothing ever will be. Remap a key on the keyboard to one of those \
                in the Keys pane, then bind it here, and you have a dedicated \
                macro key that cannot clash with anything.

                Plain combinations work too, but the system claims a lot of them. \
                If one refuses to register, something else already owns it — \
                Spotlight and the screenshot shortcuts are the usual suspects.
                """)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                Divider().padding(.vertical, 2)

                Label("The first time music controls run", systemImage: "lock.shield")
                    .font(.callout).bold()
                Text("""
                macOS will ask whether Ajazz Control may control Spotify, and \
                again for Music. Say yes once each and it stops asking. If you \
                say no by accident, it is under Privacy & Security → Automation.
                """)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(6)
        }
    }
}

// MARK: - One shortcut

private struct ShortcutRow: View {
    @EnvironmentObject private var store: ShortcutStore
    let shortcut: Shortcut

    @State private var draft: Shortcut

    init(shortcut: Shortcut) {
        self.shortcut = shortcut
        _draft = State(initialValue: shortcut)
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Toggle("", isOn: $draft.enabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    TextField("Name it (optional)", text: $draft.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)

                    KeyRecorder(keyCode: $draft.keyCode, modifiers: $draft.modifiers)
                        .frame(width: 150, height: 24)

                    Spacer()

                    Button(role: .destructive) {
                        store.remove(shortcut)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }

                ActionEditor(action: $draft.action)

                if store.conflicting.contains(shortcut.id) {
                    Label(store.isDuplicate(draft)
                          ? "Another shortcut already uses this combination."
                          : "macOS would not give us this combination — something else owns it.",
                          systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                }

                HStack {
                    Button("Test it") { store.run(draft) }
                        .controlSize(.small)
                    Spacer()
                    Text(draft.isBound ? draft.keyDescription : "no key set")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(6)
        }
        .onChange(of: draft) { updated in
            store.update(updated)
        }
    }
}

// MARK: - What it does

private struct ActionEditor: View {
    @Binding var action: Shortcut.Action

    private enum Kind: String, CaseIterable, Identifiable {
        case app = "Open app"
        case open = "Open file or link"
        case media = "Music"
        case status = "Keyboard"
        case script = "AppleScript"
        var id: String { rawValue }
    }

    private var kind: Kind {
        switch action {
        case .launchApp:   return .app
        case .open:        return .open
        case .media:       return .media
        case .keyboardStatus: return .status
        case .appleScript: return .script
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: Binding(
                get: { kind },
                set: { newKind in
                    // Changing the kind starts that action empty rather than
                    // trying to reinterpret the old value as something it isn't.
                    switch newKind {
                    case .app:    action = .launchApp(path: "")
                    case .open:   action = .open(target: "")
                    case .media:  action = .media(command: .playPause)
                    case .status: action = .keyboardStatus
                    case .script: action = .appleScript(source: "")
                    }
                })) {
                ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 500)

            switch action {
            case let .launchApp(path):
                HStack {
                    Text(path.isEmpty ? "No app chosen"
                                      : (path as NSString).lastPathComponent)
                        .foregroundStyle(path.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                    Spacer()
                    Button("Choose…") { chooseApp() }
                        .controlSize(.small)
                }

            case let .open(target):
                TextField("A file, a folder, or https://…", text: Binding(
                    get: { target },
                    set: { action = .open(target: $0) }))
                .textFieldStyle(.roundedBorder)

            case let .media(command):
                VStack(alignment: .leading, spacing: 6) {
                    Picker("", selection: Binding(
                        get: { command },
                        set: { action = .media(command: $0) })) {
                        ForEach(Shortcut.MediaCommand.allCases) { option in
                            Label(option.title, systemImage: option.symbol).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 420)

                    Text("""
                    Goes to whichever of Spotify or Apple Music is actually \
                    playing. If neither is, it falls back to whichever is open, \
                    so Play still starts something.
                    """)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

            case .keyboardStatus:
                Text("""
                Puts a card on the keyboard's own screen for a few seconds \
                saying the cable is live, then puts back whatever was there.
                """)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            case let .appleScript(source):
                TextEditor(text: Binding(
                    get: { source },
                    set: { action = .appleScript(source: $0) }))
                .font(.system(.callout, design: .monospaced))
                .frame(height: 76)
                .overlay(RoundedRectangle(cornerRadius: 5)
                    .stroke(.separator, lineWidth: 1))
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            action = .launchApp(path: url.path)
        }
    }
}
