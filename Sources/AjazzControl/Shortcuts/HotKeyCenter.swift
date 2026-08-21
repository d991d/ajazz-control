//
//  HotKeyCenter.swift
//  Ajazz Control — macOS configuration for the AJAZZ AK980 V2
//
//  System-wide hot keys, via Carbon.
//
//  Written by d991d
//  https://github.com/d991d
//  https://github.com/d991d/ajazz-control
//
//  MIT licensed. Not affiliated with AJAZZ.
//

import Foundation
import Carbon.HIToolbox

/// Registers system-wide key combinations.
///
/// Carbon rather than an NSEvent global monitor, deliberately. A global monitor
/// sees *every* keystroke you type anywhere on the Mac and needs Accessibility
/// permission to do it. `RegisterEventHotKey` asks the window server to tell us
/// about exactly the combinations we name and nothing else — no permission
/// prompt, no keylogging, and it works while another app has focus.
///
/// The API is old and C-shaped, which is why this file has more ceremony than
/// its job deserves. It is the right primitive nonetheless.
final class HotKeyCenter {

    static let shared = HotKeyCenter()

    private var actions: [UInt32: () -> Void] = [:]
    private var registered: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1
    private var handlerInstalled = false

    /// Four bytes identifying our hot keys to the system: 'AJZZ'.
    private let signature: OSType = 0x414A5A5A

    private init() {}

    /// Claim a combination. Returns false when something else already owns it —
    /// which is normal and worth telling the user about rather than failing
    /// silently, since the usual culprit is Spotlight or a screenshot shortcut.
    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32,
                  action: @escaping () -> Void) -> Bool {
        installHandlerIfNeeded()

        let id = nextID
        nextID += 1

        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                                         GetEventDispatcherTarget(), 0, &reference)
        guard status == noErr, let reference else { return false }

        registered[id] = reference
        actions[id] = action
        return true
    }

    /// Drop every registration. Called before re-registering, because editing a
    /// shortcut means the old combination must stop responding.
    func unregisterAll() {
        for (_, reference) in registered { UnregisterEventHotKey(reference) }
        registered.removeAll()
        actions.removeAll()
    }

    fileprivate func fire(id: UInt32) {
        actions[id]?()
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), hotKeyEventHandler, 1, &spec,
                            Unmanaged.passUnretained(self).toOpaque(), nil)
    }
}

/// A C function pointer, so it cannot capture anything — the instance arrives
/// as `userData` instead.
private let hotKeyEventHandler: EventHandlerUPP = { _, event, userData in
    guard let event, let userData else { return noErr }

    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(event,
                                   EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID),
                                   nil,
                                   MemoryLayout<EventHotKeyID>.size,
                                   nil,
                                   &hotKeyID)
    guard status == noErr else { return noErr }

    let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
    DispatchQueue.main.async { center.fire(id: hotKeyID.id) }
    return noErr
}
