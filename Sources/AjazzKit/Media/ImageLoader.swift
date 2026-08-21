//
//  ImageLoader.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Decoding stills and GIFs into frames.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import CoreGraphics
import ImageIO

public struct DecodedFrame: Sendable {
    public let rgba: [UInt8]
    public let width: Int
    public let height: Int
    /// Frame delay in milliseconds; 0 for still images.
    public let delayMilliseconds: Int

    // A public struct gets an *internal* memberwise initialiser unless you write
    // one, so callers outside the module cannot construct frames without this.
    public init(rgba: [UInt8], width: Int, height: Int, delayMilliseconds: Int) {
        self.rgba = rgba
        self.width = width
        self.height = height
        self.delayMilliseconds = delayMilliseconds
    }

    /// Same pixels, different frame delay.
    public func withDelay(_ milliseconds: Int) -> DecodedFrame {
        DecodedFrame(rgba: rgba, width: width, height: height,
                     delayMilliseconds: milliseconds)
    }
}

public enum ImageLoader {

    /// Decode a still image or an animated GIF into straight RGBA8 frames.
    public static func load(path: String, maxFrames: Int = 140) throws -> [DecodedFrame] {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw HIDError.unsupportedImage(path)
        }
        let count = min(CGImageSourceGetCount(source), maxFrames)
        guard count > 0 else { throw HIDError.unsupportedImage(path) }

        var frames: [DecodedFrame] = []
        for index in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            let delay = gifDelayMilliseconds(source: source, index: index)
            frames.append(try rasterize(image, delayMilliseconds: delay))
        }
        guard !frames.isEmpty else { throw HIDError.unsupportedImage(path) }
        return frames
    }

    private static func gifDelayMilliseconds(source: CGImageSource, index: Int) -> Int {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        else { return 0 }
        let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
        let seconds = unclamped ?? clamped ?? 0
        return Int((seconds * 1000).rounded())
    }

    private static func rasterize(_ image: CGImage, delayMilliseconds: Int) throws -> DecodedFrame {
        let width = image.width
        let height = image.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue

        let drawn: Bool = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            // Composite over black so transparent GIF regions read as "off" pixels
            // rather than whatever happened to be in the buffer.
            context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw HIDError.unsupportedImage("<cgcontext>") }
        return DecodedFrame(rgba: buffer, width: width, height: height,
                            delayMilliseconds: delayMilliseconds)
    }

    /// A single flat colour filling the whole panel. Deliberately crude: if any
    /// pixel data reaches the display at all, this is impossible to miss, and it
    /// stays on screen rather than flashing past.
    public static func solid(_ color: RGB, width: Int = 240, height: Int = 135) -> DecodedFrame {
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for pixel in stride(from: 0, to: rgba.count, by: 4) {
            rgba[pixel] = color.red
            rgba[pixel + 1] = color.green
            rgba[pixel + 2] = color.blue
        }
        return DecodedFrame(rgba: rgba, width: width, height: height, delayMilliseconds: 0)
    }

    /// Eight solid colour blocks across the width, in a fixed order, with a
    /// white marker column at the very left edge.
    ///
    /// This measures the stride directly. If the panel shows the eight colours
    /// once, left to right, the row width is what we think it is. If it shows
    /// them twice or three times, the firmware's row is that fraction of ours,
    /// and the repeat count gives the exact ratio. The colours are ordered so
    /// any mirroring or rotation is obvious too.
    public static func ruler(width: Int = 240, height: Int = 135) -> DecodedFrame {
        let bands: [RGB] = [
            RGB(red: 255, green: 0,   blue: 0),     // red
            RGB(red: 255, green: 128, blue: 0),     // orange
            RGB(red: 255, green: 255, blue: 0),     // yellow
            RGB(red: 0,   green: 255, blue: 0),     // green
            RGB(red: 0,   green: 255, blue: 255),   // cyan
            RGB(red: 0,   green: 0,   blue: 255),   // blue
            RGB(red: 255, green: 0,   blue: 255),   // magenta
            RGB(red: 255, green: 255, blue: 255),   // white
        ]
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        let bandWidth = max(1, width / bands.count)
        for y in 0..<height {
            for x in 0..<width {
                let colour = bands[min(bands.count - 1, x / bandWidth)]
                let offset = (y * width + x) * 4
                // Top eight rows stay black so the first row is identifiable.
                let dark = y < 8
                rgba[offset]     = dark ? 0 : colour.red
                rgba[offset + 1] = dark ? 0 : colour.green
                rgba[offset + 2] = dark ? 0 : colour.blue
                rgba[offset + 3] = 255
            }
        }
        return DecodedFrame(rgba: rgba, width: width, height: height, delayMilliseconds: 0)
    }

    /// Render a labelled test pattern. Uploading this and photographing the panel
    /// settles orientation, byte order and the header-offset question in one shot.
    public static func testPattern(width: Int = 240, height: Int = 135) -> DecodedFrame {
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                var r: UInt8 = 0, g: UInt8 = 0, b: UInt8 = 0
                if y < 12 {
                    // Top stripe: pure red. If it shows up on the bottom, the walk
                    // is bottom-up. If on a side, rows and columns are transposed.
                    r = 255
                } else if x < 12 {
                    // Left stripe: pure green.
                    g = 255
                } else if x >= width - 12 {
                    // Right stripe: pure blue.
                    b = 255
                } else {
                    // Body: horizontal red ramp, vertical green ramp. A byte-order
                    // mistake turns this smooth gradient into visible banding.
                    r = UInt8(x * 255 / max(1, width - 1))
                    g = UInt8(y * 255 / max(1, height - 1))
                    b = 64
                }
                rgba[offset] = r
                rgba[offset + 1] = g
                rgba[offset + 2] = b
                rgba[offset + 3] = 255
            }
        }
        return DecodedFrame(rgba: rgba, width: width, height: height, delayMilliseconds: 0)
    }
}
