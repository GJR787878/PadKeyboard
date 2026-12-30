//
//  FocusWatcher.swift
//  AllyKeyboard
//
//  Watches the frontmost application's focused UI element through the
//  Accessibility API and reports focus changes. Drives "show the keyboard
//  by itself when a text field is focused" — the way a tablet's floating
//  keyboard comes up when you tap a text box.
//
//  Adapted from OpenOSK (https://github.com/secondtruth/open-osk,
//  MIT License, © 2026 Christian Neff), FocusWatcher.swift.
//

import AppKit
import ApplicationServices

/// What is currently focused in the frontmost app, as far as AX tells us.
struct FocusInfo {
    var isTextInput: Bool
    var role: String?
}

final class FocusWatcher {
    var onFocusChange: ((FocusInfo) -> Void)?

    private var observer: AXObserver?
    private var appElement: AXUIElement?

    private static let textRoles: Set<String> = [
        kAXTextFieldRole,
        kAXTextAreaRole,
        kAXComboBoxRole,
        "AXSearchField",
    ]

    /// Re-attaches the AX observer to the given application. Call whenever
    /// the frontmost app changes.
    func attach(to app: NSRunningApplication?) {
        detach()
        guard
            let app,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
            AXIsProcessTrusted()
        else { return }

        var newObserver: AXObserver?
        let callback: AXObserverCallback = { _, element, _, refcon in
            guard let refcon else { return }
            let watcher = Unmanaged<FocusWatcher>.fromOpaque(refcon).takeUnretainedValue()
            // `kAXFocusedWindowChangedNotification` is posted on the
            // application element itself; the focused element has to be
            // looked up again. Focused-UI-element notifications carry the
            // element that got the focus.
            if let appElement = watcher.appElement, CFEqual(element, appElement) {
                watcher.evaluateCurrentFocus()
            } else {
                watcher.reportFocus(of: element)
            }
        }
        guard
            AXObserverCreate(app.processIdentifier, callback, &newObserver) == .success,
            let newObserver
        else { return }

        let element = AXUIElementCreateApplication(app.processIdentifier)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(
            newObserver, element, kAXFocusedUIElementChangedNotification as CFString, refcon)
        AXObserverAddNotification(
            newObserver, element, kAXFocusedWindowChangedNotification as CFString, refcon)
        CFRunLoopAddSource(
            CFRunLoopGetMain(), AXObserverGetRunLoopSource(newObserver), .defaultMode)

        observer = newObserver
        appElement = element
        evaluateCurrentFocus()
    }

    func detach() {
        if let observer {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        appElement = nil
    }

    private func evaluateCurrentFocus() {
        guard let appElement else { return }
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            appElement, kAXFocusedUIElementAttribute as CFString, &value)
        guard result == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            deliver(FocusInfo(isTextInput: false, role: nil))
            return
        }
        reportFocus(of: value as! AXUIElement)
    }

    private func reportFocus(of element: AXUIElement) {
        var roleValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue)
        let role = roleValue as? String
        let isTextInput = role.map { Self.textRoles.contains($0) } ?? false
        deliver(FocusInfo(isTextInput: isTextInput, role: role))
    }

    private func deliver(_ info: FocusInfo) {
        DispatchQueue.main.async { [weak self] in
            self?.onFocusChange?(info)
        }
    }
}
