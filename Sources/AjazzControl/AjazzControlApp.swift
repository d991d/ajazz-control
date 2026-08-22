//
//  AjazzControlApp.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  App entry point, window and menu-bar scenes.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import SwiftUI
import AppKit

@main
struct AjazzControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var device = DeviceController()
    @StateObject private var scoreboard = ScoreboardController()
    @StateObject private var shortcuts = ShortcutStore()

    var body: some Scene {
        WindowGroup("Ajazz Control") {
            RootView()
                .environmentObject(device)
                .environmentObject(scoreboard)
                .environmentObject(shortcuts)
                .frame(minWidth: 860, minHeight: 560)
                .task {
                    scoreboard.attach(to: device)
                    shortcuts.onKeyboardStatus = { [weak device] in device?.showStatusCard() }
                }
        }
        .windowResizability(.contentMinSize)

        // The scoreboard also lives in the menu bar, so scores are visible
        // without keeping a window open.
        MenuBarExtra {
            ScoreboardMenu()
                .environmentObject(scoreboard)
                .environmentObject(device)
                .task { scoreboard.attach(to: device) }
        } label: {
            Text(scoreboard.settings.enabled ? scoreboard.status : "Ajazz")
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing the window leaves the scoreboard running in the menu bar.
        false
    }
}

enum Pane: String, CaseIterable, Identifiable {
    case lighting = "Lighting"
    case keys = "Keys"
    case screen = "Screen"
    case shortcuts = "Shortcuts"
    case scoreboard = "Live Sport"
    case settings = "Settings"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .lighting:   return "lightbulb"
        case .keys:       return "keyboard"
        case .screen:     return "photo"
        case .shortcuts:  return "command"
        case .scoreboard: return "sportscourt"
        case .settings:   return "gearshape"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var device: DeviceController
    @State private var pane: Pane = .lighting

    // A plain two-column layout rather than NavigationSplitView: on macOS 13
    // the split view kept collapsing its sidebar with no way back, and the API
    // to pin it open is 14-only. This cannot collapse.
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List {
                    ForEach(Pane.allCases) { item in
                        SidebarRow(item: item, selected: item == pane) { pane = item }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)

                ConnectionBadge()
            }
            .frame(width: 210)
            .background(.regularMaterial)

            Divider()

            VStack(spacing: 0) {
                Group {
                    switch pane {
                    case .lighting:   LightingView()
                    case .keys:       KeysView()
                    case .screen:     ScreenView()
                    case .shortcuts:  ShortcutsView()
                    case .scoreboard: ScoreboardView()
                    case .settings:   SettingsPaneView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                StatusBar()
            }
        }
    }
}

private struct SidebarRow: View {
    let item: Pane
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(item.rawValue, systemImage: item.symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 5)
                .padding(.horizontal, 8)
                .background(selected ? Color.accentColor.opacity(0.25) : .clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
    }
}

struct ConnectionBadge: View {
    @EnvironmentObject private var device: DeviceController

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(colour)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).bold()
                Text(subtitle).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        .padding(8)
    }

    private var colour: Color {
        switch device.connection {
        case .connected: return .green
        case .searching: return .orange
        case .missing:   return .red
        }
    }

    private var title: String {
        switch device.connection {
        case let .connected(product): return product
        case .searching:              return "Looking…"
        case .missing:                return "Not connected"
        }
    }

    private var subtitle: String {
        switch device.connection {
        case .connected: return "USB · ready"
        case .searching: return "scanning USB"
        // Worth saying plainly: over Bluetooth the keyboard exposes only the
        // typing interface, so none of this can reach it.
        case .missing:   return "connect the USB-C cable"
        }
    }
}

struct StatusBar: View {
    @EnvironmentObject private var device: DeviceController

    var body: some View {
        HStack(spacing: 10) {
            if device.busy { ProgressView().controlSize(.small) }
            Text(device.lastMessage.isEmpty ? " " : device.lastMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if let progress = device.uploadProgress {
                ProgressView(value: progress).frame(width: 130)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
