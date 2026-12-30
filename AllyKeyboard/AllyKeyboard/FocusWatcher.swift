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
struct FocusInfo: Equatable {
    var isTextInput: Bool
    var role: String?
    var subrole: String?
}

final class FocusWatcher {
    var onFocusChange: ((FocusInfo) -> Void)?

    private var observer: AXObserver?
    private var appElement: AXUIElement?
    private var observedPID: pid_t?
    /// What was last handed to `onFocusChange` for the current app, so the
    /// polling and repeated notifications below only report real changes.
    private var lastDelivered: FocusInfo?
    private var recheckWork: DispatchWorkItem?

    /// Roles that take text directly.
    private static let textRoles: Set<String> = [
        kAXTextFieldRole,
        kAXTextAreaRole,
        kAXComboBoxRole,
        "AXSearchField",
    ]

    /// Roles that are surely not text containers: once the walk up the parent
    /// chain reaches one, there is nothing more to find.
    private static let terminalRoles: Set<String> = [
        kAXApplicationRole, kAXWindowRole, kAXSheetRole, kAXDrawerRole,
        kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXMenuButtonRole,
        kAXMenuItemRole, kAXPopUpButtonRole, kAXSliderRole, kAXScrollBarRole,
        kAXStaticTextRole, kAXImageRole, "AXLink",
    ]

    /// How far to climb the parent chain for a text control that is wrapped in
    /// groups (some web views and custom controls report the wrapper as the
    /// focused element).
    private static let maxAncestorDepth = 6

    /// How long to wait for a focus change to settle before looking again: a
    /// new sheet or window reports focus in a few steps, and the first report
    /// often still names the old element (or the window that is opening).
    private static let recheckDelay: TimeInterval = 0.18

    /// Re-attaches the AX observer to the given application. Call whenever
    /// the frontmost app changes.
    func attach(to app: NSRunningApplication?) {
        let pid = app?.processIdentifier
        if let pid, pid == observedPID, observer != nil {
            // Same app: keep the live observer, but make sure the focus is
            // still what was last reported — a dialog may have opened.
            evaluateCurrentFocus(force: false)
            return
        }
        detach()
        guard let pid = app?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier else { return }
        guard AXIsProcessTrusted() else { return }
        observedPID = pid

        let element = AXUIElementCreateApplication(pid)
        // A busy app must not hold the keyboard's main thread for the default
        // six seconds on every Accessibility call.
        AXUIElementSetMessagingTimeout(element, 0.35)
        appElement = element

        var newObserver: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let watcher = Unmanaged<FocusWatcher>.fromOpaque(refcon).takeUnretainedValue()
            // The notification's element is not trusted: for a window change
            // it is the window, for a sheet the sheet — the focused element
            // has to be looked up again. Look twice: now, and again after the
            // new window or sheet has settled.
            watcher.evaluateCurrentFocus(force: false)
            watcher.scheduleRecheck()
        }
        if AXObserverCreate(pid, callback, &newObserver) == .success, let newObserver {
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            for notification in [
                kAXFocusedUIElementChangedNotification,
                kAXFocusedWindowChangedNotification,
                kAXMainWindowChangedNotification,
                kAXWindowCreatedNotification,
                kAXApplicationActivatedNotification,
            ] {
                _ = AXObserverAddNotification(newObserver, element, notification as CFString, refcon)
            }
            CFRunLoopAddSource(
                CFRunLoopGetMain(), AXObserverGetRunLoopSource(newObserver), .defaultMode)
            observer = newObserver
        }
        evaluateCurrentFocus(force: false)
        scheduleRecheck()
    }

    func detach() {
        recheckWork?.cancel()
        recheckWork = nil
        if let observer {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        appElement = nil
        observedPID = nil
        lastDelivered = nil
    }

    /// Cheap periodic check, called a couple of times a second while the
    /// tablet-style auto-show is on. Catches what notifications miss: dialogs
    /// and panels that never post a focus change (remote open/save panels,
    /// SecurityAgent password sheets), apps whose observer cannot be created,
    /// focus that lands while the app is busy, and trust granted after launch.
    func poll() {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        if front.processIdentifier != observedPID || observer == nil {
            attach(to: front)
            return
        }
        evaluateCurrentFocus(force: false)
    }

    /// Re-check the focused element a moment later: opening a sheet or
    /// switching windows reports the change before the new focus is in place.
    private func scheduleRecheck() {
        recheckWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.evaluateCurrentFocus(force: false)
        }
        recheckWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.recheckDelay, execute: work)
    }

    private func evaluateCurrentFocus(force: Bool) {
        guard let appElement else { return }
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            appElement, kAXFocusedUIElementAttribute as CFString, &value)
        guard result == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            deliver(FocusInfo(isTextInput: false, role: nil, subrole: nil), force: force)
            return
        }
        reportFocus(of: value as! AXUIElement, force: force)
    }

    private func reportFocus(of element: AXUIElement, force: Bool) {
        deliver(Self.describe(element), force: force)
    }

    /// Reads what the element is without relying only on its own role: the
    /// focused element can be a wrapper group around the real text control,
    /// so climb a few ancestors, and treat an element that exposes a settable
    /// value plus a text selection as editable even when its role is a plain
    /// group (web contenteditable editors report that way).
    private static func describe(_ element: AXUIElement) -> FocusInfo {
        var current: AXUIElement? = element
        var depth = 0
        var role: String?
        var subrole: String?

        while let el = current, depth <= maxAncestorDepth {
            AXUIElementSetMessagingTimeout(el, 0.25)
            let r = stringAttribute(el, kAXRoleAttribute)
            let sr = stringAttribute(el, kAXSubroleAttribute)
            if depth == 0 { role = r; subrole = sr }

            guard let r else { break }
            if textRoles.contains(r) || sr == kAXSecureTextFieldSubrole as String {
                return FocusInfo(isTextInput: true, role: role, subrole: subrole)
            }
            if terminalRoles.contains(r) { break }
            if depth == 0, isEditableTextElement(el) {
                return FocusInfo(isTextInput: true, role: role, subrole: subrole)
            }
            guard let parent = elementAttribute(el, kAXParentAttribute) else { break }
            current = parent
            depth += 1
        }
        return FocusInfo(isTextInput: false, role: role, subrole: subrole)
    }

    /// A control that holds editable text: its value can be written and it
    /// has a selection range. (Buttons, sliders and web page text have neither
    /// both, so they stay non-text.)
    private static func isEditableTextElement(_ el: AXUIElement) -> Bool {
        var settable = DarwinBoolean(false)
        let valueSettable = AXUIElementIsAttributeSettable(
            el, kAXValueAttribute as CFString, &settable) == .success && settable.boolValue
        guard valueSettable else { return false }
        var range: CFTypeRef?
        return AXUIElementCopyAttributeValue(
            el, kAXSelectedTextRangeAttribute as CFString, &range) == .success && range != nil
    }

    private static func stringAttribute(_ el: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private static func elementAttribute(_ el: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func deliver(_ info: FocusInfo, force: Bool) {
        if !force, let lastDelivered, lastDelivered == info { return }
        lastDelivered = info
        DispatchQueue.main.async { [weak self] in
            self?.onFocusChange?(info)
        }
    }
}
