//
//  LightingView.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  RGB effects, colour, brightness, speed.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import SwiftUI
import AjazzKit

struct LightingView: View {
    @EnvironmentObject private var device: DeviceController

    @AppStorage("light.mode")       private var modeRaw = Int(LightingMode.rotating.rawValue)
    @AppStorage("light.brightness") private var brightness = 5.0
    @AppStorage("light.speed")      private var speed = 3.0
    @AppStorage("light.direction")  private var directionRaw = 0
    @AppStorage("light.rainbow")    private var rainbow = true
    @AppStorage("light.colour")     private var colourHex = "#FF3B30"

    private var mode: LightingMode { LightingMode(rawValue: UInt8(modeRaw)) ?? .rotating }
    private var colour: Color {
        Color(rgb: RGB(hex: colourHex) ?? RGB(red: 255, green: 59, blue: 48))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Header("Lighting", "All twenty effects built into the firmware.")

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(LightingMode.allCases, id: \.rawValue) { candidate in
                        EffectTile(mode: candidate, selected: candidate == mode) {
                            modeRaw = Int(candidate.rawValue)
                            apply()
                        }
                    }
                }

                Divider()

                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 16) {
                    GridRow {
                        Text("Colour").gridColumnAlignment(.trailing)
                        HStack(spacing: 12) {
                            ColorPicker("", selection: Binding(
                                get: { colour },
                                set: { newValue in
                                    colourHex = newValue.hexString
                                    apply()
                                }), supportsOpacity: false)
                            .labelsHidden()

                            Toggle("Cycle through colours", isOn: Binding(
                                get: { rainbow },
                                set: { rainbow = $0; apply() }))

                            if !mode.usesColor && !rainbow {
                                Text("this effect picks its own colours")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    GridRow {
                        Text("Brightness").gridColumnAlignment(.trailing)
                        SliderRow(value: $brightness, range: 0...5) { apply() }
                    }

                    GridRow {
                        Text("Speed").gridColumnAlignment(.trailing)
                        SliderRow(value: $speed, range: 0...5) { apply() }
                    }

                    GridRow {
                        Text("Direction").gridColumnAlignment(.trailing)
                        Picker("", selection: Binding(
                            get: { directionRaw },
                            set: { directionRaw = $0; apply() })) {
                            Text("Left").tag(0)
                            Text("Down").tag(1)
                            Text("Up").tag(2)
                            Text("Right").tag(3)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 320)
                    }
                }

                HStack {
                    Button("Apply") { apply() }
                        .buttonStyle(.borderedProminent)
                    Button("Turn backlight off") {
                        modeRaw = Int(LightingMode.off.rawValue)
                        apply()
                    }
                    Spacer()
                }
            }
            .padding(24)
        }
    }

    private func apply() {
        device.applyLighting(
            mode: mode,
            color: RGB(hex: colourHex) ?? RGB(red: 255, green: 255, blue: 255),
            rainbow: rainbow,
            brightness: UInt8(brightness),
            speed: UInt8(speed),
            direction: Direction(rawValue: UInt8(directionRaw)) ?? .left)
    }
}

private struct EffectTile: View {
    let mode: LightingMode
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(mode.name.capitalized).font(.callout).bold()
                Text(mode.summary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(selected ? Color.accentColor.opacity(0.22) : Color.gray.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9)
                .stroke(selected ? Color.accentColor : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

private struct SliderRow: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let onChange: () -> Void

    var body: some View {
        HStack {
            Slider(value: $value, in: range, step: 1) { editing in
                if !editing { onChange() }
            }
            .frame(width: 280)
            Text("\(Int(value))").monospacedDigit().frame(width: 22)
        }
    }
}

struct Header: View {
    let title: String
    let subtitle: String

    init(_ title: String, _ subtitle: String) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.title2).bold()
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
        }
    }
}

extension Color {
    init(rgb: RGB) {
        self.init(.sRGB,
                  red: Double(rgb.red) / 255,
                  green: Double(rgb.green) / 255,
                  blue: Double(rgb.blue) / 255)
    }

    var hexString: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X",
                      Int(ns.redComponent * 255),
                      Int(ns.greenComponent * 255),
                      Int(ns.blueComponent * 255))
    }
}
