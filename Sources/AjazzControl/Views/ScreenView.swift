//
//  ScreenView.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Putting an image or GIF on the panel.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import SwiftUI
import UniformTypeIdentifiers
import AjazzKit

struct ScreenView: View {
    @EnvironmentObject private var device: DeviceController

    @State private var frames: [DecodedFrame] = []
    @State private var sourceName = ""
    @State private var sourceURL: URL?
    @State private var previewImage: NSImage?
    @State private var frameCount = 0
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Header("Screen", "Put any picture or animation on the keyboard's display.")

            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .foregroundStyle(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.5))

                if let previewImage {
                    VStack(spacing: 10) {
                        Image(nsImage: previewImage)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 480, height: 270)   // 240x135 at 2x
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .shadow(radius: 6)
                        Text(frameCount > 1 ? "\(sourceName) · \(frameCount) frames"
                                            : sourceName)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 34))
                            .foregroundStyle(.secondary)
                        Text("Drop a PNG, JPEG or GIF here")
                            .foregroundStyle(.secondary)
                        Text("scaled to 240 × 135 automatically")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(height: 320)
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                loadDropped(providers)
            }

            BuiltInPictures { load($0) }

            HStack(spacing: 12) {
                Button("Choose file…") { chooseFile() }
                Button("Send to keyboard") { upload() }
                    .buttonStyle(.borderedProminent)
                    .disabled(frames.isEmpty || device.busy)
                Spacer()
                Button("Sync clock") { device.syncClock() }
            }

            GroupBox {
                Text("""
                Animations play on the keyboard. Long ones take a while to send — \
                roughly a second per frame — because each 4 KiB block is \
                acknowledged by the firmware before the next one goes out.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(4)
            }

            Spacer()
        }
        .padding(24)
    }

    // MARK: - Loading

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .gif, .image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    private func loadDropped(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in load(url) }
        }
        return true
    }

    private func load(_ url: URL) {
        do {
            let loaded = try ImageLoader.load(path: url.path, maxFrames: 140)
            frames = loaded
            frameCount = loaded.count
            sourceName = url.lastPathComponent
            sourceURL = url
            previewImage = Self.preview(of: loaded[0])
        } catch {
            frames = []
            previewImage = nil
            sourceName = "Could not read \(url.lastPathComponent)"
        }
    }

    private func upload() {
        guard !frames.isEmpty else { return }
        device.uploadScreen(frames: frames, sourceURL: sourceURL)
    }

    /// Render the first frame exactly as the keyboard will see it — same
    /// resampling — so the preview does not flatter the result.
    private static func preview(of frame: DecodedFrame) -> NSImage? {
        let geometry = TFT.Geometry()
        let encoded = TFT.encodeRGB565(rgba: frame.rgba,
                                       sourceWidth: frame.width,
                                       sourceHeight: frame.height,
                                       geometry: geometry)
        var rgba = [UInt8](repeating: 255, count: geometry.width * geometry.height * 4)
        for index in 0..<(geometry.width * geometry.height) {
            let lo = UInt16(encoded[index * 2])
            let hi = UInt16(encoded[index * 2 + 1])
            let value = geometry.bigEndian ? (lo << 8 | hi) : (hi << 8 | lo)
            rgba[index * 4 + 0] = UInt8(((value >> 11) & 0x1F) * 255 / 31)
            rgba[index * 4 + 1] = UInt8(((value >> 5) & 0x3F) * 255 / 63)
            rgba[index * 4 + 2] = UInt8((value & 0x1F) * 255 / 31)
        }

        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: &rgba, width: geometry.width, height: geometry.height,
                                  bitsPerComponent: 8, bytesPerRow: geometry.width * 4,
                                  space: space, bitmapInfo: info),
              let image = ctx.makeImage()
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: geometry.width, height: geometry.height))
    }
}

/// Pictures that ship with the app, already sized for the panel.
///
/// They live in the bundle's Resources/Pictures rather than being drawn in
/// code, so adding another is a matter of dropping a file in — and each one is
/// already 240x135, which means it uploads as a single frame and appears almost
/// instantly.
///
/// Nothing shows here when the app is run straight from SwiftPM: there is no
/// bundle to read, and that is fine, because the built binary always has one.
struct BuiltInPictures: View {
    let onPick: (URL) -> Void

    private var pictures: [URL] {
        guard let directory = Bundle.main.resourceURL?
                .appendingPathComponent("Pictures", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return files
            .filter { ["png", "gif", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    var body: some View {
        let available = pictures
        if !available.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Included").font(.callout).bold()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(available, id: \.path) { url in
                            Button {
                                onPick(url)
                            } label: {
                                VStack(spacing: 4) {
                                    if let image = NSImage(contentsOf: url) {
                                        Image(nsImage: image)
                                            .resizable()
                                            .aspectRatio(240.0 / 135.0, contentMode: .fit)
                                            .frame(width: 96)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                    Text(title(for: url))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .help("Load \(title(for: url))")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    /// "iran-lion-and-sun.png" reads better as "Iran Lion And Sun".
    private func title(for url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}
