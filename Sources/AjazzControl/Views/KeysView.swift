//
//  KeysView.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Per-key colours and remapping.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import SwiftUI
import AjazzKit

/// The physical keyboard, drawn from the vendor's own layout file.
struct KeysView: View {
    @EnvironmentObject private var device: DeviceController

    @State private var selected: Set<Int> = []          // key indices
    @State private var colours: [Int: RGB] = [:]        // keyIndex -> colour
    @State private var brush = Color.red
    @State private var wireless = false

    private let keySize: CGFloat = 38
    private let gap: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Header("Keys", "Click keys to colour them. \(AK980Layout.keys.count) keys, straight from the keyboard's own layout.")

            // Laid out as plain rows and columns. Absolute positioning inside
            // a scroll view was giving an empty view; this is boring and works.
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(0..<AK980Layout.rows, id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(0..<AK980Layout.columns, id: \.self) { column in
                                if let key = AK980Layout.key(row: row, column: column) {
                                    KeyCap(key: key,
                                           colour: colours[key.keyIndex],
                                           selected: selected.contains(key.keyIndex))
                                    .frame(width: keySize, height: keySize)
                                    .onTapGesture { toggle(key.keyIndex) }
                                } else {
                                    Color.clear.frame(width: keySize, height: keySize)
                                }
                            }
                        }
                    }
                }
                .padding(10)
            }
            .background(Color.black.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 12) {
                ColorPicker("Brush", selection: $brush, supportsOpacity: false)
                    .frame(width: 110)
                Button("Paint selected") {
                    let rgb = RGB(hex: brush.hexString) ?? RGB(red: 255, green: 0, blue: 0)
                    for index in selected { colours[index] = rgb }
                }
                .disabled(selected.isEmpty)
                Button("Clear selected") {
                    for index in selected { colours.removeValue(forKey: index) }
                }
                .disabled(selected.isEmpty)
                Button("Select all") { selected = Set(AK980Layout.keys.map(\.keyIndex)) }
                Button("Deselect") { selected.removeAll() }
                Spacer()
            }

            Divider()

            HStack(spacing: 12) {
                Picker("Link", selection: $wireless) {
                    Text("USB").tag(false)
                    Text("2.4 GHz").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)

                Button("Send colours to keyboard") { applyPerKey() }
                    .buttonStyle(.borderedProminent)
                    .disabled(colours.isEmpty || device.busy)
                Spacer()
            }

            GroupBox {
                Label("""
                Per-key colour is decoded from the vendor software but not yet \
                confirmed on hardware — it is the one feature here that might not \
                behave. The keyboard reports whether it accepted each packet, so \
                the status bar below will say either way.
                """, systemImage: "flask")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(4)
            }

            Spacer()
        }
        .padding(24)
    }

    private func toggle(_ index: Int) {
        if selected.contains(index) { selected.remove(index) } else { selected.insert(index) }
    }

    private func applyPerKey() {
        // The wire format is one entry per LED index, so build a full-length
        // array with unlit keys left black.
        var buffer = [RGB](repeating: .off, count: AK980Layout.ledSlots)
        for key in AK980Layout.keys {
            if let colour = colours[key.keyIndex], key.lightIndex < buffer.count {
                buffer[key.lightIndex] = colour
            }
        }
        device.applyPerKey(colours: buffer, wireless: wireless)
    }
}

private struct KeyCap: View {
    let key: KeyDefinition
    let colour: RGB?
    let selected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(colour.map { Color(rgb: $0) } ?? Color.gray.opacity(0.18))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(selected ? Color.accentColor : Color.black.opacity(0.25),
                            lineWidth: selected ? 2 : 1))
            .overlay(
                Text(key.name)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(labelColour)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(2))
    }

    private var labelColour: Color {
        guard let colour else { return .primary }
        return colour.intensity > 140 ? .black : .white
    }
}
