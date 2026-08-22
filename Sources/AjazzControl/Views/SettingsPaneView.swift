//
//  SettingsPaneView.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Keyboard behaviour settings.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import SwiftUI
import AppKit
import AjazzKit

struct SettingsPaneView: View {
    @EnvironmentObject private var device: DeviceController

    @AppStorage("kb.disableWin")    private var disableWin = false
    @AppStorage("kb.disableAltF4")  private var disableAltF4 = false
    @AppStorage("kb.disableAltTab") private var disableAltTab = false
    @AppStorage("kb.fnToggle")      private var fnToggle = false
    @AppStorage("kb.sleepMinutes")  private var sleepMinutes = 5
    @AppStorage("kb.response")      private var response = 3

    /// What is actually being remembered, so the toggle is not a promise the
    /// user has to take on trust.
    private var summary: String {
        var parts: [String] = []
        if device.profile.lighting != nil { parts.append("lighting") }
        if device.profile.behaviour != nil { parts.append("settings") }
        if device.profile.screenFile != nil { parts.append("picture") }
        return parts.isEmpty ? "nothing stored yet" : "storing " + parts.joined(separator: ", ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Header("Settings", "Keyboard behaviour, stored on the keyboard itself.")

                GroupBox("Keys to ignore") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Disable the Windows / Command key", isOn: $disableWin)
                        Toggle("Disable Alt + F4", isOn: $disableAltF4)
                        Toggle("Disable Alt + Tab", isOn: $disableAltTab)
                    }
                    .padding(6)
                }

                GroupBox("Behaviour") {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                        GridRow {
                            Text("Fn layer").gridColumnAlignment(.trailing)
                            Picker("", selection: $fnToggle) {
                                Text("Hold").tag(false)
                                Text("Toggle").tag(true)
                            }
                            .pickerStyle(.segmented).frame(width: 190)
                        }
                        GridRow {
                            Text("Sleep after").gridColumnAlignment(.trailing)
                            Picker("", selection: $sleepMinutes) {
                                Text("Never").tag(0)
                                Text("1 minute").tag(1)
                                Text("3 minutes").tag(3)
                                Text("5 minutes").tag(5)
                                Text("10 minutes").tag(10)
                                Text("30 minutes").tag(30)
                            }
                            .frame(width: 190)
                        }
                        GridRow {
                            Text("Key response").gridColumnAlignment(.trailing)
                            HStack {
                                Slider(value: Binding(
                                    get: { Double(response) },
                                    set: { response = Int($0) }), in: 1...5, step: 1)
                                .frame(width: 220)
                                Text("\(response)").monospacedDigit()
                            }
                        }
                    }
                    .padding(6)
                }

                GroupBox("Remembering your setup") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Set the keyboard back up when it reconnects", isOn: Binding(
                            get: { device.restoreScreenOnReconnect },
                            set: { device.restoreScreenOnReconnect = $0 }))

                        Text("""
                        Switching between USB, Bluetooth and the dongle makes \
                        the firmware reload its own defaults — the AJAZZ startup \
                        animation comes back and your picture is gone. \
                        Unplugging does the same. The keyboard keeps no record \
                        of any of it, so the Mac does: your lighting, your \
                        behaviour settings, the clock and the picture are stored \
                        here and sent again a couple of seconds after the \
                        keyboard comes back. It is kept on disk, so quitting the \
                        app does not lose it either.
                        """)
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                        Toggle("Say hello on the keyboard's screen when the cable connects",
                               isOn: Binding(
                                get: { device.showStatusOnConnect },
                                set: { device.showStatusOnConnect = $0 }))

                        Text("""
                        A card for a few seconds saying the cable is live, then \
                        your picture or the scores come back. It only ever says \
                        USB: on Bluetooth and the dongle there is no channel to \
                        write to, so the moment you would most want to be told \
                        which mode you are on is the moment we lose the ability \
                        to say. The keyboard answers no questions either — no \
                        battery level, no Mac or Windows layout state — so the \
                        card shows only what is certain.
                        """)
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                        HStack {
                            Button("Apply my setup now") { device.restoreProfile(force: true) }
                                .disabled(device.busy || !device.connection.isConnected)
                            Button("Show status now") { device.showStatusCard() }
                                .disabled(device.busy || !device.connection.isConnected)
                            Spacer()
                            Text(summary).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(6)
                }

                GroupBox("Screen indicators") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Keep the Num Lock icon lit", isOn: Binding(
                            get: { device.forceNumLock },
                            set: { device.forceNumLock = $0 }))

                        Text("""
                        macOS has no Num Lock — the numeric keypad always types                         digits — so it never tells the keyboard to light that                         icon, and pressing the key does nothing to it. This sends                         the indicator ourselves. Caps Lock already works and is                         left to macOS.
                        """)
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                        if device.forceNumLock {
                            HStack(spacing: 8) {
                                Text("LED report id").font(.caption)
                                Picker("", selection: Binding(
                                    get: { device.ledReportID },
                                    set: { device.ledReportID = $0 })) {
                                    Text("0").tag(0)
                                    Text("1").tag(1)
                                    Text("2").tag(2)
                                }
                                .pickerStyle(.segmented).frame(width: 130)
                                Text("only change this if the icon stays dark")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(6)
                }

                HStack {
                    Button("Apply to keyboard") {
                        device.applySettings(disableWin: disableWin,
                                             disableAltF4: disableAltF4,
                                             disableAltTab: disableAltTab,
                                             fnToggle: fnToggle,
                                             sleepMinutes: UInt8(sleepMinutes),
                                             response: UInt8(response))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(device.busy)
                    Spacer()
                }

                GroupBox {
                    Label("""
                    These are written from the vendor software's own format but \
                    have not been confirmed on hardware yet. If something behaves \
                    oddly, hold Fn + Esc for a few seconds to factory reset the \
                    keyboard — nothing here touches firmware.
                    """, systemImage: "flask")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(4)
                }

                AboutBox()

                Spacer()
            }
            .padding(24)
        }
    }
}

/// Who wrote this and where it lives. Every other pane is about the keyboard;
/// this is the one place the app says something about itself.
struct AboutBox: View {
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var body: some View {
        GroupBox("About") {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                    .resizable()
                    .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Ajazz Control").font(.headline)
                    Text("Version \(version) · MIT licensed")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Text("Written by").font(.caption).foregroundStyle(.secondary)
                        Link("d991d", destination: URL(string: "https://github.com/d991d")!)
                            .font(.caption)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    Link("Source on GitHub",
                         destination: URL(string: "https://github.com/d991d/ajazz-control")!)
                    Link("Report an issue",
                         destination: URL(string: "https://github.com/d991d/ajazz-control/issues")!)
                        .font(.caption)
                }
            }
            .padding(6)
        }
    }
}
