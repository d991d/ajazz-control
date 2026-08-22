//
//  ScoreboardView.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Live-sport pane and its menu-bar twin.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import SwiftUI
import SportsKit

struct ScoreboardView: View {
    @EnvironmentObject private var scoreboard: ScoreboardController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Header("Live Sport", "Scores and results on the keyboard screen, updated by themselves.")

                Toggle("Show live sport on the keyboard", isOn: Binding(
                    get: { scoreboard.settings.enabled },
                    set: { scoreboard.settings.enabled = $0 }))
                .toggleStyle(.switch)

                GroupBox("Now") {
                    HStack {
                        Text(scoreboard.status).font(.title3).bold()
                        Spacer()
                        Button("Refresh") { scoreboard.refreshNow() }
                    }
                    .padding(6)
                }

                GroupBox("Competitions") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 6)],
                              alignment: .leading, spacing: 6) {
                        ForEach(Competition.all, id: \.id) { competition in
                            Toggle(competition.display, isOn: Binding(
                                get: { scoreboard.settings.competitionIDs.contains(competition.id) },
                                set: { on in
                                    if on { scoreboard.settings.competitionIDs.insert(competition.id) }
                                    else { scoreboard.settings.competitionIDs.remove(competition.id) }
                                }))
                        }
                        Toggle("Formula 1", isOn: Binding(
                            get: { scoreboard.settings.includeF1 },
                            set: { scoreboard.settings.includeF1 = $0 }))
                    }
                    .padding(6)
                }

                GroupBox("Follow one team") {
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("e.g. Manchester United — leave empty for everything",
                                  text: Binding(
                                    get: { scoreboard.settings.teamFilter },
                                    set: { scoreboard.settings.teamFilter = $0 }))
                        .textFieldStyle(.roundedBorder)
                        Text("Matches on part of the name, so \"United\" or \"MAN\" both work.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(6)
                }

                GroupBox("Behaviour") {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                        GridRow {
                            Text("Check every").gridColumnAlignment(.trailing)
                            Picker("", selection: Binding(
                                get: { scoreboard.settings.refreshSeconds },
                                set: { scoreboard.settings.refreshSeconds = $0 })) {
                                Text("20 seconds").tag(20)
                                Text("30 seconds").tag(30)
                                Text("45 seconds").tag(45)
                                Text("1 minute").tag(60)
                                Text("2 minutes").tag(120)
                            }
                            .frame(width: 180)
                        }
                        GridRow {
                            Text("Seconds per match").gridColumnAlignment(.trailing)
                            Stepper("\(scoreboard.settings.cardSeconds)", value: Binding(
                                get: { scoreboard.settings.cardSeconds },
                                set: { scoreboard.settings.cardSeconds = $0 }), in: 3...20)
                            .frame(width: 120)
                        }
                        GridRow {
                            Text("").gridColumnAlignment(.trailing)
                            Toggle("Keep my picture in the rotation", isOn: Binding(
                                get: { scoreboard.settings.includeMyPicture },
                                set: { scoreboard.settings.includeMyPicture = $0 }))
                        }
                        GridRow {
                            Text("").gridColumnAlignment(.trailing)
                            Text("""
                            Your uploaded picture takes a turn alongside the \
                            scores instead of being replaced by them. The sport \
                            gets two slots rather than three to make room. An \
                            animated picture shows its first frame while it is \
                            sharing; on its own it still animates in full.
                            """)
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        GridRow {
                            Text("").gridColumnAlignment(.trailing)
                            Toggle("Show what's coming up when nothing is on", isOn: Binding(
                                get: { scoreboard.settings.idleClock },
                                set: { scoreboard.settings.idleClock = $0 }))
                        }
                        GridRow {
                            Text("").gridColumnAlignment(.trailing)
                            Toggle("Keep the keyboard clock in sync", isOn: Binding(
                                get: { scoreboard.settings.syncClockHourly },
                                set: { scoreboard.settings.syncClockHourly = $0 }))
                        }
                    }
                    .padding(6)
                }

                Text("""
                The screen is only rewritten when something actually changes — a \
                new score, a different match. Re-sending an identical picture \
                would write to the keyboard's flash for no reason.

                The panel holds each frame for at most half a second, so a \
                longer dwell is built by sending the same card several times. \
                Every repeat is another 65 KB over the wire — that is what the \
                loading sweep on the keyboard is showing — so the rotation is \
                capped and the dwell shortened to keep it brief.

                Following a single team is much the faster case: one card is one \
                frame, and it uploads almost instantly.
                """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
        }
    }
}

/// The same controls, condensed for the menu bar.
struct ScoreboardMenu: View {
    @EnvironmentObject private var scoreboard: ScoreboardController
    @EnvironmentObject private var device: DeviceController

    var body: some View {
        Toggle("Show live sport", isOn: Binding(
            get: { scoreboard.settings.enabled },
            set: { scoreboard.settings.enabled = $0 }))

        Text(scoreboard.status)
        if let pushed = scoreboard.lastPush {
            Text("Updated \(pushed.formatted(date: .omitted, time: .shortened))")
        }

        Button("Refresh now") { scoreboard.refreshNow() }
        Button("Sync keyboard clock") { device.syncClock() }

        Divider()

        Button("Open Ajazz Control") {
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
        Button("Quit") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
