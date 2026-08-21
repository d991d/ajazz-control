//
//  KeyRecorder.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  A field you press a key combination into.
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

/// Click it, press the combination you want, and it records it.
///
/// SwiftUI has no way to read a raw key event, so this drops to an NSView that
/// becomes first responder and overrides `keyDown`. Nothing is captured until
/// you click it, and Escape backs out — a recorder that swallowed keystrokes
/// while idle would be both alarming and useless.
struct KeyRecorder: NSViewRepresentable {

    @Binding var keyCode: UInt32
    @Binding var modifiers: UInt32

    func makeNSView(context: Context) -> RecorderView {
        let view = RecorderView()
        view.onCapture = { code, mods in
            keyCode = code
            modifiers = mods
        }
        return view
    }

    func updateNSView(_ view: RecorderView, context: Context) {
        view.keyCode = keyCode
        view.modifiers = modifiers
        view.needsDisplay = true
    }

    final class RecorderView: NSView {
        var keyCode: UInt32 = 0
        var modifiers: UInt32 = 0
        var onCapture: ((UInt32, UInt32) -> Void)?
        private var listening = false

        override var acceptsFirstResponder: Bool { true }
        override var intrinsicContentSize: NSSize { NSSize(width: 150, height: 24) }

        override func mouseDown(with event: NSEvent) {
            listening = true
            window?.makeFirstResponder(self)
            needsDisplay = true
        }

        override func resignFirstResponder() -> Bool {
            listening = false
            needsDisplay = true
            return true
        }

        override func keyDown(with event: NSEvent) {
            guard listening else { return super.keyDown(with: event) }

            if event.keyCode == kVK_Escape {
                listening = false
                window?.makeFirstResponder(nil)
                needsDisplay = true
                return
            }

            let mods = Shortcut.carbonModifiers(from: event.modifierFlags)
            keyCode = UInt32(event.keyCode)
            modifiers = mods
            onCapture?(keyCode, mods)

            listening = false
            window?.makeFirstResponder(nil)
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            let rounded = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1),
                                       xRadius: 5, yRadius: 5)
            (listening ? NSColor.controlAccentColor.withAlphaComponent(0.18)
                       : NSColor.controlBackgroundColor).setFill()
            rounded.fill()
            (listening ? NSColor.controlAccentColor
                       : NSColor.separatorColor).setStroke()
            rounded.lineWidth = listening ? 2 : 1
            rounded.stroke()

            let shortcut = Shortcut(keyCode: keyCode, modifiers: modifiers)
            let text = listening ? "Press a key…"
                                 : (shortcut.isBound ? shortcut.keyDescription : "Click to set")
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: shortcut.isBound ? .semibold : .regular),
                .foregroundColor: listening || shortcut.isBound
                    ? NSColor.labelColor : NSColor.secondaryLabelColor,
                .paragraphStyle: style,
            ]
            let size = (text as NSString).size(withAttributes: attributes)
            let origin = NSRect(x: 0, y: (bounds.height - size.height) / 2,
                                width: bounds.width, height: size.height)
            (text as NSString).draw(in: origin, withAttributes: attributes)
        }
    }
}
