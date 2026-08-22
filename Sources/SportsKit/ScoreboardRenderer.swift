//
//  ScoreboardRenderer.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  Drawing a card at 240x135 for the panel.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import CoreGraphics
import CoreText
import AjazzKit

/// Draws a card onto the keyboard's 240 x 135 panel.
///
/// Design constraints worth stating, because they drive every choice here: the
/// screen is small, unlit text on it is hard to read, and you look at it for
/// about a second while doing something else. So: very few elements, one thing
/// dominant, high contrast, and no detail that needs a second look.
public struct ScoreboardRenderer {

    public var width = 240
    public var height = 135

    public init() {}

    public func render(_ card: Card) -> DecodedFrame {
        let context = makeContext()
        background(context)

        switch card {
        case let .match(match): draw(match, in: context)
        case let .race(race):   draw(race, in: context)
        case let .idle(idle):   draw(idle, in: context)
        }

        return frame(from: context)
    }

    // MARK: - Status

    /// A card about the keyboard itself, rather than about sport.
    ///
    /// Everything on it comes from the Mac. The keyboard reports nothing we can
    /// ask it — firmware and battery queries both come back rejected, and the
    /// vendor collection sends no unsolicited reports at all, so there is no way
    /// to read the battery level or whether the keyboard is in Mac or Windows
    /// layout mode. Rather than print a plausible-looking guess, this shows only
    /// what is actually known to be true.
    public func renderStatus(headline: String,
                             detail: String,
                             footer footerText: String) -> DecodedFrame {
        let context = makeContext()
        background(context)

        let accent = rgb(0x3D, 0xDC, 0x84)

        // A lit dot, because a coloured indicator reads as "live" at a glance
        // from a keyboard's distance in a way that a word does not.
        context.setFillColor(accent)
        context.fillEllipse(in: CGRect(x: 18, y: 135 - 34, width: 11, height: 11))

        text(headline, at: CGPoint(x: 38, y: 22), size: 21, weight: .bold,
             color: .white, align: .left, in: context)
        text(detail, at: CGPoint(x: 120, y: 62), size: 16, weight: .regular,
             color: rgb(0xC8, 0xCE, 0xD6), align: .center, in: context)
        text(footerText, at: CGPoint(x: 120, y: 100), size: 12, weight: .regular,
             color: rgb(0x8A, 0x8F, 0x98), align: .center, in: context)

        return frame(from: context)
    }

    // MARK: - Match

    private func draw(_ match: Match, in ctx: CGContext) {
        let accent: CGColor
        switch match.state {
        case .live:      accent = rgb(0x3D, 0xDC, 0x84)   // green while it is on
        case .finished:  accent = rgb(0x8A, 0x8F, 0x98)
        case .scheduled: accent = rgb(0x4F, 0x9C, 0xF5)
        }

        header(match.league, accent: accent, in: ctx)

        // Rows rather than columns: the abbreviations sit above the score so a
        // long name and a two-digit score can never collide.
        text(match.home.abbreviation.uppercased(), at: CGPoint(x: 12, y: 30),
             size: 19, weight: .bold, color: .white, align: .left, in: ctx)
        text(match.away.abbreviation.uppercased(), at: CGPoint(x: 228, y: 30),
             size: 19, weight: .bold, color: .white, align: .right, in: ctx)

        if let home = match.home.score, let away = match.away.score {
            let leader: (CGColor, CGColor)
            if home > away        { leader = (.white, rgb(0x7E, 0x86, 0x92)) }
            else if away > home   { leader = (rgb(0x7E, 0x86, 0x92), .white) }
            else                  { leader = (.white, .white) }

            text("\(home)", at: CGPoint(x: 104, y: 56), size: 44, weight: .bold,
                 color: leader.0, align: .right, in: ctx)
            text("\(away)", at: CGPoint(x: 136, y: 56), size: 44, weight: .bold,
                 color: leader.1, align: .left, in: ctx)
            text("–", at: CGPoint(x: 120, y: 62), size: 26, weight: .regular,
                 color: rgb(0x4A, 0x51, 0x5B), align: .center, in: ctx)
        } else {
            text("vs", at: CGPoint(x: 120, y: 64), size: 24, weight: .regular,
                 color: rgb(0x8A, 0x8F, 0x98), align: .center, in: ctx)
        }

        footer(match.detail.uppercased(), accent: accent, in: ctx)
    }

    // MARK: - Race

    private func draw(_ race: Race, in ctx: CGContext) {
        let accent = rgb(0xE1, 0x00, 0x00)               // F1 red
        header(race.name, accent: accent, in: ctx)

        var y: CGFloat = 36
        for entry in race.positions.prefix(3) {
            let podium: CGColor
            switch entry.position {
            case 1:  podium = rgb(0xFF, 0xD4, 0x3B)
            case 2:  podium = rgb(0xC7, 0xCD, 0xD4)
            default: podium = rgb(0xCD, 0x7F, 0x32)
            }
            text("\(entry.position)", at: CGPoint(x: 14, y: y), size: 22, weight: .bold,
                 color: podium, align: .center, in: ctx)
            text(entry.driver, at: CGPoint(x: 30, y: y + 1), size: 20, weight: .bold,
                 color: .white, align: .left, in: ctx)
            text(entry.gap, at: CGPoint(x: 228, y: y + 4), size: 13, weight: .regular,
                 color: rgb(0x9A, 0xA0, 0xA8), align: .right, in: ctx)
            y += 28
        }

        footer(race.status, accent: accent, in: ctx)
    }

    // MARK: - Idle

    /// The idle card deliberately shows no clock.
    ///
    /// It used to print HH:mm, which meant the card changed every minute, which
    /// meant re-uploading the whole screen every minute — a "LOADING 0-100%"
    /// sweep across the panel, around the clock, forever. The keyboard keeps its
    /// own clock and we sync it, so drawing a second one cost a flash write a
    /// minute to duplicate something already on screen.
    ///
    /// What goes here instead is static: what is coming up, or that nothing is.
    /// It uploads once and then sits there.
    private func draw(_ idle: Idle, in ctx: CGContext) {
        let accent = rgb(0x4F, 0x9C, 0xF5)

        text(idle.headline, at: CGPoint(x: 120, y: 42), size: 24, weight: .bold,
             color: .white, align: .center, in: ctx)
        text(idle.subtitle, at: CGPoint(x: 120, y: 82), size: 15, weight: .regular,
             color: accent, align: .center, in: ctx)
    }

    // MARK: - Furniture

    private func header(_ title: String, accent: CGColor, in ctx: CGContext) {
        fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: 3), accent, in: ctx)
        text(truncate(title, to: 26), at: CGPoint(x: 120, y: 10), size: 12, weight: .bold,
             color: accent, align: .center, in: ctx)
    }

    private func footer(_ detail: String, accent: CGColor, in ctx: CGContext) {
        fill(CGRect(x: 0, y: CGFloat(height) - 26, width: CGFloat(width), height: 26),
             rgb(0x16, 0x1A, 0x22), in: ctx)
        text(truncate(detail, to: 30), at: CGPoint(x: 120, y: CGFloat(height) - 20),
             size: 14, weight: .bold, color: accent, align: .center, in: ctx)
    }

    private func background(_ ctx: CGContext) {
        ctx.setFillColor(rgb(0x0B, 0x0E, 0x14))
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
    }

    /// Fill using **top-down** coordinates, matching how `text` positions things.
    /// CoreGraphics puts the origin at the bottom left, and mixing the two
    /// conventions previously put the header bar along the bottom edge.
    private func fill(_ rect: CGRect, _ color: CGColor, in ctx: CGContext) {
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: rect.minX, y: CGFloat(height) - rect.maxY,
                        width: rect.width, height: rect.height))
    }

    private func truncate(_ text: String, to limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }

    // MARK: - Drawing primitives

    public enum Weight { case regular, bold }
    public enum Align { case left, center, right }

    private func text(_ string: String, at point: CGPoint, size: CGFloat, weight: Weight,
                      color: CGColor, align: Align, in ctx: CGContext) {
        guard !string.isEmpty else { return }
        let fontName = weight == .bold ? "HelveticaNeue-Bold" : "HelveticaNeue"
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        // `.font` and `.foregroundColor` come from AppKit/UIKit; with only
        // CoreText available the CT attribute names are the portable spelling.
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: string, attributes: attributes))
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)

        var x = point.x
        switch align {
        case .left:   break
        case .center: x -= bounds.width / 2
        case .right:  x -= bounds.width
        }

        // The context is flipped so callers can think top-down.
        ctx.textPosition = CGPoint(x: x, y: CGFloat(height) - point.y - size * 0.82)
        CTLineDraw(line, ctx)
    }

    private func rgb(_ r: Int, _ g: Int, _ b: Int) -> CGColor {
        CGColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    private func makeContext() -> CGContext {
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: space, bitmapInfo: info) else {
            fatalError("could not create a drawing context")
        }
        return ctx
    }

    private func frame(from ctx: CGContext) -> DecodedFrame {
        guard let data = ctx.data else {
            return DecodedFrame(rgba: [UInt8](repeating: 0, count: width * height * 4),
                                width: width, height: height, delayMilliseconds: 0)
        }
        let count = width * height * 4
        let buffer = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: count)
        return DecodedFrame(rgba: Array(buffer), width: width, height: height, delayMilliseconds: 0)
    }
}

private extension CGColor {
    static var white: CGColor { CGColor(red: 1, green: 1, blue: 1, alpha: 1) }
}
