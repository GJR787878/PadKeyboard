//
//  ViewController.swift
//  PadKeyboard
//

import Cocoa
import ApplicationServices
import PadKeyboardCore

extension NSColor {
    /// The appearance every colour in this keyboard is resolved in.
    ///
    /// Dark is a requirement here, not a preference: the keyboard is read at a
    /// glance while being aimed at with a head tracker, and it must not change
    /// under the user because the rest of the desktop did.
    static let keyboardAppearance = NSAppearance(named: .darkAqua) ?? NSAppearance.currentDrawing()

    /// Resolve to a `CGColor` in that appearance, never in the view's.
    ///
    /// This used to resolve against `view.effectiveAppearance`, on the reasoning
    /// that it would stay correct even if the app stopped forcing dark. Measured
    /// 2026-10-09: launched while the desktop was light, the window frame and the
    /// bars came up light anyway, and switching the desktop back to dark did not
    /// repair them — a `CGColor` in a layer never re-resolves. Asking for the dark
    /// variant outright removes both failures, because nothing is left to depend on.
    var darkCGColor: CGColor {
        var resolved = cgColor
        NSColor.keyboardAppearance.performAsCurrentDrawingAppearance { resolved = self.cgColor }
        return resolved
    }

    /// The same, as an `NSColor`, for the places AppKit resolves on our behalf.
    /// `NSWindow.backgroundColor` keeps the dynamic colour and resolves it when it
    /// draws, so it has to be handed one that is already decided.
    var darkResolved: NSColor {
        var out = self
        NSColor.keyboardAppearance.performAsCurrentDrawingAppearance {
            out = usingColorSpace(.sRGB) ?? self
        }
        return out
    }
}

// MARK: - CustomStatusBar

/// The keyboard's root view.
///
/// **The pointer over it is whatever the application underneath asked for**,
/// and there is nothing to be done about that: macOS draws the cursor of the
/// active application and of no other, and this one is a non-activating panel
/// so that a key press does not take focus from the document. Every way of
/// setting the cursor from an inactive application was measured and found inert
/// on 2026-09-27 — `NSCursor.set`, cursor rects, `cursorUpdate:`, and the
/// private `SLSSetSystemDefinedCursor`, which reports success and changes
/// nothing. Taking the front genuinely does work and shipped for a week; it was
/// removed on 2026-10-03 because the price was documents losing their focused
/// field while the pointer rested on the keys. `PLAN.md` has the whole account,
/// so that it is not attempted a third time.
/// An NSButton that shows a pointing-hand cursor on hover.
final class PointerButton: NSButton {
    private var tracking: NSTrackingArea?
    override init(frame frameRect: NSRect) { super.init(frame: frameRect) }
    required init?(coder: NSCoder) { super.init(coder: coder) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking = tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) { if !KeyButton.isDraggingWindow { NSCursor.pointingHand.set() } }
    override func mouseExited (with event: NSEvent) { if !KeyButton.isDraggingWindow { NSCursor.arrow.set() } }
}

final class CustomStatusBar: NSView {

    enum Tool: String, CaseIterable {
        case settings, keyboard, emoji, appSwitcher, clipboard

        var symbol: String {
            switch self {
            case .settings:    return "gearshape.fill"
            case .keyboard:    return "keyboard"
            case .emoji:       return "face.smiling"
            case .appSwitcher: return "square.grid.2x2"
            case .clipboard:   return "doc.on.clipboard"
            }
        }
        var label: String {
            switch self {
            case .settings:    return "设置"
            case .keyboard:    return "键盘"
            case .emoji:       return "表情"
            case .appSwitcher: return "应用切换"
            case .clipboard:   return "剪贴板"
            }
        }
    }

    private var toolButtons: [Tool: PointerButton] = [:]
    private var toolOrder: [Tool] = []
    private let minimizeBtn = PointerButton()
    private let permissionBtn = PointerButton()
    /// Keyboard zoom relative to 100% — set by the owner whenever the keyboard
    /// is resized. Everything inside the bar (chips, glyphs, gaps) is sized at
    /// its 100% value × zoom, so the toolbar scales with the keys instead of
    /// staying full-size over a shrunk keyboard.
    var zoom: CGFloat = 1 {
        didSet { if zoom != oldValue { applyZoom() } }
    }

    var onOpenSettings: (() -> Void)?
    var onOpenKeyboardMenu: (() -> Void)?
    var onOpenEmoji: (() -> Void)?
    var onOpenAppSwitcher: (() -> Void)?
    var onOpenClipboard: (() -> Void)?
    /// Called with the tool ids in their new order after the user finishes
    /// reordering by long-press + drag.
    var onReorder: (([String]) -> Void)?

    private var isJiggling = false
    private var longPressTimer: Timer?
    private var reorderDraggingTool: Tool?

    private var permissionTimer: Timer?
    private var selectedChineseLayoutID: UUID = KeyboardLayout.nineKeyID

    override init(frame: NSRect) { super.init(frame: frame); setup() }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }
    deinit { permissionTimer?.invalidate() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { permissionTimer?.invalidate(); permissionTimer = nil }
    }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = AppConfig.Colors.statusBarBg.darkCGColor
        for tool in Tool.allCases { setupToolButton(tool) }
        toolOrder = Self.order(from: Settings.defaultToolOrder)
        setupMinimizeButton()
        setupPermissionButton()

        let recognizer = DirectTouchRecognizer(target: nil, action: nil)
        recognizer.onTouches = { [weak self] event in self?.handleTouch(event) }
        addGestureRecognizer(recognizer)

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refreshPermission() }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
        refreshPermission()
    }

    override func layout() {
        super.layout()
        // Every chip — tools, minimise and the permission alert — is the same
        // square, centred vertically, so no icon looks bigger than its peers.
        // The whole bar shrinks and grows with the keyboard (`zoom`): the chips,
        // the gaps between them and the side margins all scale together, so a
        // small keyboard does not keep a full-size toolbar floating over it.
        let z = zoom
        let baseSide = min(28, max(14, bounds.height / z - 8))
        let side = baseSide * z
        let radius = min(13, baseSide / 2) * z
        let y = (bounds.height - side) / 2
        let gap: CGFloat = 4 * z
        let edge: CGFloat = 10 * z
        var x = edge
        for tool in toolOrder {
            guard let button = toolButtons[tool] else { continue }
            button.frame = NSRect(x: x, y: y, width: side, height: side)
            button.layer?.cornerRadius = radius
            x += side + gap
        }
        minimizeBtn.frame = NSRect(x: bounds.width - edge - side, y: y, width: side, height: side)
        minimizeBtn.layer?.cornerRadius = radius
        permissionBtn.frame = NSRect(x: minimizeBtn.frame.minX - gap - side, y: y, width: side, height: side)
        permissionBtn.layer?.cornerRadius = radius
    }

    private func setupToolButton(_ tool: Tool) {
        let button = PointerButton()
        button.isBordered = false
        button.imagePosition = .imageOnly
        if let image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.label) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 15.5, weight: .medium)
            button.image = image.withSymbolConfiguration(cfg)
        }
        button.contentTintColor = AppConfig.Colors.barIconTint
        button.target = self
        button.action = #selector(toolTapped(_:))
        button.toolTip = tool.label
        button.setAccessibilityLabel(tool.label)
        button.wantsLayer = true
        button.layer?.cornerRadius = 13
        button.layer?.masksToBounds = true
        button.layer?.backgroundColor = AppConfig.Colors.layoutChipBg.darkCGColor
        addSubview(button)
        toolButtons[tool] = button
    }

    /// Light the tool whose full-area panel is open.
    func setActiveTool(_ tool: Tool?) {
        for (kind, button) in toolButtons {
            let on = kind == tool
            button.layer?.backgroundColor = on
                ? NSColor.systemBlue.withAlphaComponent(0.78).cgColor
                : AppConfig.Colors.layoutChipBg.darkCGColor
            button.contentTintColor = on ? .white : AppConfig.Colors.barIconTint
        }
    }

    func setChineseLayout(_ id: UUID) {
        selectedChineseLayoutID = id
        let name = id == KeyboardLayout.pinyin26ID ? "全键盘拼音" : "九宫格拼音"
        guard let button = toolButtons[.keyboard] else { return }
        button.toolTip = "键盘（当前：\(name)）"
        button.setAccessibilityLabel(button.toolTip)
    }

    /// Adopt the persisted icon order (string ids), folding in any tool that a
    /// newer build added after the saved order was written.
    func setToolOrder(_ strings: [String]) {
        let order = Self.order(from: strings)
        if order != toolOrder {
            toolOrder = order
            needsLayout = true
        }
    }

    /// Re-size every glyph to the current zoom (the chips' frames follow in
    /// `layout()`), so the icons shrink and grow with the bar they sit in.
    private func applyZoom() {
        let toolCfg = NSImage.SymbolConfiguration(pointSize: 15.5 * zoom, weight: .medium)
        for tool in Tool.allCases {
            guard let button = toolButtons[tool],
                  let image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.label) else { continue }
            button.image = image.withSymbolConfiguration(toolCfg)
        }
        if let image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "隐藏键盘") {
            minimizeBtn.image = image.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 15 * zoom, weight: .semibold))
        }
        if let image = NSImage(systemSymbolName: "exclamationmark.triangle.fill",
                               accessibilityDescription: "需开启辅助功能") {
            permissionBtn.image = image.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 12 * zoom, weight: .semibold))
        }
        needsLayout = true
    }

    @objc private func toolTapped(_ sender: NSButton) {
        guard let tool = toolButtons.first(where: { $0.value === sender })?.key else { return }
        switch tool {
        case .settings:    onOpenSettings?()
        case .keyboard:    onOpenKeyboardMenu?()
        case .emoji:       onOpenEmoji?()
        case .appSwitcher: onOpenAppSwitcher?()
        case .clipboard:   onOpenClipboard?()
        }
    }

    private static func order(from strings: [String]) -> [Tool] {
        var order: [Tool] = []
        for string in strings {
            if let tool = Tool(rawValue: string), !order.contains(tool) { order.append(tool) }
        }
        for tool in Tool.allCases where !order.contains(tool) { order.append(tool) }
        return order
    }

    private func setupMinimizeButton() {
        minimizeBtn.isBordered             = false
        minimizeBtn.imagePosition          = .imageOnly
        minimizeBtn.wantsLayer             = true
        minimizeBtn.layer?.cornerRadius    = 13
        minimizeBtn.layer?.backgroundColor = AppConfig.Colors.layoutChipBg.darkCGColor
        minimizeBtn.layer?.masksToBounds   = true
        minimizeBtn.title = ""
        if let image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "隐藏键盘") {
            minimizeBtn.image = image.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        }
        minimizeBtn.contentTintColor = AppConfig.Colors.barIconTint
        minimizeBtn.toolTip = "隐藏键盘"
        minimizeBtn.setAccessibilityLabel("隐藏键盘")
        minimizeBtn.target = self
        minimizeBtn.action = #selector(minimizeTapped)
        addSubview(minimizeBtn)
    }

    @objc private func minimizeTapped() { (NSApp.delegate as? AppDelegate)?.hideKeyboard() }

    private func setupPermissionButton() {
        permissionBtn.isBordered             = false
        permissionBtn.wantsLayer             = true
        permissionBtn.layer?.cornerRadius    = 12
        permissionBtn.layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.88).cgColor
        permissionBtn.layer?.masksToBounds   = true
        permissionBtn.isBordered = false
        permissionBtn.imagePosition = .imageOnly
        permissionBtn.title = ""
        if let image = NSImage(systemSymbolName: "exclamationmark.triangle.fill",
                               accessibilityDescription: "需开启辅助功能") {
            permissionBtn.image = image.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        }
        permissionBtn.contentTintColor = .white
        permissionBtn.setAccessibilityLabel("需开启辅助功能")
        permissionBtn.target = self
        permissionBtn.action = #selector(permissionTapped)
        permissionBtn.toolTip = "点这里去「系统设置 → 隐私与安全性 → 辅助功能」打开 PadKeyboard 的开关"
        addSubview(permissionBtn)
    }

    private func refreshPermission() {
        let trusted = AXIsProcessTrusted()
        permissionBtn.isHidden = trusted
        for (tool, button) in toolButtons where tool != .settings {
            button.isHidden = !trusted
        }
    }

    @objc private func permissionTapped() {
        KeySender.openAccessibilitySettings()
    }

    // MARK: Drag / tap handling for the whole bar

    private var pressedControl: NSButton?
    private var mouseIsDown = false
    private var mouseDidDrag = false
    private var dragStartScreen: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    /// Finger slop before pressing the bar turns into a window drag; follows the
    /// keyboard zoom like the keys' threshold does.
    private var dragThreshold: CGFloat { max(4, 8 * zoom) }
    /// A press shorter than this that ends within `tapSlop` is still a tap.
    private let tapMaxDuration: TimeInterval = 0.35
    private var tapSlop: CGFloat { dragThreshold * 1.6 }
    private var downTime: TimeInterval = 0
    private var touchLastScreen: NSPoint = .zero

    private var trackedTouch: Any?
    private var touchDidDrag = false
    private var touchStartScreen: NSPoint = .zero
    private var touchStartOrigin: NSPoint = .zero
    private var touchPressedControl: NSButton?

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// Claim the bar — buttons included — so a press can turn into a window
    /// drag once it moves past the threshold. A click still presses the
    /// control underneath the press point.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return bounds.contains(point) ? self : nil }
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    private func control(at point: NSPoint) -> NSButton? {
        guard bounds.contains(point) else { return nil }
        for sibling in subviews.reversed() where !sibling.isHidden && sibling.alphaValue > 0.01 {
            if let hit = sibling.hitTest(point), let control = hit as? NSButton, control.isEnabled {
                return control
            }
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        mouseIsDown = true
        mouseDidDrag = false
        dragStartScreen = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
        downTime = ProcessInfo.processInfo.systemUptime
        let point = convert(event.locationInWindow, from: nil)
        pressedControl = control(at: point)
        pressedControl?.highlight(true)
        if isJiggling {
            reorderDraggingTool = tool(at: point)
        } else if let tool = tool(at: point) {
            startLongPress(for: tool)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard mouseIsDown, let window else { return }
        let point = convert(event.locationInWindow, from: nil)
        if isJiggling {
            if let tool = reorderDraggingTool { dragReorder(tool, toX: point.x) }
            return
        }
        let now = NSEvent.mouseLocation
        let dx = now.x - dragStartScreen.x
        let dy = now.y - dragStartScreen.y
        if !mouseDidDrag, abs(dx) > dragThreshold || abs(dy) > dragThreshold {
            mouseDidDrag = true
            cancelLongPress()
            pressedControl?.highlight(false)
            KeyButton.isDraggingWindow = true
            NSCursor.closedHand.set()
        }
        if mouseDidDrag {
            window.setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseIsDown else { return }
        mouseIsDown = false
        cancelLongPress()
        let control = pressedControl
        pressedControl = nil
        control?.highlight(false)
        if isJiggling {
            reorderDraggingTool = nil
            return
        }
        if mouseDidDrag {
            mouseDidDrag = false
            KeyButton.isDraggingWindow = false
            if isJitterTap(from: dragStartScreen, to: NSEvent.mouseLocation) {
                // Quick tap with a slight wobble: restore the bar and click the icon.
                if let window { window.setFrameOrigin(dragStartOrigin) }
                NSCursor.arrow.set()
                control?.performClick(nil)
                return
            }
            KeyButton.lastWindowDragEnd = Date()
            NSCursor.arrow.set()
        } else {
            control?.performClick(nil)
        }
    }

    /// A press that crossed the drag threshold but was short and ended close to
    /// where it began is still a tap.
    private func isJitterTap(from start: NSPoint, to end: NSPoint) -> Bool {
        let duration = ProcessInfo.processInfo.systemUptime - downTime
        let dx = end.x - start.x
        let dy = end.y - start.y
        return duration < tapMaxDuration && max(abs(dx), abs(dy)) <= tapSlop
    }

    private func tool(at point: NSPoint) -> Tool? {
        guard let control = control(at: point) else { return nil }
        return toolButtons.first(where: { $0.value === control })?.key
    }

    private func isTracked(_ touch: NSTouch) -> Bool {
        guard let trackedTouch else { return false }
        return (trackedTouch as AnyObject).isEqual(touch.identity as AnyObject)
    }

    private func localPoint(for touch: NSTouch) -> NSPoint {
        let screen = touchScreenPoint(touch, in: self)
        guard let window else { return .zero }
        return convert(window.convertPoint(fromScreen: screen), from: nil)
    }

    private func handleTouch(_ event: NSEvent) {
        if trackedTouch != nil {
            let ended = event.touches(matching: .ended, in: nil)
            let cancelled = event.touches(matching: .cancelled, in: nil)
            if ended.union(cancelled).contains(where: isTracked) {
                finishTouch(cancelled: cancelled.contains(where: isTracked))
            } else if let touch = event.touches(matching: [.moved, .stationary], in: nil).first(where: isTracked) {
                moveTouch(touch)
            }
            return
        }
        if let touch = event.touches(matching: .began, in: nil).first {
            trackedTouch = touch.identity
            touchDidDrag = false
            touchStartScreen = touchScreenPoint(touch, in: self)
            touchLastScreen = touchStartScreen
            downTime = ProcessInfo.processInfo.systemUptime
            touchStartOrigin = window?.frame.origin ?? .zero
            let point = localPoint(for: touch)
            touchPressedControl = control(at: point)
            touchPressedControl?.highlight(true)
            if isJiggling {
                reorderDraggingTool = tool(at: point)
            } else if let tool = tool(at: point) {
                startLongPress(for: tool)
            }
        }
    }

    private func moveTouch(_ touch: NSTouch) {
        guard let window else { return }
        let point = localPoint(for: touch)
        if isJiggling {
            if let tool = reorderDraggingTool { dragReorder(tool, toX: point.x) }
            return
        }
        let now = touchScreenPoint(touch, in: self)
        touchLastScreen = now
        let dx = now.x - touchStartScreen.x
        let dy = now.y - touchStartScreen.y
        if !touchDidDrag, abs(dx) > dragThreshold || abs(dy) > dragThreshold {
            touchDidDrag = true
            cancelLongPress()
            touchPressedControl?.highlight(false)
            KeyButton.isDraggingWindow = true
            NSCursor.closedHand.set()
        }
        if touchDidDrag {
            window.setFrameOrigin(NSPoint(x: touchStartOrigin.x + dx, y: touchStartOrigin.y + dy))
        }
    }

    private func finishTouch(cancelled: Bool) {
        let wasDrag = touchDidDrag
        let control = touchPressedControl
        trackedTouch = nil
        touchDidDrag = false
        touchPressedControl = nil
        cancelLongPress()
        control?.highlight(false)
        if isJiggling {
            reorderDraggingTool = nil
            return
        }
        if wasDrag {
            KeyButton.isDraggingWindow = false
            if !cancelled, isJitterTap(from: touchStartScreen, to: touchLastScreen) {
                // Quick tap with a slight wobble: restore the bar and click the icon.
                if let window { window.setFrameOrigin(touchStartOrigin) }
                NSCursor.arrow.set()
                control?.performClick(nil)
                return
            }
            KeyButton.lastWindowDragEnd = Date()
            NSCursor.arrow.set()
        } else if !cancelled {
            control?.performClick(nil)
        }
    }

    // MARK: - Long-press reorder ("jiggle" mode)

    private func startLongPress(for tool: Tool) {
        cancelLongPress()
        // `.common`, not `scheduledTimer`: a touch gesture keeps the main run
        // loop in its tracking mode, where a default-mode timer never fires —
        // the hold then only worked with a mouse.
        let timer = Timer(timeInterval: 0.55, repeats: false) { [weak self] _ in
            guard let self else { return }
            guard self.mouseIsDown || self.trackedTouch != nil else { return }
            guard !self.mouseDidDrag, !self.touchDidDrag else { return }
            self.enterJiggleMode()
        }
        RunLoop.main.add(timer, forMode: .common)
        longPressTimer = timer
    }

    private func cancelLongPress() {
        longPressTimer?.invalidate()
        longPressTimer = nil
    }

    private func enterJiggleMode() {
        guard !isJiggling else { return }
        isJiggling = true
        pressedControl?.highlight(false)
        touchPressedControl?.highlight(false)
        startWobble()
    }

    /// Leave reorder mode, keeping whatever order was arranged. Called by the
    /// owner when the user taps anywhere in the keyboard's input area.
    func stopJiggle() {
        guard isJiggling else { return }
        isJiggling = false
        cancelLongPress()
        reorderDraggingTool = nil
        stopWobble()
        needsLayout = true
        onReorder?(toolOrder.map(\.rawValue))
    }

    private func dragReorder(_ tool: Tool, toX x: CGFloat) {
        var order = toolOrder
        guard let current = order.firstIndex(of: tool) else { return }
        var target = 0
        for other in order where other != tool {
            if let button = toolButtons[other], x > button.frame.midX { target += 1 }
        }
        target = min(max(0, target), order.count - 1)
        guard target != current else { return }
        order.remove(at: current)
        order.insert(tool, at: target)
        toolOrder = order
        layout()
        if let button = toolButtons[tool] {
            button.frame.origin.x = x - button.frame.width / 2
        }
    }

    private func startWobble() {
        for tool in toolOrder {
            guard let button = toolButtons[tool] else { continue }
            let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
            anim.values = [0, -2, 2, -1.5, 1.5, 0]
            anim.keyTimes = [0, 0.2, 0.4, 0.6, 0.8, 1]
            anim.duration = 0.5
            anim.repeatCount = .infinity
            anim.isRemovedOnCompletion = false
            button.layer?.add(anim, forKey: "wobble")
        }
    }

    private func stopWobble() {
        for tool in toolOrder {
            toolButtons[tool]?.layer?.removeAnimation(forKey: "wobble")
        }
    }
}

// MARK: - DragHandle

private class DragHandle: NSView {

    private var touchDragger: TouchWindowDragger?
    /// Keyboard zoom relative to 100%: the three grip dots scale with the bar.
    var zoom: CGFloat = 1 {
        didSet { if zoom != oldValue { needsDisplay = true } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = AppConfig.Colors.dragBarBg.darkCGColor
        touchDragger = TouchWindowDragger(view: self)
        touchDragger?.install()
    }

    override func draw(_ dirtyRect: NSRect) {
        let dotDiameter: CGFloat = 6 * zoom
        let dotGap:      CGFloat = 8 * zoom
        let totalWidth = 3 * dotDiameter + 2 * dotGap
        var x = (bounds.width - totalWidth) / 2
        let y = (bounds.height - dotDiameter) / 2

        AppConfig.Colors.dragDots.setFill()
        for _ in 0..<3 {
            NSBezierPath(ovalIn: NSRect(x: x, y: y, width: dotDiameter, height: dotDiameter)).fill()
            x += dotDiameter + dotGap
        }
    }

    private var dragStart: NSPoint = .zero
    private var winOrigin: NSPoint = .zero
    override func mouseDown(with event: NSEvent) {
        dragStart = NSEvent.mouseLocation
        winOrigin = window?.frame.origin ?? .zero
    }
    override func mouseDragged(with event: NSEvent) {
        guard let window = window else { return }
        KeyButton.isDraggingWindow = true
        let now = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x: winOrigin.x + now.x - dragStart.x, y: winOrigin.y + now.y - dragStart.y))
        NSCursor.closedHand.set()
    }
    override func mouseUp(with event: NSEvent) { KeyButton.isDraggingWindow = false; NSCursor.arrow.set() }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = (NSApp.delegate as? AppDelegate)?.makeContextMenu() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    override var mouseDownCanMoveWindow: Bool { false }
}

// MARK: - KeyButton

/// Custom keyboard key with dark styling, hover highlight, and red press feedback.
final class KeyButton: NSButton {

    private var isHovered = false
    var isActive = false { didSet { updateBackground() } }
    /// Colour while active; nil keeps the shared key-active red. Shift uses
    /// this to stay green while Caps Lock is on.
    var activeColorOverride: NSColor? { didSet { updateBackground() } }
    /// Chosen with the arrow keys (a suggestion row): lit as under the pointer.
    var isPicked = false { didSet { updateBackground() } }
    /// Overrides the resting background (e.g. suggestion rows blend into the keyboard bg).
    var normalColorOverride: NSColor? { didSet { updateBackground() } }
    /// Told when the pointer comes onto the key (true) and leaves it (false) —
    /// for a face drawn as an attributed title, which the glyph dimming does not
    /// reach: the balloon's rows brighten their text this way.
    var onHoverChange: ((Bool) -> Void)?

    /// Secondary symbol drawn in the top-right corner of the key (e.g. shifted character).
    var secondaryText: String? { didSet { needsDisplay = true; updateGlyphOffset() } }
    var secondaryFontSize: CGFloat = 8 { didSet { updateGlyphOffset() } }
    /// Character to send when Shift is active (overrides uppercased keyID for punctuation)
    var shiftedChar: String?
    /// When set, the key always types this literal string, regardless of the active layout.
    var literalChar: String?
    /// A Show Phrases key's own list; nil shows the list kept in Settings.
    var phrases: [String]?
    /// A key with a second icon: both faces, and where on the keyboard it is,
    /// so the face it shows outlasts the keyboard being built again.
    var faces: (first: (NSView, CGFloat), second: (NSView, CGFloat))?
    var place = ""

    /// The text glyph, when the glyph is text — see `setKeyText`.
    private(set) var glyphLabel: NSTextField?

    /// A dimmed glyph (text/icon) hosted in a subview so its brightness can animate.
    private var glyphView: NSView?
    private var restGlyphAlpha: CGFloat = 1.0
    private var isPressed = false

    /// When true, dragging the key (beyond a small threshold) moves the keyboard window
    /// instead of typing; a plain click still types. Set for main keyboard keys only.
    var movesWindowOnDrag = false
    private var dragStartScreen: NSPoint = .zero
    private var windowOriginAtDown: NSPoint = .zero
    private var didDrag = false
    /// Finger slop before a press turns into a window drag. The owner sets it
    /// from the keyboard zoom (`max(4, 8 * zoom)`), so bigger keys get a
    /// proportionally bigger slop instead of a fixed 4 pt.
    var dragThreshold: CGFloat = 8
    /// A press shorter than this that ends within `tapSlop` of where it began
    /// is still a tap — fast typing wobbles the finger a few points and used
    /// to nudge the window and swallow the key (issue #1).
    private let tapMaxDuration: TimeInterval = 0.35
    private var tapSlop: CGFloat { dragThreshold * 1.6 }
    private var downTime: TimeInterval = 0
    private var touchLastScreen: NSPoint = .zero
    /// When a key-drag last moved the window. A head tracker ends a drag-select with a
    /// synthetic click at the release point — this lets `keyPressed` ignore that stray click.
    static var lastWindowDragEnd: Date = .distantPast
    /// True while the window is being dragged (by a key or a panel) — hover handlers
    /// must not reset the cursor so the "grabbing" cursor holds.
    static var isDraggingWindow = false

    // MARK: Direct touch (tablet touchscreen)

    /// The finger this key is following, between touch-down and touch-up.
    private var trackedTouch: Any?
    private var touchStartScreen: NSPoint = .zero
    private var touchOrigin: NSPoint = .zero
    private var touchDidDrag = false

    // MARK: Hold, then slide up on Backspace — clear the whole field

    /// How long Backspace has to be held before the clear gesture arms.
    private static let clearHoldDelay: TimeInterval = 0.45
    /// Called when the hold + slide-up fires; the owner empties the input field.
    var onClearAll: (() -> Void)?
    /// Up-slide distance (screen points) that fires the clear; set from the zoom.
    var clearSlideDistance: CGFloat = 72
    private var isBackspaceKey: Bool { identifier?.rawValue == "Backspace" }
    private var downOnKey = false
    private var clearHoldTimer: Timer?
    private var clearReady = false
    private var clearTriggered = false

    override init(frame: NSRect) { super.init(frame: frame); configure() }
    required init?(coder: NSCoder) { super.init(coder: coder); configure() }

    private var overlayLabel: NSTextField?

    /// Show `text` in place of the key's own face — the F-key a top-row key
    /// is while fn is held — or, with nil, the face again.
    func showOverlay(_ text: String?, fontSize: CGFloat) {
        overlayLabel?.removeFromSuperview()
        overlayLabel = nil
        glyphView?.isHidden = text != nil
        guard let text else { return }
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: fontSize, weight: .regular)
        label.textColor = AppConfig.Colors.keyText
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo: centerXAnchor),
                                     label.centerYAnchor.constraint(equalTo: centerYAnchor)])
        overlayLabel = label
    }

    /// Host a glyph that rests dimmed and brightens to full on hover/press.
    func installGlyph(_ view: NSView, restAlpha: CGFloat) {
        title = ""            // hide the button's own default title/image behind the glyph
        image = nil
        glyphView?.removeFromSuperview()
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        let cx = view.centerXAnchor.constraint(equalTo: centerXAnchor)
        let cy = view.centerYAnchor.constraint(equalTo: centerYAnchor)
        NSLayoutConstraint.activate([cx, cy])
        glyphCenterX = cx
        glyphCenterY = cy
        glyphView = view
        glyphLabel = view as? NSTextField
        restGlyphAlpha = restAlpha
        updateGlyphAlpha(animated: false)
        updateGlyphOffset()
    }

    private var glyphCenterX: NSLayoutConstraint?
    private var glyphCenterY: NSLayoutConstraint?

    /// While the small symbol sits in the top-right corner, the main glyph steps
    /// down and to the left so the two do not touch; with no corner symbol (or
    /// with Shift held, when the symbol has become the face) it stays centred.
    private func updateGlyphOffset() {
        let shift: CGFloat = secondaryText == nil ? 0 : (secondaryFontSize * 0.3).rounded()
        glyphCenterX?.constant = -shift
        glyphCenterY?.constant = shift
    }

    /// Set the key's text wherever it actually lives.
    ///
    /// A key's text is a label hosted in a subview, not the button's own title,
    /// so that its brightness can be animated. Relabelling for a new keyboard
    /// layout therefore has to go through here, or it would set a title nobody
    /// draws.
    func setKeyText(_ text: String) {
        if let glyphLabel {
            glyphLabel.stringValue = text
        } else {
            title = text
        }
    }

    /// How bright the key rests. Hover and press still take it to full.
    func setRestAlpha(_ alpha: CGFloat) {
        guard restGlyphAlpha != alpha else { return }
        restGlyphAlpha = alpha
        updateGlyphAlpha(animated: false)
    }

    private func updateGlyphAlpha(animated: Bool) {
        guard let glyphView = glyphView else { return }
        let target: CGFloat = (isHovered || isPressed) ? 1.0 : restGlyphAlpha
        if animated {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.15; glyphView.animator().alphaValue = target }
        } else {
            glyphView.alphaValue = target
        }
    }

    // Keep the whole key clickable; the glyph subview is decorative.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) != nil ? self : nil
    }


    private func configure() {
        wantsLayer = true
        layer?.cornerRadius = AppConfig.Layout.keyCornerRadius
        layer?.masksToBounds = true
        isBordered = false
        contentTintColor = AppConfig.Colors.keyText
        updateBackground()
        let recognizer = DirectTouchRecognizer(target: nil, action: nil)
        recognizer.onTouches = { [weak self] event in self?.handleTouch(event) }
        addGestureRecognizer(recognizer)
    }

    /// A finger on the touchscreen behaves like the mouse: it lights the key,
    /// a plain tap presses it, and dragging it moves the keyboard when the
    /// key does that with the pointer.
    private func isTracked(_ touch: NSTouch) -> Bool {
        guard let tracked = trackedTouch else { return false }
        return (tracked as AnyObject).isEqual(touch.identity as AnyObject)
    }

    private func handleTouch(_ event: NSEvent) {
        if trackedTouch != nil {
            let ended = event.touches(matching: .ended, in: nil)
            let cancelled = event.touches(matching: .cancelled, in: nil)
            if ended.union(cancelled).contains(where: isTracked) {
                finishTouch(cancelled: cancelled.contains(where: isTracked))
            } else if let touch = event.touches(matching: [.moved, .stationary], in: nil).first(where: isTracked) {
                moveTouch(touch)
                return
            }
        }
        if trackedTouch == nil, let touch = event.touches(matching: .began, in: nil).first {
            beginTouch(touch)
        }
    }

    private func beginTouch(_ touch: NSTouch) {
        trackedTouch = touch.identity
        touchDidDrag = false
        didDrag = false
        touchStartScreen = touchScreenPoint(touch, in: self)
        touchLastScreen = touchStartScreen
        downTime = ProcessInfo.processInfo.systemUptime
        touchOrigin = window?.frame.origin ?? .zero
        highlight(true)
        downOnKey = true
        scheduleClearHold()
    }

    private func moveTouch(_ touch: NSTouch) {
        let now = touchScreenPoint(touch, in: self)
        touchLastScreen = now
        let dx = now.x - touchStartScreen.x
        let dy = now.y - touchStartScreen.y
        if isBackspaceKey {
            // The delete key never drags the window: once armed, an up-slide
            // (within 45° of vertical) clears the field; before that, nothing.
            if clearReady, !clearTriggered, isClearSlide(dx: dx, dy: dy) { fireClearAll() }
            return
        }
        if !touchDidDrag, abs(dx) > dragThreshold || abs(dy) > dragThreshold {
            touchDidDrag = true
            highlight(false)
            if movesWindowOnDrag { KeyButton.isDraggingWindow = true }
        }
        if touchDidDrag, movesWindowOnDrag, let window {
            window.setFrameOrigin(NSPoint(x: touchOrigin.x + dx, y: touchOrigin.y + dy))
            NSCursor.closedHand.set()
        }
    }

    // MARK: Backspace hold → slide up → clear the field

    /// Starts the hold countdown on Backspace. Backspace does not drag the
    /// window (the owner turns `movesWindowOnDrag` off for it), so nothing
    /// about the finger's wobble can cancel the countdown.
    private func scheduleClearHold() {
        clearHoldTimer?.invalidate()
        clearHoldTimer = nil
        clearReady = false
        clearTriggered = false
        guard isBackspaceKey else { return }
        // `.common`, not `scheduledTimer`: while a finger is on the screen the
        // main run loop runs in its event-tracking mode, where a default-mode
        // timer never fires.
        let timer = Timer(timeInterval: Self.clearHoldDelay, repeats: false) { [weak self] _ in
            self?.clearHoldTimerFired()
        }
        RunLoop.main.add(timer, forMode: .common)
        clearHoldTimer = timer
    }

    /// The hold has matured: arm the gesture (the key turns red, 上滑清空).
    private func clearHoldTimerFired() {
        guard downOnKey, !clearReady, !clearTriggered else { return }
        armClearGesture()
    }

    /// An up-slide within 45° of straight up, at least `clearSlideDistance`
    /// long: |dx| ≤ dy (a cone, not a straight line) and length ≥ the distance.
    private func isClearSlide(dx: CGFloat, dy: CGFloat) -> Bool {
        guard dy > 0, abs(dx) <= dy else { return false }
        return (dx * dx + dy * dy).squareRoot() >= clearSlideDistance
    }

    /// Draw `text` in place of the key's face, scaled down until it fits the
    /// key at the current zoom.
    private func showClearFace(_ text: String) {
        let maxWidth = max(8, bounds.width - 6)
        var size = max(8, (bounds.height * 0.30).rounded())
        while size > 7 {
            let w = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width
            if w <= maxWidth { break }
            size -= 0.5
        }
        showOverlay(text, fontSize: size)
    }

    private func armClearGesture() {
        guard !clearReady else { return }
        clearReady = true
        layer?.backgroundColor = AppConfig.Colors.keyActive.darkCGColor
        showClearFace("上滑清空")
    }

    private func fireClearAll() {
        guard !clearTriggered else { return }
        clearTriggered = true
        showClearFace("已清空")
        onClearAll?()
    }

    /// Cancels the countdown and puts the key's own face and colour back.
    private func resetClearGesture() {
        clearHoldTimer?.invalidate()
        clearHoldTimer = nil
        downOnKey = false
        guard clearReady || clearTriggered else { return }
        clearReady = false
        clearTriggered = false
        showOverlay(nil, fontSize: 0)
        updateBackground()
    }

    /// Whether a press that ended after crossing the drag threshold was really
    /// a tap: short, and the finger ended close to where it touched down.
    /// Fast typing on a touchscreen wobbles a few points — that must still
    /// type the key and leave the window where it was (issue #1).
    private func isJitterTap(from start: NSPoint, to end: NSPoint) -> Bool {
        let duration = ProcessInfo.processInfo.systemUptime - downTime
        let dx = end.x - start.x
        let dy = end.y - start.y
        return duration < tapMaxDuration && max(abs(dx), abs(dy)) <= tapSlop
    }

    private func finishTouch(cancelled: Bool) {
        let wasDrag = touchDidDrag
        let wasClearTriggered = clearTriggered
        let wasClearReady = clearReady
        trackedTouch = nil
        touchDidDrag = false
        highlight(false)
        resetClearGesture()
        if wasClearTriggered { return }             // already cleared on the slide-up
        if wasClearReady, !cancelled {
            // Held long enough but never slid: still one plain delete.
            performClick(nil)
            return
        }
        if wasDrag, movesWindowOnDrag {
            KeyButton.isDraggingWindow = false
            if !cancelled, isJitterTap(from: touchStartScreen, to: touchLastScreen) {
                // The drag branch nudged the window a few points: put it back
                // and let the key type like a plain tap.
                if let window { window.setFrameOrigin(touchOrigin) }
                NSCursor.pointingHand.set()
                performClick(nil)
                return
            }
            KeyButton.lastWindowDragEnd = Date()
            NSCursor.pointingHand.set()
            return
        }
        if !wasDrag, !cancelled { performClick(nil) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas
            .filter { $0.owner === self }
            .forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true;  updateBackground(); updateGlyphAlpha(animated: true); onHoverChange?(true)
        if !KeyButton.isDraggingWindow { NSCursor.pointingHand.set() }
    }
    override func mouseExited (with event: NSEvent) {
        isHovered = false; updateBackground(); updateGlyphAlpha(animated: true); onHoverChange?(false)
        if !KeyButton.isDraggingWindow { NSCursor.arrow.set() }
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        isPressed = flag
        updateGlyphAlpha(animated: true)
        if flag {
            layer?.backgroundColor = AppConfig.Colors.keyPressed.darkCGColor
        } else {
            updateBackground()
        }
    }

    // Drag-to-move: press + drag past the threshold moves the window (manual move so the
    // "grabbing" cursor holds); a plain click types. Backspace handles its own press
    // too (the hold-then-slide-up clear) but never moves the window.
    override func mouseDown(with event: NSEvent) {
        guard movesWindowOnDrag || isBackspaceKey else { super.mouseDown(with: event); return }
        didDrag = false
        touchDidDrag = false
        dragStartScreen = NSEvent.mouseLocation
        downTime = ProcessInfo.processInfo.systemUptime
        windowOriginAtDown = window?.frame.origin ?? .zero
        highlight(true)
        downOnKey = true
        scheduleClearHold()
    }

    override func mouseDragged(with event: NSEvent) {
        guard movesWindowOnDrag || isBackspaceKey else { super.mouseDragged(with: event); return }
        let now = NSEvent.mouseLocation
        let dx = now.x - dragStartScreen.x, dy = now.y - dragStartScreen.y
        if isBackspaceKey {
            // The delete key never drags the window: once armed, an up-slide
            // (within 45° of vertical) clears the field; before that, nothing.
            if clearReady, !clearTriggered, isClearSlide(dx: dx, dy: dy) { fireClearAll() }
            return
        }
        if !didDrag, abs(dx) > dragThreshold || abs(dy) > dragThreshold {
            didDrag = true
            KeyButton.isDraggingWindow = true
            highlight(false)
        }
        if didDrag {
            window?.setFrameOrigin(NSPoint(x: windowOriginAtDown.x + dx, y: windowOriginAtDown.y + dy))
            NSCursor.closedHand.set()           // hold the "grabbing" cursor throughout
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard movesWindowOnDrag || isBackspaceKey else { super.mouseUp(with: event); return }
        highlight(false)
        let wasClearTriggered = clearTriggered
        let wasClearReady = clearReady
        resetClearGesture()
        if wasClearTriggered { return }             // already cleared on the slide-up
        if wasClearReady {
            // Held long enough but never slid: still one plain delete.
            performClick(nil)
            return
        }
        if didDrag {
            KeyButton.isDraggingWindow = false
            if isJitterTap(from: dragStartScreen, to: NSEvent.mouseLocation) {
                // A quick click with a little wobble: put the window back and type.
                window?.setFrameOrigin(windowOriginAtDown)
                NSCursor.pointingHand.set()
                performClick(nil)
                return
            }
            KeyButton.lastWindowDragEnd = Date()
            NSCursor.pointingHand.set()         // back to the hover cursor
        } else {
            performClick(nil)                   // real click — type / toggle
        }
    }

    private func updateBackground() {
        let normal = normalColorOverride ?? AppConfig.Colors.keyNormal
        let active = activeColorOverride ?? AppConfig.Colors.keyActive
        let bg = isActive ? active : (isHovered || isPicked) ? AppConfig.Colors.keyHover : normal
        layer?.backgroundColor = bg.darkCGColor
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let text = secondaryText else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: secondaryFontSize, weight: .light),
            .foregroundColor: AppConfig.Colors.keySecondaryText
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        // Top-right corner: x from right edge, y from top edge (flipped: y=0 is top in draw)
        let margin: CGFloat = 3
        let x = bounds.width  - size.width  - margin
        let y = margin
        str.draw(at: NSPoint(x: x, y: y))
    }
}

// MARK: - ViewController

/// A non-interactive subview that only reports effective-appearance changes upward.
final class AppearanceTrackerView: NSView {
    var onChange: (() -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onChange?()
    }
}

class ViewController: NSViewController {

    // MARK: - Key definition

    private struct Key {
        let id:              String      // used for key simulation (CGEvent)
        let title:           String      // primary label on the key face
        let secondary:       String?     // secondary label (top-left, small) — e.g. shifted symbol
        let image:           String?     // SF Symbol — overrides title when set
        let widthMultiplier: CGFloat     // 1.0 = standard key width
        let fontScale:       CGFloat     // title font size multiplier (1.0 = default)
        let fixed:           Bool        // label/output never change with the active layout
        let colored:         Bool        // render the image in full color (not a template tint)
        /// What the key does, when it comes from a layout.
        var action: KeyAction?
        /// A Show Phrases key's own list (nil: the list kept in Settings).
        var phrases: [String]?
        /// The icon after every other press (`KeySpec.secondIcon`).
        var secondImage: String?
        /// Half the row's height (`KeySpec.half`).
        var half: KeyHalf?
        /// How many rows the key stands tall (`KeySpec.rowSpan`).
        let rowSpan: Int

        init(_ id: String,
             title: String? = nil,
             secondary: String? = nil,
             image: String? = nil,
             w: CGFloat = 1.0,
             fontScale: CGFloat = 1.0,
             fixed: Bool = false,
             colored: Bool = false,
             rowSpan: Int = 1) {
            self.id              = id
            self.title           = title ?? id
            self.secondary       = secondary
            self.image           = image
            self.widthMultiplier = w
            self.fontScale       = fontScale
            self.fixed           = fixed
            self.colored         = colored
            self.rowSpan         = rowSpan
        }

        /// An empty, non-interactive gap used to keep rows aligned.
        static func spacer(_ w: CGFloat) -> Key { Key("__spacer__", title: "", w: w) }
        var isSpacer: Bool { id == "__spacer__" }

        /// A key of a layout, under the id the rest of the keyboard reads
        /// (`KeyAction.legacyID`). Text typed as is — the top row's
        /// punctuation — is what `fixed` has always meant.
        init(_ spec: KeySpec) {
            let isLiteral: Bool
            if case .literal = spec.action { isLiteral = true } else { isLiteral = false }
            self.init(spec.action.legacyID, title: spec.title, secondary: spec.secondary,
                      image: spec.icon, w: CGFloat(spec.width), fontScale: CGFloat(spec.fontScale),
                      fixed: isLiteral, colored: spec.colored, rowSpan: max(1, spec.rowSpan))
            action = spec.action
            phrases = spec.phrases
            secondImage = spec.secondIcon
            half = spec.half
        }
    }


    // MARK: - Scale

    /// Current keyboard scale (1.0 = base layout constants; 100% = 1.2).
    /// Corner dragging updates this continuously; the settings field stores
    /// the rounded percentage. Callers that change it while shown also resize
    /// the window and rebuild the keys.
    private(set) var scale: CGFloat = AppConfig.Layout.keyboardScale

    // MARK: - Settings

    private let settingsStore = SettingsStore()
    private var settings = Settings()

    var currentSizePercent: Int { settings.sizePercent }

    /// Apply and persist a new size preset (live-resizes the keyboard).
    func applySizePercent(_ percent: Int) {
        settings.sizePercent = percent
        settingsStore.save(settings)
        scale = CGFloat(settings.scale)
        guard windowConfigured, view.window != nil else { return }
        resizeContentKeepingTopLeft(keyboardSize)
        buildKeyboard()
    }

    /// Resize the window content while keeping its top-left corner where it
    /// was and pulling it back on screen. Changing the content size directly
    /// keeps the bottom-left corner, so a keyboard near the screen edge grew
    /// off the top or right; the stage-manager and settings paths both use
    /// this.
    private func resizeContentKeepingTopLeft(_ size: NSSize) {
        guard let window = view.window else { return }
        let old = window.frame
        window.setContentSize(size)
        var frame = window.frame
        frame.origin = NSPoint(x: old.minX, y: old.maxY - frame.height)
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            if frame.width <= visible.width {
                frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            }
            if frame.height <= visible.height {
                frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
            }
        }
        window.setFrame(frame, display: true)
    }

    // MARK: - Corner resize

    /// Thickness of the transparent corner drag targets *outside* the keyboard,
    /// in points. Each target is a 2T × 2T square centred on a visible corner
    /// in a separate transparent panel behind the keyboard, so the effective
    /// hot area wraps the outside of the corner in an L shape (T thick and 2T
    /// long along both outside edges). Nothing inside the visible keyboard is
    /// covered, so keys and the settings gear keep their normal taps.
    private let cornerResizeSide: CGFloat = 32

    private struct CornerResizeSession {
        let corner: ResizeCorner
        let startPoint: NSPoint
        let startFrame: NSRect
        let startContentSize: NSSize
        let startScale: CGFloat
    }

    private var cornerResize: CornerResizeSession?
    private var resizeHandles: [CornerResizeHandle] = []
    private var resizeHaloPanels: [ResizeHaloPanel] = []
    /// Tiny hidden subview used only to observe effective-appearance changes.
    private var appearanceTracker: AppearanceTrackerView?

    /// Create one transparent borderless panel per corner, attached behind the
    /// keyboard as a child window. The keyboard window stays above it, so the
    /// part of the 2T × 2T square that overlaps the visible UI still goes to
    /// the keys; only the outside L-shaped part becomes a resize target.
    private func setupResizeHandles() {
        guard resizeHandles.isEmpty, let main = view.window else { return }
        let t = cornerResizeSide
        let side = t * 2
        for corner in ResizeCorner.allCases {
            let panel = ResizeHaloPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                                        styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: true)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.isMovable = false
            panel.isMovableByWindowBackground = false
            panel.ignoresMouseEvents = false
            panel.acceptsMouseMovedEvents = false
            panel.animationBehavior = .none
            panel.isFloatingPanel = true
            panel.becomesKeyOnlyIfNeeded = true
            panel.isExcludedFromWindowsMenu = true
            panel.level = main.level
            panel.collectionBehavior = main.collectionBehavior
            panel.sharingType = main.sharingType

            let handle = CornerResizeHandle(corner: corner)
            handle.frame = NSRect(x: 0, y: 0, width: side, height: side)
            handle.autoresizingMask = [.width, .height]
            handle.onBegin = { [weak self] corner, point in self?.beginCornerResize(corner, at: point) }
            handle.onMove = { [weak self] point in self?.updateCornerResize(to: point) }
            handle.onEnd = { [weak self] in self?.endCornerResize() }
            panel.contentView = handle
            main.addChildWindow(panel, ordered: .below)
            resizeHaloPanels.append(panel)
            resizeHandles.append(handle)
        }
        layoutResizeHandles()
    }

    /// Place each 2T × 2T corner panel around the visible keyboard corner it
    /// belongs to, centred on the corner so half of it lies outside the UI.
    /// The main keyboard window stays above these panels; nothing inside the
    /// visible keyboard is covered by a handle.
    private func layoutResizeHandles(size: NSSize? = nil) {
        guard let main = view.window, !resizeHandles.isEmpty else { return }
        let t = cornerResizeSide
        let f = main.frame
        for handle in resizeHandles {
            guard let panel = handle.window as? ResizeHaloPanel else { continue }
            let frame: NSRect
            switch handle.corner {
            case .topLeft:
                frame = NSRect(x: f.minX - t, y: f.maxY - t, width: 2 * t, height: 2 * t)
            case .topRight:
                frame = NSRect(x: f.maxX - t, y: f.maxY - t, width: 2 * t, height: 2 * t)
            case .bottomLeft:
                frame = NSRect(x: f.minX - t, y: f.minY - t, width: 2 * t, height: 2 * t)
            case .bottomRight:
                frame = NSRect(x: f.maxX - t, y: f.minY - t, width: 2 * t, height: 2 * t)
            }
            if panel.frame != frame {
                panel.setFrame(frame, display: false)
            }
            if handle.frame.size != frame.size {
                handle.frame = NSRect(origin: .zero, size: frame.size)
            }
        }
    }

    private func beginCornerResize(_ corner: ResizeCorner, at screenPoint: NSPoint) {
        guard let window = view.window else { return }
        window.animationBehavior = .none
        cornerResize = CornerResizeSession(corner: corner, startPoint: screenPoint,
                                          startFrame: window.frame,
                                          startContentSize: keyboardSize,
                                          startScale: scale)
        (NSApp.delegate as? AppDelegate)?.noteUserActivity()
    }

    private func updateCornerResize(to screenPoint: NSPoint) {
        guard let session = cornerResize, let window = view.window else { return }
        let dx = screenPoint.x - session.startPoint.x
        let dy = screenPoint.y - session.startPoint.y
        let w0 = max(1, session.startContentSize.width)
        let h0 = max(1, session.startContentSize.height)
        let factor: CGFloat
        switch session.corner {
        case .topLeft:
            factor = 1 + 0.5 * ((-dx / w0) + (dy / h0))
        case .topRight:
            factor = 1 + 0.5 * ((dx / w0) + (dy / h0))
        case .bottomLeft:
            factor = 1 + 0.5 * ((-dx / w0) + (-dy / h0))
        case .bottomRight:
            factor = 1 + 0.5 * ((dx / w0) + (-dy / h0))
        }
        let minScale = CGFloat(Settings.baseScale) * CGFloat(Settings.percentRange.lowerBound) / 100
        let maxScale = CGFloat(Settings.baseScale) * CGFloat(Settings.percentRange.upperBound) / 100
        let newScale = min(max(session.startScale * factor, minScale), maxScale)
        guard abs(newScale - scale) >= 0.0008 else { return }
        scale = newScale
        let newContent = keyboardSize
        let newFrame = resizedFrame(fromContent: session.startContentSize, toContent: newContent,
                                    oldFrame: session.startFrame, keeping: session.corner)
        window.setFrame(newFrame, display: true)
        buildKeyboard()
        // The candidate strip is its own panel: keep it on the resizing
        // keyboard's top edge on every tick of a live corner drag. Waiting for
        // endCornerResize (which skips this while the drag is live) left the
        // strip at its old size and position until the finger let go.
        repositionSuggestionsAfterResize()
    }

    /// Re-lay the candidate strip over the keyboard after its frame changed
    /// (live resize tick, or the settle at the end of a drag).
    private func repositionSuggestionsAfterResize() {
        guard let panel = suggestionPanel, panel.isVisible, isSuggestionStripUp else { return }
        showBalloon(currentSuggestions, prefixLength: balloonPrefixLength,
                    greetings: balloonIsGreetings, caption: balloonCaption)
    }

    private func endCornerResize() {
        guard let session = cornerResize else { return }
        cornerResize = nil
        guard let window = view.window else { return }
        let percent = Settings.clampPercent(Int((scale / CGFloat(Settings.baseScale) * 100).rounded()))
        settings.sizePercent = percent
        settingsStore.save(settings)
        let targetScale = CGFloat(settings.scale)
        if abs(targetScale - scale) > 0.0001 {
            let oldContent = keyboardSize
            let oldFrame = window.frame
            scale = targetScale
            let newFrame = resizedFrame(fromContent: oldContent, toContent: keyboardSize,
                                        oldFrame: oldFrame, keeping: session.corner)
            window.setFrame(newFrame, display: true)
        }
        buildKeyboard()
        repositionSuggestionsAfterResize()
    }

    /// The frame after changing the content size, holding the corner opposite
    /// the one being dragged still. Also keeps the whole window on screen when
    /// it fits there.
    private func resizedFrame(fromContent oldContent: NSSize, toContent newContent: NSSize,
                              oldFrame: NSRect, keeping corner: ResizeCorner) -> NSRect {
        let width = max(1, oldFrame.width + newContent.width - oldContent.width)
        let height = max(1, oldFrame.height + newContent.height - oldContent.height)
        let size = NSSize(width: width, height: height)
        var origin = oldFrame.origin
        switch corner {
        case .topLeft:
            origin.x = oldFrame.maxX - width
            origin.y = oldFrame.minY
        case .topRight:
            origin.x = oldFrame.minX
            origin.y = oldFrame.minY
        case .bottomLeft:
            origin.x = oldFrame.maxX - width
            origin.y = oldFrame.maxY - height
        case .bottomRight:
            origin.x = oldFrame.minX
            origin.y = oldFrame.maxY - height
        }
        var frame = NSRect(origin: origin, size: size)
        if let visible = (view.window?.screen ?? NSScreen.main)?.visibleFrame {
            if frame.width <= visible.width {
                frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            }
            if frame.height <= visible.height {
                frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
            }
        }
        return frame
    }

    // MARK: - The running-applications panel, as configured

    var currentAppPanelIconSize: Int { settings.appPanelIconSize }
    var currentAppPanelOpacity: Int { settings.appPanelOpacityPercent }
    var currentAppPanelHiddenApps: [String] { settings.appPanelHiddenApps }
    var currentAppPanelAutoHide: Int { settings.appPanelAutoHideSeconds }
    var currentAppPanelHoverZoom: Bool { settings.appPanelHoverZoom }
    var currentAppPanelOutlineWidth: Int { settings.appPanelOutlineWidth }
    var currentAppPanelOutlineGap: Int { settings.appPanelOutlineGap }
    var currentAppPanelIconSpacing: Int { settings.appPanelIconSpacing }
    var currentAppPanelEdgeSpacing: Int { settings.appPanelEdgeSpacing }

    /// Each of these closes the panel if it is open: the next opening then shows
    /// the change, and nobody is left looking at a panel that no longer matches
    /// the settings they are editing.
    func applyAppPanelIconSize(_ pt: Int) {
        settings.appPanelIconSize = pt
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    func applyAppPanelOpacity(_ percent: Int) {
        settings.appPanelOpacityPercent = percent
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    func applyAppPanelHiddenApps(_ names: [String]) {
        settings.appPanelHiddenApps = names
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    func applyAppPanelAutoHide(_ seconds: Int) {
        settings.appPanelAutoHideSeconds = seconds
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    func applyAppPanelHoverZoom(_ on: Bool) {
        settings.appPanelHoverZoom = on
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    func applyAppPanelOutlineWidth(_ pt: Int) {
        settings.appPanelOutlineWidth = pt
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    func applyAppPanelOutlineGap(_ pt: Int) {
        settings.appPanelOutlineGap = pt
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    func applyAppPanelIconSpacing(_ pt: Int) {
        settings.appPanelIconSpacing = pt
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    func applyAppPanelEdgeSpacing(_ pt: Int) {
        settings.appPanelEdgeSpacing = pt
        settingsStore.save(settings)
        appSwitcher.hide()
    }

    var currentHideFromCapture: Bool { settings.hideFromCapture }

    // MARK: - 九宫格 options

    /// The settings as they stand, for the 九宫格 pane of the settings window
    /// (which reads its initial state from here).
    var currentSettings: Settings { settings }

    func applyT9CandidateLimit(_ limit: Int) {
        settings.t9CandidateLimit = limit
        settingsStore.save(settings)
        refreshComposingCandidatesIfNeeded()
    }

    func applyT9ShowsPinyin(_ on: Bool) {
        settings.t9ShowsPinyin = on
        settingsStore.save(settings)
        refreshComposingCandidatesIfNeeded()
    }

    func applyT9FuzzyPinyin(_ on: Bool) {
        settings.t9FuzzyPinyin = on
        settingsStore.save(settings)
        refreshComposingCandidatesIfNeeded()
    }

    func applyT9Traditional(_ on: Bool) {
        settings.t9Traditional = on
        settingsStore.save(settings)
        refreshComposingCandidatesIfNeeded()
    }

    func applyT9LearnWords(_ on: Bool) {
        settings.t9LearnWords = on
        settingsStore.save(settings)
    }

    /// Factory list when the user has not customised (or cleared) the column.
    var currentNineKeySymbols: [String] {
        settings.nineKeySymbols.isEmpty ? KeyboardLayout.nineKeySymbols : settings.nineKeySymbols
    }

    var currentNumberPageSymbols: [String] {
        settings.numberPageSymbols.isEmpty ? KeyboardLayout.numberPageSymbols : settings.numberPageSymbols
    }

    func applyNineKeySymbols(_ symbols: [String]) {
        settings.nineKeySymbols = SymbolList.sanitize(symbols)
        settingsStore.save(settings)
        if layout.id == KeyboardLayout.nineKeyID { buildKeyboard() }
    }

    func applyNumberPageSymbols(_ symbols: [String]) {
        settings.numberPageSymbols = SymbolList.sanitize(symbols)
        settingsStore.save(settings)
        if layout.id == KeyboardLayout.numberPageID { buildKeyboard() }
    }

    /// Redraw the strip after an option changed, when something is composed —
    /// so the change is seen at once, not at the next word. Covers both the
    /// 九宫格 session and the 26-key pinyin session: both read the same
    /// options, and a setting changed on the 26-key layout must refresh its
    /// strip too.
    private func refreshComposingCandidatesIfNeeded() {
        if nineKeySession.isComposing { refreshNineKeyCandidates() }
        if pinyinSession.isComposing { refreshPinyinCandidates() }
    }

    var currentFadeDuringVideo: Bool { settings.fadeDuringVideo }

    var currentFadeWhenIdle: Bool { settings.fadeWhenIdle }

    var currentIdleFadeMinutes: Int { settings.idleFadeMinutes }

    func applyIdleFadeMinutes(_ minutes: Int) {
        settings.idleFadeMinutes = minutes
        settingsStore.save(settings)
    }

    func applyFadeWhenIdle(_ on: Bool) {
        settings.fadeWhenIdle = on
        settingsStore.save(settings)
    }

    func applyFadeDuringVideo(_ on: Bool) {
        settings.fadeDuringVideo = on
        settingsStore.save(settings)
    }

    func applyHideFromCapture(_ on: Bool) {
        settings.hideFromCapture = on
        settingsStore.save(settings)
        AppConfig.Capture.hidden = on
        AppConfig.Capture.applyToOpenWindows()
    }

    var currentStartCollapsed: Bool { settings.startCollapsed }

    func applyStartCollapsed(_ on: Bool) {
        settings.startCollapsed = on
        settingsStore.save(settings)
    }

    var currentAutoShowOnTextFocus: Bool { settings.autoShowOnTextFocus }

    func applyAutoShowOnTextFocus(_ on: Bool) {
        settings.autoShowOnTextFocus = on
        settingsStore.save(settings)
    }

    var currentShowHideSlide: Bool { settings.showHideSlide }
    var currentShowHideFade: Bool { settings.showHideFade }

    func applyShowHideSlide(_ on: Bool) {
        settings.showHideSlide = on
        settingsStore.save(settings)
    }

    func applyShowHideFade(_ on: Bool) {
        settings.showHideFade = on
        settingsStore.save(settings)
    }

    var currentTheme: String { settings.theme }

    private var themePreference: AppConfig.Theme {
        AppConfig.Theme(rawValue: settings.theme) ?? .darkSystem
    }

    private var isApplyingTheme = false

    /// Apply and persist a background theme; repaints the window, panels and keys live.
    func applyTheme(_ raw: String) {
        settings.theme = raw
        settingsStore.save(settings)
        isApplyingTheme = true
        applyResolvedTheme(rebuild: true)
        isApplyingTheme = false
    }

    /// Resolve the preference against the current system appearance and paint
    /// it. Explicit 深色/浅色 force the window appearance; 跟随系统 clears it so
    /// AppKit reports the desktop's light/dark appearance.
    private func applyResolvedTheme(rebuild: Bool) {
        let pref = themePreference
        let win = view.window
        if win?.appearance?.name != pref.windowAppearance?.name {
            win?.appearance = pref.windowAppearance
        } else if win?.appearance != pref.windowAppearance {
            win?.appearance = pref.windowAppearance
        }
        let appearance = win?.effectiveAppearance ?? NSApp.effectiveAppearance
        let resolved = pref.resolved(for: appearance)
        let changed = AppConfig.Colors.theme != resolved
        AppConfig.Colors.theme = resolved
        view.layer?.backgroundColor = AppConfig.Colors.keyboardBg.darkCGColor
        win?.backgroundColor = AppConfig.Colors.statusBarBg.darkResolved
        if rebuild || changed {
            buildKeyboard()
        }
    }

    /// 跟随系统: the tracking subview reports when the effective appearance
    /// changes (system light/dark switch or appearance override changes).
    fileprivate func systemAppearanceDidChange() {
        guard windowConfigured, themePreference == .system, !isApplyingTheme else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.themePreference == .system, !self.isApplyingTheme else { return }
            self.isApplyingTheme = true
            self.applyResolvedTheme(rebuild: true)
            self.isApplyingTheme = false
        }
    }

    var currentShowSuggestions: Bool { settings.showSuggestions }

    func applyShowSuggestions(_ on: Bool) {
        settings.showSuggestions = on
        settingsStore.save(settings)
        if !on {
            // Only the English word predictions belong to this option; the
            // Chinese candidate strip stays up for a composing session.
            if !t9CandidateMode && !pinyinCandidateMode { hideSuggestions() }
        } else {
            refreshSuggestions()
        }
    }

    var currentSpaceAfterSuggestion: Bool { settings.spaceAfterSuggestion }

    func applySpaceAfterSuggestion(_ on: Bool) {
        settings.spaceAfterSuggestion = on
        settingsStore.save(settings)
    }

    var currentLearnWords: Bool { settings.learnWords }

    func applyLearnWords(_ on: Bool) {
        settings.learnWords = on
        settingsStore.save(settings)
    }

    var currentLearnedWords: [String] { vocabulary.learnedWords() }

    func applyLearnedWordsEdit(added: [String], removed: [String]) {
        vocabulary.applyListEdit(added: added, removed: removed)
        scheduleVocabularySave()
    }

    /// Writes are gathered up: the whole file is rewritten each time, and at
    /// head-mouse speed a word takes longer than any short delay, so a delay
    /// restarted per word would still write per word. The first change starts
    /// the clock and later ones ride along: at most one write a minute, and
    /// one at quit.
    private func scheduleVocabularySave() {
        guard vocabularySave == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: false) { [weak self] _ in
            self?.saveVocabularyNow()
        }
        RunLoop.main.add(timer, forMode: .common)
        vocabularySave = timer
    }

    /// Write the vocabulary — the words offered now, nothing typed only once
    /// or twice — and drop what has faded away. Also called at quit.
    /// Lets go of armed ⇧ ⌘ ⌥ ⌃ fn, here and in the system.
    func disarmModifiers() { clearOneShotModifiers() }

    func saveVocabularyNow() {
        vocabularySave?.invalidate()
        vocabularySave = nil
        guard vocabularyLoaded else { return }
        vocabulary.forgetFaded()
        vocabularyStore.save(vocabulary.persisted())
        nextWords.forgetFaded()
        nextWordsStore.save(nextWords.persisted())
    }

    var currentSuggestNextWord: Bool { settings.suggestNextWord }

    func applySuggestNextWord(_ on: Bool) {
        settings.suggestNextWord = on
        settingsStore.save(settings)
        refreshSuggestions()
    }

    /// How many word pairs are offered now, for Settings.
    var learnedPairCount: Int { nextWords.offeredCount() }

    /// Forget every word pair learned — at once, on disk too.
    func forgetWordPairs() {
        nextWords = NextWords()
        nextWordsStore.save(nextWords)
        refreshSuggestions()
    }

    var currentSavedPhrases: [String] { settings.savedPhrases }

    func applySavedPhrases(_ phrases: [String]) {
        settings.savedPhrases = phrases
        settingsStore.save(settings)
    }

    var currentLauncherWidth: Int { settings.launcherWidth }

    func applyLauncherWidth(_ width: Int) {
        settings.launcherWidth = width
        settingsStore.save(settings)
        (NSApp.delegate as? AppDelegate)?.updateLauncherWidth(settings.launcherWidth)
    }

    var currentLauncherOpacity: Int { settings.launcherOpacityPercent }

    func applyLauncherOpacity(_ percent: Int) {
        settings.launcherOpacityPercent = percent
        settingsStore.save(settings)
        (NSApp.delegate as? AppDelegate)?.updateLauncherOpacity(settings.launcherOpacityPercent)
    }

    var currentTopBarShow: Bool { settings.topBarShow }

    func applyTopBarShow(_ show: Bool) {
        settings.topBarShow = show
        settingsStore.save(settings)
        rebuildForBarChange()
    }

    var currentTopBarHeight: Int { settings.topBarHeight }

    /// Apply and persist the top-bar height in points (live-resizes the keyboard window).
    func applyTopBarHeight(_ pt: Int) {
        settings.topBarHeight = pt
        settingsStore.save(settings)
        rebuildForBarChange()
    }

    var currentBottomBarShow: Bool { settings.bottomBarShow }

    func applyBottomBarShow(_ show: Bool) {
        settings.bottomBarShow = show
        settingsStore.save(settings)
        rebuildForBarChange()
    }

    var currentBottomBarHeight: Int { settings.bottomBarHeight }

    func applyBottomBarHeight(_ pt: Int) {
        settings.bottomBarHeight = pt
        settingsStore.save(settings)
        rebuildForBarChange()
    }

    var currentDragToMove: Bool { settings.dragToMove }

    func applyDragToMove(_ on: Bool) {
        settings.dragToMove = on
        settingsStore.save(settings)
        buildKeyboard()   // re-tag keys with the new movesWindowOnDrag flag
    }

    var currentDragCooldownMs: Int { settings.dragCooldownMs }

    func applyDragCooldownMs(_ ms: Int) {
        settings.dragCooldownMs = ms
        settingsStore.save(settings)   // read live in keyPressed; no rebuild needed
    }

    /// Resize the window and rebuild the layout after a bar setting changes.
    private func rebuildForBarChange() {
        guard windowConfigured, view.window != nil else { return }
        resizeContentKeepingTopLeft(keyboardSize)
        buildKeyboard()
    }

    // MARK: - Saved phrases (list key)

    // MARK: - Scaled layout values (base constants live in AppConfig.Layout)

    // The drawn sizes (the layout's own file carries them, stretched to the
    // shared window for 九宫格), scaled by the size setting.
    private var keyWidth:         CGFloat { CGFloat(drawLayout.geometry.keyWidth)   * scale }
    private var keyHeight:        CGFloat { CGFloat(drawLayout.geometry.keyHeight)  * scale }
    private var keySpacing:       CGFloat { CGFloat(drawLayout.geometry.keySpacing) * scale }
    private var rowSpacing:       CGFloat { CGFloat(drawLayout.geometry.rowSpacing) * scale }
    private var padding:          CGFloat { CGFloat(drawLayout.geometry.padding)    * scale }
    /// Labels grow with the key: a layout with taller keys gets larger text.
    private var labelScale: CGFloat {
        CGFloat(drawLayout.geometry.keyHeight / KeyboardLayout.Geometry().keyHeight)
    }
    private var keyFontSizePrimary:   CGFloat { AppConfig.Layout.fontSizePrimary   * scale * labelScale }
    private var keyFontSizeSecondary: CGFloat { AppConfig.Layout.fontSizeSecondary * scale * labelScale }
    /// Never below nothing, as `placements(inRow:)` has it: a half key with a
    /// gap wider than the key would come out negative.
    private func keyW(_ key: Key) -> CGFloat {
        key.widthMultiplier == 1.0
            ? keyWidth
            : max(0, keyWidth * key.widthMultiplier + keySpacing * (key.widthMultiplier - 1))
    }

    /// How much the keyboard is zoomed relative to 100% (1 at 100%, 0.5–2.5
    /// otherwise). The bars are part of the same floating window as the keys,
    /// so their heights — and the chips drawn in them — ride along with it.
    private var zoom: CGFloat { scale / CGFloat(Settings.baseScale) }
    /// Top minimize strip — `topBarHeight` is its height at 100%; it scales
    /// with the keyboard like every other part of the window.
    private var customStatusBarHeight: CGFloat { settings.topBarShow ? CGFloat(settings.topBarHeight) * zoom : 0 }
    /// Bottom drag bar — `bottomBarHeight` at 100%, scaled with the keyboard.
    private var dragBarHeight: CGFloat { settings.bottomBarShow ? CGFloat(settings.bottomBarHeight) * zoom : 0 }

    // MARK: - Keyboard rows

    /// The layout the keyboard is built from. The rows used to be written out
    /// here; they are data now (`KeyboardLayout.extended` in Core is what was
    /// here, key for key; Standard, the default, is a leaner version of it),
    /// so that layouts can be edited and switched. Everything below still works in `Key`s and their ids.
    private var layout: KeyboardLayout = .standard

    /// The user's layouts, one file each; see `LayoutStore`.
    let layoutStore = LayoutStore(directory: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PadKeyboard/Layouts"))

    /// What each key id does, for actions the id alone cannot carry — a
    /// shortcut written into a layout file, for one.
    private var actionsByID: [String: KeyAction] = [:]

    // MARK: 九宫格 (T9) input

    /// The 九宫格 session: the digits typed, what they offer, and what is
    /// learned from what is picked. It lives in Core, where Linux CI tests it.
    private lazy var nineKeySession: T9Session = {
        let session = T9Session(sink: NineKeySink(controller: self))
        session.options = { [weak self] in
            guard let self else { return T9Session.Options() }
            return T9Session.Options(
                candidateLimit: self.settings.t9CandidateLimit,
                fuzzy: self.settings.t9FuzzyPinyin ? .standard : .none,
                traditional: self.settings.t9Traditional,
                learns: self.settings.t9LearnWords)
        }
        session.lexicon = Self.t9LexiconStore.load()
        session.onLearned = { [weak self] in self?.saveNineKeyLexicon() }
        return session
    }()

    /// The words picked on the 九宫格, kept next to the English vocabulary.
    private static let t9LexiconStore = T9UserLexiconStore(
        fileURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PadKeyboard/t9-lexicon.json"))

    private func saveNineKeyLexicon() {
        Self.t9LexiconStore.save(nineKeySession.lexicon.persisted())
    }

    /// The 26-key pinyin session: letters typed on the compact qwerty and the
    /// Chinese candidates they offer, from the same dictionary and lexicon.
    private lazy var pinyinSession: PinyinSession = {
        let session = PinyinSession(sink: NineKeySink(controller: self))
        session.options = { [weak self] in
            guard let self else { return T9Session.Options() }
            return T9Session.Options(
                candidateLimit: self.settings.t9CandidateLimit,
                fuzzy: self.settings.t9FuzzyPinyin ? .standard : .none,
                traditional: self.settings.t9Traditional,
                learns: self.settings.t9LearnWords)
        }
        session.lexicon = Self.t9LexiconStore.load()
        session.onLearned = { [weak self] in self?.savePinyinLexicon() }
        return session
    }()

    private func savePinyinLexicon() {
        Self.t9LexiconStore.save(pinyinSession.lexicon.persisted())
    }

    /// True while the candidate balloon lists 九宫格 / 26-key pinyin
    /// candidates instead of English word predictions.
    private var t9CandidateMode = false
    private var pinyinCandidateMode = false
    private var isNineKeyLayout: Bool { layout.id == KeyboardLayout.nineKeyID }
    private var isPinyin26Layout: Bool { layout.id == KeyboardLayout.pinyin26ID }

    /// The 26-key layout that pairs with 九宫格 for the 中/英 switch: the
    /// keyboard keeps one window size for both, as a tablet keyboard does.
    private var isQwertyPairLayout: Bool { layout.id == KeyboardLayout.standardMultilingualID }

    /// The 符号 and 123 pages opened from the 九宫格 / 26-key / each other.
    private var isPageLayout: Bool {
        layout.id == KeyboardLayout.symbolKeyID || layout.id == KeyboardLayout.numberPageID
    }
    /// The layouts whose 中/英 goes to the 26-key English side: the two
    /// Chinese pinyin layouts and their pages.
    private var isChineseSideLayout: Bool { isNineKeyLayout || isPinyin26Layout || isPageLayout }

    /// The last Chinese pinyin layout chosen (九宫格 or 26键拼音); 中/英
    /// returns here after the 26-key English side.
    private static let chineseLayoutDefaultsKey = "padKeyboardChineseLayoutID"
    var currentChineseLayoutID: UUID {
        if let raw = UserDefaults.standard.string(forKey: Self.chineseLayoutDefaultsKey),
           let id = UUID(uuidString: raw),
           id == KeyboardLayout.nineKeyID || id == KeyboardLayout.pinyin26ID {
            return id
        }
        return KeyboardLayout.nineKeyID
    }

    private func rememberChineseLayout(_ id: UUID) {
        guard id == KeyboardLayout.nineKeyID || id == KeyboardLayout.pinyin26ID else { return }
        UserDefaults.standard.set(id.uuidString, forKey: Self.chineseLayoutDefaultsKey)
    }

    /// Switch to one of the two Chinese pinyin keyboards and remember it as
    /// the one 中/英 comes back to.
    func chooseChineseLayout(_ id: UUID) {
        guard id == KeyboardLayout.nineKeyID || id == KeyboardLayout.pinyin26ID else { return }
        rememberChineseLayout(id)
        switchLayout(to: id)
    }
    /// Where `← 返回` on a page goes back to (set by `openPage`).
    private var pageReturnLayoutID: UUID?

    /// Open the 符号 or 123 page, remembering the layout to come back to.
    private func openPage(_ id: UUID) {
        if !isPageLayout { pageReturnLayoutID = layout.id }
        switchLayout(to: id)
    }

    /// Natural content size of a layout (no stretching), at the current scale
    /// and bar settings.
    private func naturalContentSize(of layout: KeyboardLayout) -> NSSize {
        let g = layout.geometry
        let pad = CGFloat(g.padding) * scale
        let gap = CGFloat(g.rowSpacing) * scale
        let kh = CGFloat(g.keyHeight) * scale
        let contentW = layout.rows.indices.map { row -> CGFloat in
            let end = layout.placements(inRow: row).map { $0.x + $0.width }.max() ?? 0
            return CGFloat(end) * scale
        }.max() ?? 0
        let statusBarH = AppConfig.useCustomTitleBar ? customStatusBarHeight : 0
        let h = CGFloat(layout.rows.count) * (kh + gap) - gap + pad * 2 + dragBarHeight + statusBarH
        return NSSize(width: contentW + pad * 2, height: h)
    }

    /// The window size shared with the 26-key layout. Switching 中/英 keeps
    /// the window exactly as it is: 九宫格's keys stretch to fill this size.
    private var sharedQwertySize: NSSize {
        naturalContentSize(of: layoutStore.layout(id: KeyboardLayout.standardMultilingualID))
    }

    /// The layout as drawn: the active one, except that 九宫格 gets a geometry
    /// stretched to fill the 26-key layout's window (same size when switching
    /// 中/英 — the tablet way).
    private var drawLayout: KeyboardLayout {
        guard layout.id == KeyboardLayout.nineKeyID else { return layout }
        var l = layout
        let target = sharedQwertySize
        let g = l.geometry
        let w = target.width / scale
        let h = target.height / scale
        let statusBarH = AppConfig.useCustomTitleBar ? customStatusBarHeight : 0
        let bars = (dragBarHeight + statusBarH) / scale
        let rows = CGFloat(l.rows.count)
        guard rows > 0 else { return l }
        // A row's width in key widths (placements(inRow:) counts the same
        // way): the 九宫格's rows sum 4.7, not 5 — widths 0.85 and 1.3 on the
        // sides and the bottom row.
        let cols = CGFloat(l.rowWidths.max() ?? 1)
        guard cols > 0 else { return l }
        let kw = (w - 2 * g.padding + g.keySpacing) / cols - g.keySpacing
        let kh = (h - 2 * g.padding - bars - (rows - 1) * g.rowSpacing) / rows
        if kw > 0 { l.geometry.keyWidth = kw }
        if kh > 0 { l.geometry.keyHeight = kh }
        return l
    }

    var activeLayoutID: UUID { layout.id }

    /// Show another layout, in place: the keyboard keeps its top-left corner
    /// (pulled back on screen if the new one is bigger) and is rebuilt.
    func switchLayout(to id: UUID) {
        layout = layoutStore.layout(id: id)
        rememberChineseLayout(layout.id)
        // Standard too, by id: a missing id means settings from before layouts.
        settings.activeLayoutID = layout.id
        settingsStore.save(settings)
        rebuildForLayout()
    }

    func switchToNextLayout() {
        // 平板式的中/英切换：中文拼音键盘（九宫格或 26 键拼音）⇄ 26 键英文，
        // 中/英再切回来时的中文键盘就是上次选的那一种。
        if isChineseSideLayout {
            switchLayout(to: KeyboardLayout.standardMultilingualID)
            return
        }
        if isQwertyPairLayout {
            switchLayout(to: currentChineseLayoutID)
            return
        }
        switchLayout(to: KeyboardLayout.next(after: layout.id, in: layoutStore.loadAll()).id)
    }

    /// Read the active layout again — after its file was edited by hand, or
    /// saved or reset in the editor.
    func reloadLayout() {
        layout = layoutStore.layout(id: layout.id)
        rebuildForLayout()
    }

    /// A copy of the layout on screen, made the active one, to edit.
    func duplicateCurrentLayout() {
        guard let copy = layoutStore.duplicate(layout, name: layout.name + " copy") else { NSSound.beep(); return }
        switchLayout(to: copy.id)
    }

    var activeLayoutName: String { layout.name }

    /// The editor saved or deleted a layout: follow it if it is the one shown.
    /// A deleted user layout gives way to Standard; a reset built-in reloads.
    func layoutChanged(_ id: UUID, deleted: Bool) {
        guard id == layout.id else { return }
        if deleted, KeyboardLayout.builtIn(id: id) == nil {
            switchLayout(to: KeyboardLayout.standardID)
        } else {
            reloadLayout()
        }
    }

    /// Whether the layout on screen is a built-in the user has edited, so
    /// there is a factory one to go back to.
    var activeLayoutIsEditedBuiltIn: Bool { layoutStore.isEdited(layout.id) }

    func resetActiveLayoutToFactory() {
        layoutStore.delete(id: layout.id)
        reloadLayout()
    }

    private func rebuildForLayout() {
        guard windowConfigured, let window = view.window else { return }
        let old = window.frame
        window.setContentSize(keyboardSize)
        var frame = window.frame
        frame.origin = NSPoint(x: old.minX, y: old.maxY - frame.height)
        if let visible = window.screen?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        }
        window.setFrame(frame, display: true)
        // Another layout's keys start on their first icon.
        flippedKeys = []
        // A half-typed code does not follow to another layout.
        resetComposingInput()
        if isChineseSideLayout { InputSourceSwitcher.selectEnglishLayout() }
        // A one-shot ⇧ or ⌘ armed on the old keys would act, unlit, on the new.
        clearOneShotModifiers()
        // Every layout opens on its lowercase face: Caps Lock is a per-layout
        // mode, turned on only by double-tapping Shift in that layout.
        isCapsLockOn = false
        // The suggestion bar took its font from the old keys' height.
        hideSuggestions()
        suggestionPanel?.close()
        suggestionPanel = nil
        buildKeyboard()
        refreshForCurrentLayout()
    }

    /// The layouts to choose from, in a menu at the key that asked.
    private func chooseLayout(from button: NSView) {
        let menu = NSMenu()
        for l in layoutStore.loadAll() {
            let item = NSMenuItem(title: l.name, action: #selector(layoutChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = l.id
            item.state = l.id == layout.id ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
    }

    @objc private func layoutChosen(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { switchLayout(to: id) }
    }

    private var allRows: [[Key]] { layout.rows.map { row in row.map { Key($0) } } }

    /// A row's width as its keys are laid out (`placements(inRow:)`): ↑ over
    /// ↓, half-height keys sharing a place, count once.
    private func rowPixelWidth(_ row: Int) -> CGFloat {
        let end = drawLayout.placements(inRow: row).map { $0.x + $0.width }.max() ?? 0
        return CGFloat(end) * scale
    }

    private var keyboardSize: NSSize {
        // 九宫格 fills the 26-key layout's window: the two share one size, so
        // the 中/英 switch never resizes or moves the keyboard.
        if isNineKeyLayout { return sharedQwertySize }
        let contentW = drawLayout.rows.indices.map { rowPixelWidth($0) }.max() ?? 0
        let w = contentW + padding * 2
        let statusBarH = AppConfig.useCustomTitleBar ? customStatusBarHeight : 0
        let h = CGFloat(allRows.count) * (keyHeight + rowSpacing) - rowSpacing + padding * 2 + dragBarHeight + statusBarH
        return NSSize(width: w, height: h)
    }

    // MARK: - Shift state

    private var isShifted = false {
        didSet {
            shiftButtons.forEach {
                // Caps Lock keeps Shift lit green even while the one-shot Shift
                // is spent after the next keystroke.
                $0.isActive = isCapsLockOn || isShifted
                if !isShifted { $0.state = .off }
            }
            // The faces follow, as they do for Caps Lock. Without this the keys
            // stayed lowercase while Shift was held and the next keystroke
            // arrived uppercase anyway — the keyboard disagreeing with itself.
            relabelForCurrentLayout()
            // ⇧ is held in the system too, for a ⇧-click selection. Any click
            // on the keyboard lets that go (see `installClickDismissMonitors`)
            // while ⇧ still applies to the next key here; a click elsewhere
            // uses it and turns ⇧ off.
            KeySender.holdShift(isShifted)
        }
    }
    private var shiftButtons: [KeyButton] = []
    /// Uptime of the last single Shift tap, for the quick double-tap that
    /// switches Caps Lock on (and off again).
    private var lastShiftTapTime: TimeInterval = 0
    private static let doubleTapShiftInterval: TimeInterval = 0.38

    // MARK: - Modifier state (Ctrl / Alt / Cmd — sticky, one-shot like Shift)

    private static let modifierIDs: Set<String> = ["Ctrl", "Alt", "Cmd", "Fn"]

    /// How bright a key rests, by the only rule there is: **a letter is bright,
    /// everything else recedes.** Asked for on 2026-10-02 so that the thing
    /// actually aimed at while typing is the brightest thing on the keyboard.
    ///
    /// It has to be decided from the character the key *currently shows*, not
    /// from a list of keys: in the Russian layout `[`, `;`, `'`, `,` and `.`
    /// are the letters х, ж, э, б and ю, and a list would leave them dim while
    /// they carry letters. So it is recomputed on every layout change.
    /// Being compared on the device, 2026-10-09: 0.80 read easily but stood too
    /// close to a letter's 1.0, 0.72 was the midpoint, and this is 0.65 again for
    /// a second look at the original.
    /// How much dimmer a half-height key's icon rests than a whole key's.
    static let halfKeyDim: CGFloat = 0.88
    static let dimAlpha: CGFloat = 0.78   // 2026-10-24: 0.70 read too dark once the labels went a weight lighter
    /// Coloured icons carry their own colour through the dimming, and colour
    /// draws the eye on its own, so they rest a little lower than the grey ones
    /// they sit beside. Raised with `dimAlpha` on 2026-10-09: left at 0.5 while
    /// everything else went to 0.72, the right-hand column read as untouched and
    /// simply dark. The rule is the gap, not the number — keep one.
    static let coloredDimAlpha: CGFloat = 0.78
    /// The backtick key rests dim even while it carries the Russian yo, at the user's request
    /// 2026-11-01: it sits in the number row and reads as part of it. Decided
    /// by keycode, since by text it would be a letter like any other.
    static let dimKeyCodes: Set<CGKeyCode> = [50]
    static func restAlpha(forText text: String, keyCode: CGKeyCode? = nil) -> CGFloat {
        if let keyCode, dimKeyCodes.contains(keyCode) { return dimAlpha }
        // **One** letter, not letters. A label of several characters is always
        // the name of a service key — Esc, Tab, Caps, Home, Up, Down, End, Del
        // — and the first version of this rule left every one of them bright,
        // because "Esc" is spelt with letters too.
        guard text.count == 1, let c = text.first, c.isLetter else { return dimAlpha }
        return 1.0
    }

    private var activeModifiers: Set<String> = [] {
        didSet { holdArmedModifiers() }
    }

    /// ⌘ ⌥ ⌃ stay held in the system while they are armed, for clicks outside
    /// the keyboard (see `KeySender.holdModifiers`). A click on the keyboard
    /// lets them go while it lasts, so the key it presses gets only its own.
    private func holdArmedModifiers() {
        KeySender.holdModifiers(eventFlags(from: activeModifiers)
            .intersection([.maskCommand, .maskAlternate, .maskControl]))
    }
    private var modifierButtons: [String: [KeyButton]] = [:]
    private var langSwitchButtons: [KeyButton] = []
    /// The 九宫格 top-left 1/@# key. While a word is being composed it turns
    /// into the 分词 key; idle, it is the @# 符号页 key again.
    private var nineKeySegmentButton: KeyButton?
    /// The 九宫格's left column: symbols at rest, pinyin combinations while a
    /// word is being composed.
    private var nineKeyColumn: SymbolScrollColumn?

    /// Keys whose label follows the active layout, paired with their keycode.
    private var characterButtons: [(button: KeyButton, keyCode: CGKeyCode)] = []
    /// Keycode keys that are NOT character keys (never relabelled).
    private static let nonCharacterKeys: Set<String> = [
        "Space", "Return", "Tab", "Escape", "Backspace", "Delete",
        "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight",
        "Home", "End", "PageUp", "PageDown",
    ]

    // MARK: - Word prediction state
    private let suggestionBarSlots = 4
    /// Height of the candidate strip laid along the keyboard's top edge.
    private var suggestionRowHeight: CGFloat { (keyFontSizePrimary * 2.5).rounded() }
    private var suggestionPanel: NSPanel?
    private var clickMonitors: [Any] = []
    private var appActivation: NSObjectProtocol?
    /// The balloon currently shows saved phrases (from the list key) rather than word predictions.
    private var balloonIsGreetings = false
    /// How much of each candidate was already typed (lit in the strip):
    /// the 九宫格's digits are not part of the word, so its candidates are whole-bright.
    private var balloonPrefixLength = 0
    private var currentSuggestions: [String] = []
    /// The caption drawn above the candidates (the 九宫格 / 26-key pinyin line).
    /// Kept apart from `currentSuggestions` because a 九宫格 run that matches no
    /// word shows a caption alone — and that strip must still follow the
    /// keyboard like any other (otherwise it is left behind when the window is
    /// dragged from the keys: the "候选栏和键盘分开了" bug).
    private var balloonCaption = ""
    /// Whether a candidate strip is up: candidates, a lone caption, or both.
    private var isSuggestionStripUp: Bool { !currentSuggestions.isEmpty || !balloonCaption.isEmpty }
    /// The suggestions, decided in Core (`SuggestionSession`); keys go out
    /// through `KeySenderSink`.
    private lazy var session = SuggestionSession(sink: KeySenderSink())
    private var textTracker: TextTracker { session.tracker }

    /// The user's own words, learned from what is typed and suggested first.
    private let vocabularyStore = UserVocabularyStore(fileURL: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PadKeyboard/vocabulary.json"))
    private var vocabulary: UserVocabulary {
        get { session.vocabulary }
        set { session.vocabulary = newValue }
    }
    /// Which word the user writes after which (`NextWords`); saved with the
    /// vocabulary, on the same clock.
    private let nextWordsStore = JSONFileStore<NextWords>(fileURL: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PadKeyboard/next-words.json"))
    private var nextWords: NextWords {
        get { session.nextWords }
        set { session.nextWords = newValue }
    }
    private var vocabularySave: Timer?
    /// A suggestion was just picked with its space, and nothing that may move
    /// the caret has happened since — no key but Shift, Caps Lock, a modifier
    /// or the layout key, no click outside the keyboard window. The space is
    /// still right before the caret, so the next key may take it back
    /// (see `SmartSpace`).
    private var autoSpacePending = false
    /// Keys that leave the auto space pending: they do not touch the text.
    private static let keysKeepingAutoSpace = Set(["Shift", "CapsLock", "LangSwitch"]).union(modifierIDs)
    /// The input language the word being typed was begun in. A word ended by
    /// the layout key would otherwise be checked against the new language.
    private var wordLanguage: String?
    /// Not saved before it is loaded: a save then would overwrite the file
    /// with nothing.
    private var vocabularyLoaded = false
    private let speller = SpellCheckerPredictionEngine()

    // MARK: - Window state

    private let autosaveName   = "PadKeyboardMain"
    private let hasLaunchedKey = "PadKeyboard.hasLaunched"
    private var windowConfigured = false

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.wantsLayer = true
        view.layer?.backgroundColor = AppConfig.Colors.keyboardBg.darkCGColor
        let tracker = AppearanceTrackerView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        tracker.onChange = { [weak self] in self?.systemAppearanceDidChange() }
        view.addSubview(tracker)
        appearanceTracker = tracker
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        guard let window = view.window, !windowConfigured else { return }
        settings = settingsStore.load()
        // PadKeyboard: the tablet default is the 九宫格 layout. One-time switch
        // for installs still on the fork's earlier default (Standard Multilingual).
        if !UserDefaults.standard.bool(forKey: "padKeyboardNineKeyDefaultApplied") {
            UserDefaults.standard.set(true, forKey: "padKeyboardNineKeyDefaultApplied")
            if settings.activeLayoutID == KeyboardLayout.standardMultilingualID {
                settings.activeLayoutID = KeyboardLayout.nineKeyID
                settingsStore.save(settings)
            }
        }
        // The top bar now hosts both the tools and the candidate strip; raise
        // older installs that still carry the old 28 pt default.
        if !UserDefaults.standard.bool(forKey: "padKeyboardRaisedTopBarApplied") {
            UserDefaults.standard.set(true, forKey: "padKeyboardRaisedTopBarApplied")
            if settings.topBarHeight < 36 {
                settings.topBarHeight = 36
                settingsStore.save(settings)
            }
        }
        // The candidate strip is now two lines (a tiny pinyin line above the
        // words), so the top bar needs a little more room than the older 36 pt.
        if !UserDefaults.standard.bool(forKey: "padKeyboardTwoLineCandidatesApplied") {
            UserDefaults.standard.set(true, forKey: "padKeyboardTwoLineCandidatesApplied")
            if settings.topBarHeight < 44 {
                settings.topBarHeight = 44
                settingsStore.save(settings)
            }
        }
        AppConfig.Capture.hidden = settings.hideFromCapture
        window.sharingType = AppConfig.Capture.sharingType
        layoutStore.setAsideUnreadable()
        layout = layoutStore.layout(id: settings.activeLayoutID)
        vocabulary = vocabularyStore.load()
        vocabulary.forgetFaded()
        vocabularyLoaded = true
        nextWords = nextWordsStore.load() ?? NextWords()
        nextWords.forgetFaded()
        session.options = { [unowned self] in
            .init(showSuggestions: settings.showSuggestions, suggestNextWord: settings.suggestNextWord,
                  spaceAfterSuggestion: settings.spaceAfterSuggestion, slots: suggestionBarSlots)
        }
        session.systemSuggestions = { [unowned self] partial, limit in
            speller.language = InputSourceSwitcher.currentLanguageCode()
            return speller.suggestions(for: partial, limit: limit)
        }
        // A password must never be kept, let alone suggested.
        session.mayLearn = { [unowned self] in settings.learnWords && !KeySender.isSecretInput() }
        session.isOwnWord = { [unowned self] word in
            // The language the word was typed in — not the current one, which
            // the layout key may just have changed.
            speller.language = wordLanguage ?? InputSourceSwitcher.currentLanguageCode()
            return UserVocabulary.isOwnWord(word, knownToSystem: speller.knows(word))
        }
        session.onLearned = { [weak self] in self?.scheduleVocabularySave() }
        let themePref = themePreference
        window.appearance = themePref.windowAppearance
        AppConfig.Colors.theme = themePref.resolved(for: window.effectiveAppearance)
        view.layer?.backgroundColor = AppConfig.Colors.keyboardBg.darkCGColor   // theme now known
        scale = CGFloat(settings.scale)   // windowConfigured still false -> just stores
        windowConfigured = true

        window.backgroundColor = AppConfig.Colors.statusBarBg.darkResolved
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]

        // Non-activating panel: clicking keys must not steal focus from
        // the app the user is typing into.
        if let panel = window as? NSPanel {
            panel.styleMask.insert(.nonactivatingPanel)
            panel.isFloatingPanel = true
            panel.becomesKeyOnlyIfNeeded = true
        }

        // After the panel block, never before it: `isFloatingPanel` sets the level
        // to `.floating` as a side effect, so a level set earlier is thrown away.
        // Measured on 2026-10-04 — the window was living at 3 while this file
        // asked for 1000, which is why the Applications window covered the keys.
        window.level = AppConfig.Levels.keyboard

        if AppConfig.useCustomTitleBar {
            // Expand content into title bar zone so CustomStatusBar can sit there
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.title = ""
            [NSWindow.ButtonType.closeButton,
             NSWindow.ButtonType.miniaturizeButton,
             NSWindow.ButtonType.zoomButton].forEach {
                window.standardWindowButton($0)?.isHidden = true
            }
        } else {
            window.titlebarAppearsTransparent = true
            window.title = "PadKeyboard"
            window.standardWindowButton(.zoomButton)?.isEnabled = false
        }

        window.setFrameAutosaveName(autosaveName)
        // setContentSize enforces the scale-based size on every launch.
        // Autosave persists position only (size is always derived from scale).
        let size = keyboardSize
        window.setContentSize(size)
        setupResizeHandles()
        buildKeyboard()
        refreshForCurrentLayout()
        if !clipboardStarted {
            clipboardStarted = true
            clipboardStore.onChange = { [weak self] items in
                guard let self, self.activeAreaPanel == .clipboard,
                      let panel = self.areaPanelView as? ClipboardPanelView else { return }
                panel.setItems(items)
            }
            clipboardStore.start()
        }
        observeInputSourceChanges()
        observeKeyboardMove()
        installClickDismissMonitors()

        if !UserDefaults.standard.bool(forKey: hasLaunchedKey) {
            UserDefaults.standard.set(true, forKey: hasLaunchedKey)
            window.center()
        }
    }

    // MARK: - Keyboard layout

    /// An icon as a key's glyph and its resting brightness: an SF Symbol in
    /// the tint, or a bundled image — its own colours if the key keeps them.
    private func iconFace(_ name: String, key: Key, symbolSize: CGFloat, tint: NSColor) -> (NSView, CGFloat)? {
        if let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: symbolSize * key.fontScale, weight: .regular)
            let iv = NSImageView()
            iv.image = sym.withSymbolConfiguration(cfg)
            iv.contentTintColor = tint
            return (iv, Self.dimAlpha)
        }
        guard let asset = NSImage(named: name) else { return nil }
        let h = keyHeight * (key.colored ? 0.55 : 0.4) * key.fontScale
        let sized = (asset.copy() as! NSImage)
        sized.isTemplate = !key.colored          // colored assets keep their own colors
        sized.size = NSSize(width: h * asset.size.width / max(asset.size.height, 1), height: h)
        let iv = NSImageView()
        iv.image = sized
        iv.contentTintColor = tint
        return (iv, key.colored ? Self.coloredDimAlpha : Self.dimAlpha)
    }

    /// Keys with a second icon now showing it, by `KeyButton.place`.
    private var flippedKeys: Set<String> = []

    /// A key with a second icon shows the other one: started, then stopped.
    private func flipFace(_ button: KeyButton) {
        guard let faces = button.faces else { return }
        let showSecond = !flippedKeys.contains(button.place)
        if showSecond { flippedKeys.insert(button.place) } else { flippedKeys.remove(button.place) }
        let face = showSecond ? faces.second : faces.first
        button.installGlyph(face.0, restAlpha: face.1)
    }

    private func buildKeyboard() {
        // Keep the four corner resize handles: a drag in progress is owned by
        // one of them, so removing it would cut the gesture off mid-resize.
        // The appearance tracker stays too: it only watches for system
        // light/dark changes for the 跟随系统 theme.
        view.subviews.forEach {
            if !($0 is CornerResizeHandle), !($0 is AppearanceTrackerView) {
                $0.removeFromSuperview()
            }
        }
        shiftButtons = []
        capsButtons = []
        modifierButtons = [:]
        fnLabelButtons = []
        activeModifiers = []
        langSwitchButtons = []
        nineKeySegmentButton = nil
        nineKeyColumn = nil
        characterButtons = []
        actionsByID = [:]
        areaPanelView = nil

        let size       = keyboardSize  // compute once
        let symbolSize = keyFontSizePrimary * 0.85

        if settings.bottomBarShow {
            let handle = DragHandle(frame: NSRect(x: 0, y: 0, width: size.width, height: dragBarHeight))
            handle.zoom = zoom
            view.addSubview(handle)
        }

        if AppConfig.useCustomTitleBar && settings.topBarShow {
            let statusBar = CustomStatusBar(frame: NSRect(
                x: 0,
                y: size.height - customStatusBarHeight,
                width: size.width,
                height: customStatusBarHeight
            ))
            statusBar.zoom = zoom
            statusBar.setChineseLayout(isChineseSideLayout ? layout.id : currentChineseLayoutID)
            statusBar.setActiveTool(activePanelTool)
            statusBar.setToolOrder(settings.toolOrder)
            statusBar.onOpenSettings = { (NSApp.delegate as? AppDelegate)?.openSettings() }
            statusBar.onOpenKeyboardMenu = { [weak self] in self?.toggleAreaPanel(.keyboard) }
            statusBar.onOpenEmoji = { [weak self] in self?.toggleAreaPanel(.emoji) }
            statusBar.onOpenAppSwitcher = { [weak self] in
                guard let self else { return }
                self.closeAreaPanel()
                self.appSwitcher.toggle(settings: self.settings, scale: self.scale, over: self.view.window)
            }
            statusBar.onOpenClipboard = { [weak self] in self?.toggleAreaPanel(.clipboard) }
            statusBar.onReorder = { [weak self] order in
                guard let self else { return }
                self.settings.toolOrder = order
                self.settingsStore.save(self.settings)
            }
            statusBar.isHidden = !isSuggestionStripUp
            view.addSubview(statusBar)
        }

        for (rowIndex, row) in allRows.enumerated() {
            let flippedRow = allRows.count - 1 - rowIndex
            let y = dragBarHeight + padding + CGFloat(flippedRow) * (keyHeight + rowSpacing)

            // Where each key stands — at the left, centred or stretched, as
            // the layout says (`placements(inRow:)`, shared with the editor).
            let places = drawLayout.placements(inRow: rowIndex)

            for (keyIndex, key) in row.enumerated() {
                let x = padding + CGFloat(places[keyIndex].x) * scale
                let w = CGFloat(places[keyIndex].width) * scale
                if key.isSpacer { continue }   // empty gap, no button
                // A half-height key: the top or bottom half of the row, the
                // row gap between the halves.
                var frame = NSRect(x: x, y: y, width: w, height: keyHeight)
                if let half = key.half {
                    let span = half.span(rowHeight: Double(keyHeight), gap: Double(rowSpacing))
                    frame.size.height = CGFloat(span.height)
                    frame.origin.y = y + keyHeight - CGFloat(span.fromTop + span.height)   // the window counts from below
                }
                // A tall key (九宫格's 搜索) stands over its row and the one below.
                // AppKit's y grows upwards here, so the extra height has to
                // come off the origin to extend towards the lower rows.
                if key.rowSpan > 1 {
                    let extra = (keyHeight + rowSpacing) * CGFloat(key.rowSpan - 1)
                    frame.size.height = keyHeight + extra
                    frame.origin.y -= extra
                }
                let btn = KeyButton(frame: frame)
                btn.identifier = NSUserInterfaceItemIdentifier(key.id)
                // A coloured key without an icon (搜索, ← 返回) is a green accent key.
                if key.colored, key.image == nil { btn.normalColorOverride = AppConfig.Colors.keyAccent }
                if let action = key.action { actionsByID[key.id] = action }
                if let action = key.action, let label = FnLayer.label(for: action) {
                    fnLabelButtons.append((btn, label))
                }
                btn.target     = self
                btn.action     = #selector(keyPressed(_:))
                btn.movesWindowOnDrag = settings.dragToMove   // drag a key to move the keyboard
                // Finger slop grows with the keyboard zoom (4 pt at 50%, 8 pt at
                // 100%, 12.8 pt at 160%) — a fixed 4 pt turned fast taps on the
                // stretched 九宫格 keys into window drags (issue #1).
                btn.dragThreshold = max(4, 8 * zoom)
                // Backspace: hold 0.45 s, then slide up at least this far to
                // clear the whole input field (scaled with the keyboard).
                btn.clearSlideDistance = max(60, 72 * zoom)
                if key.id == "Backspace" {
                    // The delete key no longer drags the window on every layout:
                    // its press belongs to the clear gesture alone.
                    btn.movesWindowOnDrag = false
                    btn.onClearAll = { [weak self] in self?.clearFocusedInput() }
                }

                let keyTint: NSColor = key.colored ? .white : AppConfig.Colors.keyText
                if let imageName = key.image,
                   let face = iconFace(imageName, key: key, symbolSize: symbolSize, tint: keyTint) {
                    // The small arrows of a half-height key rest dimmer: drawn
                    // as brightly as a whole key's icon they glared (the user's
                    // call, 2026-11-16).
                    btn.installGlyph(face.0, restAlpha: key.half != nil ? face.1 * Self.halfKeyDim : face.1)
                    if let second = key.secondImage,
                       let other = iconFace(second, key: key, symbolSize: symbolSize, tint: keyTint) {
                        btn.faces = (face, other)
                        btn.place = "\(rowIndex):\(keyIndex):\(imageName):\(second)"
                        if flippedKeys.contains(btn.place) { btn.installGlyph(other.0, restAlpha: other.1) }
                    }
                } else {
                    // Single letters look heavier than digits at the same weight (more ink),
                    // so give the letter keys a lighter weight to match the number row.
                    //
                    // A service label is a *word* — Esc, Tab, Caps, Home, Up, Down, End, Del —
                    // and a word carries far more ink than the single character the `.medium`
                    // weight was chosen to even out. Measured on 2026-10-09: all the dim labels
                    // sit at the same 195 of 255 against a letter's 255, so the heaviness the
                    // user was seeing came from the stroke, not the brightness. Words went back
                    // to `.regular`; digits kept `.medium`, which is what it was for.
                    //
                    // 2026-10-24: the whole scale stepped one weight lighter at the user's
                    // request — letters `.light`, digits and symbols `.regular` — and the
                    // service words one step lighter still, `.thin`, so they recede most.
                    //
                    // 2026-11-01: digits went to `.light` with the letters. At `.regular` their
                    // heavier stroke made up for the dimming — measured at 210 of 255 against a
                    // letter's 255, yet read as just as bright — so the dim did not show.
                    let isLetter = key.id.count == 1 && (key.id.first?.isLetter ?? false)
                    let isDigit = key.id.count == 1 && (key.id.first?.isNumber ?? false)
                    let isWord = key.title.count > 1
                    let font = NSFont.systemFont(ofSize: keyFontSizePrimary * key.fontScale * 1.1,
                                                 weight: isWord ? .thin : (isLetter || isDigit ? .light : .regular))
                    // Every text key is a glyph key, not only the dimmed ones:
                    // the brightness has to be able to change when the layout
                    // does, and only a glyph's can.
                    let label = NSTextField(labelWithString: key.title)
                    label.font = font
                    label.textColor = keyTint
                    label.alignment = .center
                    btn.installGlyph(label, restAlpha: Self.restAlpha(
                        forText: key.title,
                        keyCode: key.fixed ? nil : KeySender.keyCode(for: key.id)))
                }

                // Secondary symbol drawn in top-right corner via KeyButton.draw()
                if let secondary = key.secondary {
                    btn.secondaryText     = secondary
                    btn.secondaryFontSize = keyFontSizeSecondary
                    btn.shiftedChar       = secondary
                }

                if key.id == "Shift" {
                    btn.setButtonType(.toggle)
                    if let altImg = NSImage(systemSymbolName: "shift.fill",
                                           accessibilityDescription: nil) {
                        let cfg = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
                        btn.alternateImage = altImg.withSymbolConfiguration(cfg)
                    }
                    btn.isActive = isCapsLockOn || isShifted
                    if isCapsLockOn { btn.activeColorOverride = AppConfig.Colors.keyAccent }
                    shiftButtons.append(btn)
                }

                if key.id == "CapsLock" {
                    btn.isActive = isCapsLockOn   // stays highlighted while Caps is on
                    capsButtons.append(btn)
                }

                if Self.modifierIDs.contains(key.id) {
                    modifierButtons[key.id, default: []].append(btn)
                }

                if key.id == "LangSwitch" {
                    langSwitchButtons.append(btn)
                }
                if drawLayout.id == KeyboardLayout.nineKeyID,
                   key.id == Command.symbolPage.rawValue, key.title == "@#" {
                    nineKeySegmentButton = btn
                }
                btn.phrases = key.phrases

                if key.fixed {
                    // Fixed keys always type their own literal and never relabel.
                    btn.literalChar = key.id
                } else if let code = KeySender.keyCode(for: key.id),
                          !Self.nonCharacterKeys.contains(key.id) {
                    characterButtons.append((btn, code))
                }

                view.addSubview(btn)
            }
        }

        // The 123 page and the 九宫格 keep their left three rows empty for a
        // vertically scrollable symbol column: drag/scroll it to pick from the
        // ten-plus symbols, tap one to type it. Sits over the keys, added last.
        if (layout.id == KeyboardLayout.numberPageID || layout.id == KeyboardLayout.nineKeyID),
           allRows.count >= 3,
           let first = drawLayout.placements(inRow: 0).first,
           let last = drawLayout.placements(inRow: 2).first {
            let x = padding + CGFloat(first.x) * scale
            let w = CGFloat(first.width) * scale
            let topY = dragBarHeight + padding + CGFloat(allRows.count - 1) * (keyHeight + rowSpacing) + keyHeight
            let bottomY = dragBarHeight + padding + CGFloat(allRows.count - 3) * (keyHeight + rowSpacing)
            let frame = NSRect(x: x, y: bottomY, width: w, height: topY - bottomY)
            let symbols = layout.id == KeyboardLayout.numberPageID
                ? currentNumberPageSymbols
                : currentNineKeySymbols
            let strip = SymbolScrollColumn(frame: frame, symbols: symbols, visibleRows: 3,
                                           fontSize: keyFontSizePrimary * 0.8)
            strip.identifier = NSUserInterfaceItemIdentifier("SymbolScrollColumn")
            if layout.id == KeyboardLayout.nineKeyID {
                nineKeyColumn = strip
                strip.onSelect = { [weak self] item in self?.nineKeyColumnTapped(item) }
                updateNineKeyColumn(offer: nineKeySession.offer())
            } else {
                strip.onSelect = { [weak self] symbol in self?.insertSymbolFromStrip(symbol) }
            }
            view.addSubview(strip)
        }
        layoutResizeHandles(size: size)
        if activeAreaPanel != nil { installAreaPanel() }
        updateCompactLanguageSwitchFace()
        updateNineKeySegmentFace()
    }

    /// A tap in the 九宫格's left column: while composing it picks one of the
    /// pinyin combinations and filters the candidate strip; at rest it types
    /// the symbol as before.
    private func nineKeyColumnTapped(_ item: String) {
        // While composing, a tap that matches a reading pins that syllable and
        // moves on; anything else (symbols at rest, a stale item) types as usual.
        if nineKeySession.isComposing, nineKeySession.selectReading(item) {
            refreshNineKeyCandidates()
        } else {
            insertSymbolFromStrip(item)
        }
    }

    /// Keep the 九宫格's left column in step with the session: pinyin
    /// combinations while composing (the picked one highlighted), symbols at
    /// rest. Up to five short rows fit the same three-row frame so all
    /// readings of a syllable — `68` has mu, nu, nv, ou — are visible.
    private func updateNineKeyColumn(offer: T9Offer) {
        guard isNineKeyLayout, let column = nineKeyColumn else { return }
        // Symbols at rest; the next-syllable readings while composing — but only
        // while there is a real choice left. Once every syllable is pinned (or
        // the digits have no reading), the column falls back to symbols.
        guard nineKeySession.isComposing, !offer.readings.isEmpty else {
            column.setItems(currentNineKeySymbols, selectedIndex: nil, rowsPerPage: 3)
            return
        }
        let readings = offer.readings
        let rows = readings.count <= 3 ? 3 : min(max(readings.count, 4), 5)
        column.setItems(readings, selectedIndex: nil, rowsPerPage: rows)
    }

    /// Type a symbol picked from the scrollable left-hand column. On the
    /// 九宫格 a composing pinyin is committed first, like the punctuation keys.
    private func insertSymbolFromStrip(_ symbol: String) {
        if isNineKeyLayout {
            _ = nineKeySession.handle(.commitThen(symbol))
            refreshNineKeyCandidates()
        } else {
            autoSpacePending = false
            KeySender.sendText(symbol)
            refreshSuggestions()
        }
    }

    // MARK: - Full-keyboard-area panels (keyboard / emoji / clipboard)

    private var activePanelTool: CustomStatusBar.Tool? {
        switch activeAreaPanel {
        case .keyboard:  return .keyboard
        case .emoji:     return .emoji
        case .clipboard: return .clipboard
        case .none:      return nil
        }
    }

    private func areaPanelFrame() -> NSRect {
        let size = keyboardSize
        let topHeight = (AppConfig.useCustomTitleBar && settings.topBarShow) ? customStatusBarHeight : 0
        return NSRect(x: 0, y: dragBarHeight, width: size.width,
                      height: max(0, size.height - dragBarHeight - topHeight))
    }

    private func updateStatusBarTool() {
        view.subviews.compactMap { $0 as? CustomStatusBar }.first?.setActiveTool(activePanelTool)
    }

    /// End icon-reorder (jiggle) mode on the top bar, if it is active.
    private func stopJiggle() {
        view.subviews.compactMap { $0 as? CustomStatusBar }.first?.stopJiggle()
    }

    private func toggleAreaPanel(_ kind: KeyboardAreaPanelKind) {
        if activeAreaPanel == kind { closeAreaPanel() } else { openAreaPanel(kind) }
    }

    private func openAreaPanel(_ kind: KeyboardAreaPanelKind) {
        activeAreaPanel = kind
        installAreaPanel()
    }

    private func closeAreaPanel() {
        activeAreaPanel = nil
        areaPanelView?.removeFromSuperview()
        areaPanelView = nil
        updateStatusBarTool()
    }

    private func installAreaPanel() {
        areaPanelView?.removeFromSuperview()
        areaPanelView = nil
        guard let kind = activeAreaPanel else {
            updateStatusBarTool()
            return
        }
        let frame = areaPanelFrame()
        let panel: AreaPanelView
        switch kind {
        case .keyboard:
            let chooser = KeyboardTypePanelView(frame: frame,
                                                selectedID: currentChineseLayoutID)
            chooser.onSelect = { [weak self] id in
                guard let self else { return }
                self.activeAreaPanel = nil
                self.areaPanelView = nil
                self.chooseChineseLayout(id)
            }
            panel = chooser
        case .emoji:
            let emoji = EmojiPanelView(frame: frame)
            emoji.onSelect = { [weak self] text in
                self?.insertAreaPanelText(text, close: false)
            }
            panel = emoji
        case .clipboard:
            let clip = ClipboardPanelView(frame: frame,
                                          items: clipboardStore.items,
                                          phrases: settings.savedPhrases)
            clip.onClose = { [weak self] in self?.closeAreaPanel() }
            clip.onInsert = { [weak self] text in
                self?.insertAreaPanelText(text, close: true)
            }
            clip.onDeleteClipboard = { [weak self] index in
                self?.clipboardStore.remove(at: index) ?? []
            }
            clip.onClearClipboard = { [weak self] in
                self?.clipboardStore.clear() ?? []
            }
            clip.onDeletePhrases = { [weak self] index in
                guard let self else { return [] }
                var list = self.settings.savedPhrases
                guard list.indices.contains(index) else { return list }
                list.remove(at: index)
                self.applySavedPhrases(list)
                return list
            }
            clip.onClearPhrases = { [weak self] in
                guard let self else { return [] }
                self.applySavedPhrases([])
                return []
            }
            clip.onAddPhrase = { [weak self] text in
                guard let self else { return [] }
                var list = self.settings.savedPhrases
                if !list.contains(text) { list.insert(text, at: 0) }
                self.applySavedPhrases(list)
                return list
            }
            panel = clip
        }
        panel.frame = frame
        panel.autoresizingMask = [.width, .height]
        view.addSubview(panel)
        areaPanelView = panel
        updateStatusBarTool()
    }

    private func insertAreaPanelText(_ text: String, close: Bool) {
        if nineKeySession.isComposing || pinyinSession.isComposing {
            resetComposingInput()
        }
        autoSpacePending = false
        KeySender.sendText(text)
        refreshSuggestions()
        if close { closeAreaPanel() }
    }

    // MARK: - Context menu

    override func rightMouseDown(with event: NSEvent) {
        if let menu = (NSApp.delegate as? AppDelegate)?.makeContextMenu() {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
    }

    // MARK: - Actions

    @objc private func keyPressed(_ sender: NSButton) {
        // Whatever the key did, ⌘ ⌥ ⌃ are held again if they are still armed.
        defer { holdArmedModifiers() }
        // Ignore the stray click a head tracker emits at the end of a drag that just moved the window.
        if Date().timeIntervalSince(KeyButton.lastWindowDragEnd) < Double(settings.dragCooldownMs) / 1000 { return }
        // A real key press is a tap in the input area: it ends icon reorder mode.
        stopJiggle()

        guard let key = sender.identifier?.rawValue else {
            assertionFailure("Key button missing identifier — fix buildKeyboard()")
            return
        }
        if key != "Shift" { lastShiftTapTime = 0 }
        if let button = sender as? KeyButton { flipFace(button) }

        // The 九宫格 and 26-key pinyin layouts type Chinese themselves: key
        // sequences build pinyin and the candidate balloon picks the word.
        // While composing, the top-left 1/@# key is the 分词 divider (the
        // bottom-left 符号 key keeps opening the symbol page).
        if isNineKeyLayout, sender === nineKeySegmentButton, nineKeySession.isComposing {
            _ = nineKeySession.handle(.segment)
            refreshNineKeyCandidates()
            return
        }
        if isNineKeyLayout, handleNineKey(key) { return }
        if isPinyin26Layout, handlePinyinKey(key) { return }

        // Taken here, before any key returns early: AppSwitcher, Hi, Translate
        // and the rest may move the caret or the focus, and then the space is
        // no longer the character before it.
        // ↑ ↓ and Return choose among the suggestions while they are up.
        if pressFnVariant(of: key) { return }
        if handleSuggestionKey(key) { return }

        let autoSpaceWasPending = autoSpacePending
        if (sender as? KeyButton)?.literalChar != nil || !Self.keysKeepingAutoSpace.contains(key) {
            autoSpacePending = false
        }

        // A key that types text types it, whatever the text: "Hi", "Shift" or
        // "Translate" on a layout's Type Text key are words to type, not the
        // keyboard's commands of the same name.
        let literal = (sender as? KeyButton)?.literalChar
        if literal == nil, performCommand(key, sender: sender) { return }

        let smartSpace = autoSpaceWasPending
            ? takeBackAutoSpace(for: key, literal: (sender as? KeyButton)?.literalChar) : .none
        defer { if smartSpace == .moveSpaceAfter { KeySender.sendText(" ") } }

        // Fixed keys (top-row punctuation) type their literal, independent of
        // layout. A modifier makes a one-character one a chord (⌘= zooms), as
        // before; longer text is typed as text, the modifier dropped.
        if let literal, activeModifiers.isEmpty || literal.count > 1 {
            KeySender.sendText(literal)
            literal.forEach { track($0) }
            clearOneShotModifiers()
            refreshSuggestions()
            return
        }

        let modifierFlags = eventFlags(from: activeModifiers)
        // Caps Lock uppercases letters only (Caps XOR Shift), like the real key.
        let isLetter = key.count == 1 && (key.first?.isLetter ?? false)
        let effectiveShift = isLetter ? (isShifted != isCapsLockOn) : isShifted

        KeySender.send(key, shifted: effectiveShift, modifiers: modifierFlags)
        updateTextTracker(key: key, shifted: effectiveShift, hasModifiers: !modifierFlags.isEmpty)

        // One-shot: reset Shift and modifiers after any real keystroke.
        if isShifted { isShifted = false }
        if !activeModifiers.isEmpty {
            activeModifiers.removeAll()
            updateModifierHighlights()
        }
        refreshSuggestions()
    }

    /// One of the user's Shortcuts, by `shortcuts run`, off the main thread.
    private static func runShortcut(_ name: String) {
        guard !name.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["run", name]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    NSLog("PadKeyboard: shortcut \u{201C}%@\u{201D} failed (status %d)", name, process.terminationStatus)
                }
            } catch {
                NSLog("PadKeyboard: shortcut could not start: %@", error.localizedDescription)
            }
        }
    }

    /// A key's AppleScript, by `osascript`, off the main thread: a script that
    /// waits (a dialog, an app slow to answer) must not freeze the keyboard.
    /// What it reports back is not shown; errors go to the log.
    private static func runAppleScript(_ source: String) {
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", source]
            let errors = Pipe()
            process.standardError = errors
            process.standardOutput = FileHandle.nullDevice
            do {
                try process.run()
                // Read to the end before waiting: a script that writes more
                // than the pipe holds would otherwise wait on it for ever.
                let output = errors.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    NSLog("PadKeyboard: AppleScript failed: %@", String(decoding: output, as: UTF8.self))
                }
            } catch {
                NSLog("PadKeyboard: AppleScript could not start: %@", error.localizedDescription)
            }
        }
    }

    /// The keys that are commands rather than keystrokes: done here, and true;
    /// false for a key that types. Never asked about a key that types text
    /// (`literalChar`), whose text may be a command's name.
    private func performCommand(_ key: String, sender: NSButton) -> Bool {
        if key == "Shift" {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastShiftTapTime <= Self.doubleTapShiftInterval {
                // Quick double tap: toggle Caps Lock, drop the one-shot Shift.
                lastShiftTapTime = 0
                sender.state = .off
                isShifted = false
                toggleCapsLock()
            } else {
                lastShiftTapTime = now
                isShifted = sender.state == .on
            }
            return true
        }

        if Self.modifierIDs.contains(key) {
            if activeModifiers.contains(key) { activeModifiers.remove(key) }
            else { activeModifiers.insert(key) }
            updateModifierHighlights()
            return true
        }

        if key == "LangSwitch" {
            // 平板式的中/英切换：当前中文拼音键盘（九宫格或 26 键拼音，及符号/123 页）
            // ⇄ 26 键英文，窗口大小不变；切回中文时回到上次选的中文键盘。
            if isChineseSideLayout {
                InputSourceSwitcher.selectEnglishLayout()
                switchLayout(to: KeyboardLayout.standardMultilingualID)
                return true
            }
            if isQwertyPairLayout {
                switchLayout(to: currentChineseLayoutID)
                return true
            }
            InputSourceSwitcher.selectNext()
            refreshForCurrentLayout()
            return true
        }

        // 符号 / 123 页：翻页与返回（窗口大小不变）。
        if key == Command.symbolPage.rawValue { openPage(KeyboardLayout.symbolKeyID); return true }
        if key == Command.numberPage.rawValue { openPage(KeyboardLayout.numberPageID); return true }
        if key == Command.returnFromPage.rawValue {
            let back = pageReturnLayoutID ?? KeyboardLayout.nineKeyID
            pageReturnLayoutID = nil
            switchLayout(to: back)
            return true
        }

        // 重输：清空还没上屏的拼音与候选栏（九宫格上由 handleNineKey 先接走）。
        if key == Command.clearComposing.rawValue { resetComposingInput(); return true }
        // 自定义布局里的 😊 键：打开表情面板，点一下直接上屏。
        if key == Command.emoji.rawValue { openAreaPanel(.emoji); return true }

        if key == "HideKeyboard" {
            (NSApp.delegate as? AppDelegate)?.hideKeyboard()
            return true
        }

        if key == "Screenshot" {
            // Out of the way first: the keyboard covers half the screen, and
            // what is being photographed is almost never the keyboard. Then
            // the system's own capture panel, which offers the whole screen, a
            // window or a region — all of them a click, none of them a drag.
            // Hidden from capture or not, the keyboard steps aside: it sits
            // above the capture screen and would cover its bar and the windows
            // to pick. It comes back when the capture is over.
            let app = NSApp.delegate as? AppDelegate
            app?.hideKeyboard()
            // After the window has actually gone, or it is in the picture.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                KeySender.send("Screenshot")
                app?.restoreKeyboardAfterScreenshot()
            }
            return true
        }

        if key == "Blank" { return true }   // empty placeholder key — does nothing

        if key == "CapsLock" {
            toggleCapsLock()
            return true
        }

        if key == "ResizeWidth" {
            if activeModifiers.contains("Ctrl") {
                moveFrontWindowHorizontally(byFraction: -0.1)   // Ctrl+⇄ = move window left
            } else if activeModifiers.contains("Cmd") {
                moveFrontWindowHorizontally(byFraction: 0.1)    // Cmd+⇄ = move window right
            } else {
                let pct = resizeWidthPercents[resizeWidthIdx % resizeWidthPercents.count]
                resizeWidthIdx += 1
                applyFrontWindow(widthPct: pct, heightPct: nil)
            }
            clearOneShotModifiers()
            return true
        }
        if key == "ResizeHeight" {
            if activeModifiers.contains("Ctrl") {
                moveFrontWindowVertically(byFraction: 0.05)     // Ctrl+↕ = move window down
            } else if activeModifiers.contains("Cmd") {
                moveFrontWindowVertically(byFraction: -0.05)    // Cmd+↕ = move window up
            } else {
                let pct = resizeHeightPercents[resizeHeightIdx % resizeHeightPercents.count]
                resizeHeightIdx += 1
                applyFrontWindow(widthPct: nil, heightPct: pct)
            }
            clearOneShotModifiers()
            return true
        }

        if key == "Hi" {
            // This key's own phrases — keys may each have their own list.
            greetingPhrases = (sender as? KeyButton)?.phrases ?? settings.savedPhrases
            showGreetings()
            return true
        }

        if key == Command.nextLayout.rawValue { switchToNextLayout(); return true }
        if key == Command.chooseLayout.rawValue { chooseLayout(from: sender); return true }
        if key == Command.openSettings.rawValue {
            (NSApp.delegate as? AppDelegate)?.openSettings()
            return true
        }

        // Actions that carry what they do: an app to open, a script to run,
        // chords to press in turn.
        switch actionsByID[key] {
        case .openApp(let path)?:
            // "~/Applications/…" in a file written by hand means the home folder.
            let full = (path as NSString).expandingTildeInPath
            if !path.isEmpty, !NSWorkspace.shared.open(URL(fileURLWithPath: full)) {
                NSLog("PadKeyboard: could not open %@", full)
            }
            return true
        case .appleScript(let source)?:
            Self.runAppleScript(source)
            return true
        case .runShortcut(let name)?:
            Self.runShortcut(name)
            return true
        case .keySequence(let chords)?:
            // Pressed as written: an armed ⇧ or ⌘ is not added to each of
            // them (it would turn Tab, Tab into ⌘Tab, ⌘Tab); it is let go.
            for chord in chords { KeySender.sendShortcut(chord, adding: []) }
            textTracker.discard()
            clearOneShotModifiers()
            refreshSuggestions()
            return true
        default:
            break
        }

        // A chord written into a layout that the keyboard has no key id for.
        // It ends the word, which it may have deleted (⌥⌫, ⌘Z): dropped
        // uncounted, and the suggestions for it go with it.
        if case .shortcut(let chord)? = actionsByID[key], Shortcut.named(key) == nil {
            KeySender.sendShortcut(chord, adding: eventFlags(from: activeModifiers))
            textTracker.discard()
            clearOneShotModifiers()
            refreshSuggestions()
            return true
        }

        if key == Command.spotlight.rawValue {
            KeySender.sendShortcut(Shortcut(keyCode: 49, modifiers: [.command]), adding: [])   // ⌘Space
            clearOneShotModifiers()
            return true
        }
        if key == Command.launchpad.rawValue {
            // Launchpad became "Apps" in macOS 26; whichever this Mac has.
            let apps = URL(fileURLWithPath: "/System/Applications/Apps.app")
            let launchpad = URL(fileURLWithPath: "/System/Applications/Launchpad.app")
            NSWorkspace.shared.open(FileManager.default.fileExists(atPath: apps.path) ? apps : launchpad)
            return true
        }

        if key == Command.missionControl.rawValue {
            // The app itself, which does not depend on the ⌃↑ shortcut being
            // left as it ships.
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
            return true
        }

        if key == "AppSwitcher" {
            appSwitcher.toggle(settings: settings, scale: scale, over: view.window)
            return true
        }

        if key == "Translate" {
            translateSelection()
            return true
        }

        return false
    }

    // MARK: - Window resize (cycle the frontmost window through preset sizes via Accessibility)

    // One button cycles width, the other height (each keeps the other dimension), then
    // recenters horizontally with the top edge 5% down from the visible area.
    private let resizeWidthPercents:  [CGFloat] = [1.0, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3]
    private let resizeHeightPercents: [CGFloat] = [1.0, 0.9, 0.8, 0.7, 0.6, 0.5]
    private var resizeWidthIdx = 0
    private var resizeHeightIdx = 0

    /// Resize the frontmost window: set width and/or height as a fraction of the screen's
    /// visible frame; the unchanged dimension keeps the window's current size.
    private func applyFrontWindow(widthPct: CGFloat?, heightPct: CGFloat?) {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let axWindow = winRef, CFGetTypeID(axWindow) == AXUIElementGetTypeID()
        else { return }
        let window = axWindow as! AXUIElement

        guard let screen = NSScreen.main, let primaryH = NSScreen.screens.first?.frame.height else { return }
        let vf = screen.visibleFrame

        // Current size, so we can keep the dimension that isn't being changed.
        var curSize = CGSize.zero
        var curSizeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &curSizeRef) == .success,
           let v = curSizeRef { AXValueGetValue(v as! AXValue, .cgSize, &curSize) }

        let w = widthPct.map  { $0 * vf.width }  ?? (curSize.width  > 0 ? curSize.width  : vf.width)
        let h = heightPct.map { $0 * vf.height } ?? (curSize.height > 0 ? curSize.height : vf.height)
        // Full-height windows sit flush at the top; shorter ones drop 5% down.
        let topGap = h >= vf.height - 0.5 ? 0 : vf.height * 0.05
        let rect = NSRect(x: vf.midX - w / 2, y: vf.maxY - topGap - h, width: w, height: h)

        // AppKit (bottom-left, primary-relative) -> Accessibility (top-left of primary display).
        var pos = CGPoint(x: rect.origin.x, y: primaryH - (rect.origin.y + rect.height))
        var size = CGSize(width: rect.width, height: rect.height)
        if let sizeVal = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal) }
        if let posVal  = AXValueCreate(.cgPoint, &pos) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal) }
        if let sizeVal = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal) }
    }

    /// Caps Lock mode: while on, letters type and display uppercase until toggled off.
    /// Implemented internally (applying Shift to letters) rather than via the system
    /// Caps Lock, which macOS restricts from being set programmatically.
    private var isCapsLockOn = false {
        didSet {
            capsButtons.forEach { $0.isActive = isCapsLockOn }
            shiftButtons.forEach {
                $0.isActive = isCapsLockOn || isShifted
                $0.activeColorOverride = isCapsLockOn ? AppConfig.Colors.keyAccent : nil
            }
            relabelForCurrentLayout()
        }
    }
    private var capsButtons: [KeyButton] = []

    private func toggleCapsLock() { isCapsLockOn.toggle() }

    /// Reset the one-shot Shift / modifier state (used by keys that return early).
    private func clearOneShotModifiers() {
        lastShiftTapTime = 0
        if isShifted { isShifted = false }
        if !activeModifiers.isEmpty { activeModifiers.removeAll(); updateModifierHighlights() }
    }

    /// Move the frontmost window horizontally by a fraction of the screen width,
    /// wrapping around the edge; size and vertical position stay put.
    private func moveFrontWindowHorizontally(byFraction f: CGFloat) {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let axWindow = winRef, CFGetTypeID(axWindow) == AXUIElementGetTypeID() else { return }
        let window = axWindow as! AXUIElement
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame

        var pos = CGPoint.zero, size = CGSize.zero
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
           let v = posRef { AXValueGetValue(v as! AXValue, .cgPoint, &pos) }
        if AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
           let v = sizeRef { AXValueGetValue(v as! AXValue, .cgSize, &size) }

        var newX = pos.x + vf.width * f          // x matches in AX and AppKit coords
        if f < 0, newX < vf.minX { newX = vf.maxX - size.width }             // past left → wrap right
        if f > 0, newX + size.width > vf.maxX { newX = vf.minX }             // past right → wrap left
        var newPos = CGPoint(x: newX, y: pos.y)
        if let v = AXValueCreate(.cgPoint, &newPos) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v)
        }
    }

    /// Move the frontmost window vertically by a fraction of the screen height
    /// (positive = down, in on-screen terms), wrapping around; size/x stay put.
    private func moveFrontWindowVertically(byFraction f: CGFloat) {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let axWindow = winRef, CFGetTypeID(axWindow) == AXUIElementGetTypeID() else { return }
        let window = axWindow as! AXUIElement
        guard let screen = NSScreen.main, let primaryH = NSScreen.screens.first?.frame.height else { return }
        let vf = screen.visibleFrame

        var pos = CGPoint.zero, size = CGSize.zero
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
           let v = posRef { AXValueGetValue(v as! AXValue, .cgPoint, &pos) }
        if AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
           let v = sizeRef { AXValueGetValue(v as! AXValue, .cgSize, &size) }

        // AX y grows downward. Visible band top/bottom in AX coords:
        let topAX = primaryH - vf.maxY
        let bottomAX = primaryH - vf.minY
        var newY = pos.y + vf.height * f                     // f>0 (down) increases AX y
        if f > 0, newY + size.height > bottomAX { newY = topAX }             // past bottom → wrap top
        if f < 0, newY < topAX { newY = bottomAX - size.height }             // past top → wrap bottom
        var newPos = CGPoint(x: pos.x, y: newY)
        if let v = AXValueCreate(.cgPoint, &newPos) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v)
        }
    }

    /// Copy the current selection and open it in Google Translate, into the system language.
    private func translateSelection() {
        let pb = NSPasteboard.general
        let previousChange = pb.changeCount
        KeySender.send("Cmd+C")   // copy the current selection
        // Give the frontmost app a moment to write the selection to the pasteboard.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            // Into the user's own language: the first one in System Settings → Language & Region.
            guard pb.changeCount != previousChange,
                  let text = pb.string(forType: .string),
                  let url = TranslateLink.url(for: text,
                                              preferredLanguage: Locale.preferredLanguages.first ?? "en")
            else { return }
            NSWorkspace.shared.open(url)
        }
    }

    private func eventFlags(from mods: Set<String>) -> CGEventFlags {
        var flags: CGEventFlags = []
        if mods.contains("Ctrl") { flags.insert(.maskControl) }
        if mods.contains("Alt")  { flags.insert(.maskAlternate) }
        if mods.contains("Cmd")  { flags.insert(.maskCommand) }
        if mods.contains("Fn")   { flags.insert(.maskSecondaryFn) }
        return flags
    }

    private func updateModifierHighlights() {
        for (id, buttons) in modifierButtons {
            let on = activeModifiers.contains(id)
            buttons.forEach { $0.isActive = on }
        }
        // While fn is held the top row reads F1–F12, as on Apple's keyboard.
        let fn = activeModifiers.contains("Fn")
        for (button, label) in fnLabelButtons {
            button.showOverlay(fn ? label : nil, fontSize: keyFontSizePrimary * 0.8)
        }
    }

    /// Keys that read otherwise while fn is held, and what they read then.
    private var fnLabelButtons: [(KeyButton, String)] = []

    /// A key pressed with fn held that becomes another (`FnLayer`): the F-key,
    /// Home, End, a page key, forward Delete — sent with the other modifiers
    /// held. True when it was done here.
    private func pressFnVariant(of key: String) -> Bool {
        guard activeModifiers.contains("Fn"), let action = actionsByID[key],
              let variant = FnLayer.variant(of: action) else { return false }
        var others = activeModifiers
        others.remove("Fn")
        let flags = eventFlags(from: others)
        switch variant {
        case .shortcut(let chord): KeySender.sendShortcut(chord, adding: flags.union(isShifted ? .maskShift : []))
        case .key(let special): KeySender.send(special.rawValue, shifted: isShifted, modifiers: flags)
        default: return false
        }
        textTracker.reset()                     // the caret may have moved
        autoSpacePending = false
        clearOneShotModifiers()
        refreshSuggestions()
        return true
    }

    // MARK: - Word prediction

    /// Feed the buffer the actual character produced under the current layout.
    private func updateTextTracker(key: String, shifted: Bool, hasModifiers: Bool) {
        // A composing input method (Pinyin, Japanese, Korean) owns the letters
        // while it is active: they are pinyin, not the start of an English
        // word. Keep the word tracker and the English suggestion balloon out
        // of the composition entirely — Space/Return are selecting IME
        // candidates, not finishing a word we should predict.
        if InputSourceSwitcher.isComposingInputMethod() {
            textTracker.reset()
            autoSpacePending = false
            return
        }
        // A shortcut ends the word. One that may have deleted it — ⌥⌫, ⌘Z, the
        // keyboard's own Undo key — drops it uncounted, even a picked one; any
        // other (⌘→, ⌘⏎, ⌘W) leaves it. Still held here: the one-shot
        // modifiers are cleared after this.
        if TextTracker.shortcutMayDeleteWord(keyID: key, modifiers: activeModifiers) {
            textTracker.discard()
            return
        }
        if hasModifiers { textTracker.reset(); return }
        switch key {
        case "Space", "Return", "Tab":
            textTracker.handle(.wordBoundary)
        case "Backspace":
            textTracker.handle(.backspace)
        default:
            if let code = KeySender.keyCode(for: key),
               !Self.nonCharacterKeys.contains(key),
               let ch = InputSourceSwitcher.character(forKeyCode: code, shift: shifted, from: InputSourceSwitcher.currentSource()),
               let c = ch.first {
                track(c)
            } else {
                textTracker.reset()   // navigation / non-text key ends the word
            }
        }
    }

    // MARK: - 九宫格 (T9) input

    /// Where the 九宫格 session's committed text goes: the focused field, with
    /// the system on the plain ABC layout so no composing system IME swallows
    /// it.
    private final class NineKeySink: KeyEventSink {
        private weak var controller: ViewController?
        init(controller: ViewController) { self.controller = controller }
        func sendBackspace() { KeySender.send("Backspace") }
        func sendText(_ text: String) {
            if InputSourceSwitcher.isComposingInputMethod() { InputSourceSwitcher.selectEnglishLayout() }
            KeySender.sendText(text)
            controller?.textTracker.reset()
        }
    }

    /// Handles a key of the 九宫格 layout. Returns true when the key was
    /// consumed here; false lets the normal path send it (Return, space when
    /// nothing is being composed, layout keys and so on).
    private func handleNineKey(_ key: String) -> Bool {
        let session = nineKeySession
        let wasComposing = session.isComposing
        let t9Key: T9Key
        switch key {
        case "2", "3", "4", "5", "6", "7", "8", "9":
            t9Key = .digit(Character(key))
        case "Space":
            t9Key = .space
        case "Backspace":
            t9Key = .backspace
        case Command.clearComposing.rawValue:
            // 重输: drop what is being composed — typed digits and the
            // candidate strip — instead of committing the first candidate.
            t9Key = .clear
        case "Return":
            t9Key = .commitAndPass
        case "，", "。", "？":
            // The layout's punctuation keys are full-width literals: commit
            // what is composed, then type the mark itself.
            t9Key = .commitThen(key)
        default:
            // Arrow keys walk the candidates while they are up — the strip is
            // the balloon, `handleSuggestionKey` drives it.
            if wasComposing, handleSuggestionKey(key) { return true }
            t9Key = .commitAndPass
        }

        // The first digit of a word puts the system on ABC, so that what the
        // session commits later is not swallowed by a composing IME. The
        // switch posts an input-source notification that comes back
        // asynchronously through `refreshForCurrentLayout` — hence the guard
        // there that leaves the 九宫格 candidates alone.
        if case .digit = t9Key, !wasComposing, InputSourceSwitcher.isComposingInputMethod() {
            InputSourceSwitcher.selectEnglishLayout()
        }

        let outcome = session.handle(t9Key)
        refreshNineKeyCandidates()
        // A committed Return and a key that is not for the 九宫格 go on to the
        // normal path, which sends them.
        return outcome == .handled
    }

    private func refreshNineKeyCandidates() {
        updateNineKeySegmentFace()
        let offer = nineKeySession.offer()
        updateNineKeyColumn(offer: offer)
        let caption = settings.t9ShowsPinyin ? offer.pinyin : ""
        guard !offer.candidates.isEmpty || !caption.isEmpty else {
            t9CandidateMode = false
            hideSuggestions()
            return
        }
        t9CandidateMode = true
        // `greetings: true` draws the candidates bright whole — there is no
        // typed prefix inside a candidate here, what was typed is digits.
        showBalloon(offer.candidates.map(\.text), prefixLength: 0, greetings: true,
                    caption: caption)
    }

    /// Insert a candidate picked on the 九宫格 strip.
    private func insertNineKeyText(_ text: String) {
        guard let candidate = nineKeySession.offer().candidates.first(where: { $0.text == text }) else {
            // The strip changed under the pointer (a key was pressed): nothing
            // to commit.
            return
        }
        nineKeySession.pick(candidate)
        t9CandidateMode = false
        hideSuggestions()
        updateNineKeySegmentFace()
        updateNineKeyColumn(offer: nineKeySession.offer())
    }

    /// Handles a key of the 26-key pinyin layout. Returns true when consumed;
    /// false lets the normal path send it (Return, space when idle, layout
    /// keys and so on).
    private func handlePinyinKey(_ key: String) -> Bool {
        let session = pinyinSession
        let wasComposing = session.isComposing
        let pinyinKey: PinyinKey
        if key.count == 1, let ch = key.lowercased().first, ch >= "a", ch <= "z" {
            pinyinKey = .letter(ch)
        } else {
            switch key {
            case "Space": pinyinKey = .space
            case "Backspace": pinyinKey = .backspace
            case Command.clearComposing.rawValue: pinyinKey = .clear
            case "Return": pinyinKey = .commitAndPass
            case "，", "。", "？", ".", ",", "?":
                pinyinKey = .commitThen(key)
            default:
                // Arrows move inside the candidate strip. Any other key (123,
                // 符号, 中/英, Shift …) is simply passed through — it must not
                // commit the half-typed pinyin as a side effect.
                if wasComposing, handleSuggestionKey(key) { return true }
                return false
            }
        }

        // Keep the system on ABC while composing so the Unicode candidate
        // string is not swallowed by a composing system IME.
        if case .letter = pinyinKey, !wasComposing, InputSourceSwitcher.isComposingInputMethod() {
            InputSourceSwitcher.selectEnglishLayout()
        }

        let outcome = session.handle(pinyinKey)
        refreshPinyinCandidates()
        return outcome == .handled
    }

    private func refreshPinyinCandidates() {
        let offer = pinyinSession.offer()
        let caption = settings.t9ShowsPinyin ? offer.pinyin : ""
        guard !offer.candidates.isEmpty || !caption.isEmpty else {
            pinyinCandidateMode = false
            hideSuggestions()
            return
        }
        pinyinCandidateMode = true
        showBalloon(offer.candidates.map(\.text), prefixLength: 0, greetings: true,
                    caption: caption)
    }

    /// Insert a candidate picked on the 26-key pinyin strip.
    private func insertPinyinText(_ text: String) {
        guard let candidate = pinyinSession.offer().candidates.first(where: { $0.text == text }) else {
            return
        }
        pinyinSession.pick(candidate)
        pinyinCandidateMode = false
        hideSuggestions()
    }

    private func resetComposingInput() {
        if nineKeySession.isComposing { nineKeySession.handle(.clear) }
        if pinyinSession.isComposing { pinyinSession.handle(.clear) }
        t9CandidateMode = false
        pinyinCandidateMode = false
        hideSuggestions()
        updateNineKeySegmentFace()
        if isNineKeyLayout { updateNineKeyColumn(offer: nineKeySession.offer()) }
    }

    /// Backspace held, then slid up: wipe what is being composed and empty
    /// the focused input field (Accessibility first, keys as the fallback).
    private func clearFocusedInput() {
        resetComposingInput()
        KeySender.clearFocusedText()
    }

    private func refreshSuggestions() {
        // The two Chinese pinyin layouts show their own candidates; no English
        // word balloon.
        if isNineKeyLayout || isPinyin26Layout { return }
        // Nor on the 符号 / 123 pages — what is shown there (the 😊 strip) goes
        // once a key types.
        if isPageLayout { hideSuggestions(); return }
        // No English word balloon while a composing input method (Pinyin, …)
        // is active: the system IME shows its own candidates, and an English
        // word list floating beside the keyboard would only be in the way.
        guard !InputSourceSwitcher.isComposingInputMethod() else { hideSuggestions(); return }
        let offer = session.offer()
        guard !offer.words.isEmpty else { hideSuggestions(); return }
        showBalloon(offer.words, prefixLength: offer.prefixLength, greetings: false)
    }

    // MARK: - Suggestion panel (docked outside the keyboard)

    /// The fade the app puts on its windows (1 = none), so a word balloon made
    /// while the keyboard is faded is faded too.
    private var dimAlpha: CGFloat = 1

    /// Fade the word balloon with the keyboard (the keyboard itself is faded by
    /// the app delegate, together with its show/hide animation).
    func setDim(_ alpha: CGFloat, duration: TimeInterval) {
        dimAlpha = alpha
        guard let panel = suggestionPanel else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            panel.animator().alphaValue = alpha
        }
    }

    private func ensureSuggestionPanel() -> NSPanel {
        if let panel = suggestionPanel { return panel }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: keyHeight + padding),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.isFloatingPanel = true
        // The level goes last: `isFloatingPanel` resets it to `.floating`.
        panel.level = AppConfig.Levels.keyboard
        panel.sharingType = AppConfig.Capture.sharingType
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.worksWhenModal = true          // its words, in the app's own dialogs too
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false               // flush against the keys
        let bar = SuggestionBarView(frame: NSRect(origin: .zero, size: panel.frame.size),
                                    fontSize: keyFontSizePrimary)
        bar.autoresizingMask = [.width, .height]
        bar.wantsLayer = true
        bar.onSelect = { [weak self] item in self?.balloonSelected(item) }
        panel.contentView = bar
        panel.alphaValue = dimAlpha
        suggestionPanel = panel
        return panel
    }

    /// The running-applications strip. Ours rather than the system's ⌘-Tab
    /// panel, which cannot restore minimised windows — see `AppSwitcherPanel`.
    private let appSwitcher = AppSwitcherPanel()

    /// Recent clipboard strings and the panel currently covering the keys.
    private let clipboardStore = ClipboardStore()
    private var clipboardStarted = false
    private var activeAreaPanel: KeyboardAreaPanelKind?
    private var areaPanelView: AreaPanelView?

    /// The list the last Show Phrases key pressed holds, shown again when
    /// the keyboard moves.
    private var greetingPhrases: [String] = []

    /// Show the saved phrases in the same docked strip (top or bottom, where there's room).
    private func showGreetings() {
        let phrases = greetingPhrases
        guard !phrases.isEmpty else { hideSuggestions(); return }
        // Nothing of a phrase has been typed: it rests dimmed whole, and lights
        // up under the pointer, like a prediction's untyped part. It used to be
        // drawn bright throughout, which glared beside the predictions.
        showBalloon(phrases, prefixLength: 0, greetings: true)
    }

    /// Show the candidate strip: one row of words along the keyboard's top
    /// edge (or, with no room above, along its bottom edge), as a phone IME
    /// has its candidates. Long lists run off the right and the strip swipes.
    ///
    /// - Parameter caption: text shown dimmed at the strip's left — the pinyin
    ///   of what is typed on the 九宫格, so a wrong guess can be seen.
    private func showBalloon(_ items: [String], prefixLength: Int, greetings: Bool,
                             caption: String = "") {
        currentSuggestions = items
        balloonIsGreetings = greetings
        balloonPrefixLength = prefixLength
        guard (!items.isEmpty || !caption.isEmpty), let keyboard = view.window else {
            balloonCaption = ""
            hideSuggestions()
            return
        }
        balloonCaption = caption
        let panel = ensureSuggestionPanel()
        let embedded = AppConfig.useCustomTitleBar && settings.topBarShow
        let size = NSSize(width: keyboard.frame.width,
                          height: embedded ? customStatusBarHeight : suggestionRowHeight)
        let dockedAbove = positionSuggestionPanel(panel, relativeTo: keyboard, size: size, embedded: embedded)
        // Arrow keys walk the candidates left to right (↓/→ forwards, ↑/← back).
        balloonCursor.reset(rows: items.count, below: true)
        let bar = panel.contentView as? SuggestionBarView
        // The strip is a panel kept across builds: its font has to follow the
        // keyboard's zoom, or a shrunken keyboard keeps candidates in the old
        // (too large) size and they overflow.
        bar?.fontSize = keyFontSizePrimary
        bar?.setSuggestions(
            items, prefixLength: prefixLength,
            dockedAbove: dockedAbove,
            cornerRadius: embedded ? AppConfig.Layout.windowCornerRadius
                                   : AppConfig.Layout.keyCornerRadius * scale,
            caption: caption,
            embeddedInTopBar: embedded)
        panel.order(.above, relativeTo: keyboard.windowNumber)
        setTopBarCoveredByCandidates(embedded)
    }

    /// Hide the tool icons while the candidate strip takes over the top bar.
    private func setTopBarCoveredByCandidates(_ covered: Bool) {
        view.subviews.compactMap { $0 as? CustomStatusBar }.forEach { $0.isHidden = covered }
    }

    /// Which candidate of the strip the arrow keys have chosen
    /// (`BalloonCursor`).
    private var balloonCursor = BalloonCursor()

    /// ← → (and ↑ ↓) walk along the candidate strip while it is up; Return
    /// puts in the one chosen. With none chosen the arrows and Return do what
    /// they always do, and so do they with a modifier armed. True when the
    /// key was used here.
    private func handleSuggestionKey(_ key: String) -> Bool {
        guard !currentSuggestions.isEmpty, suggestionPanel?.isVisible == true,
              activeModifiers.isEmpty, !isShifted,
              let bar = suggestionPanel?.contentView as? SuggestionBarView else { return false }
        switch key {
        case "ArrowRight", "ArrowDown":
            guard balloonCursor.arrow(down: true) else { return false }
            bar.pick(balloonCursor.picked)
            return true
        case "ArrowLeft", "ArrowUp":
            guard balloonCursor.arrow(down: false) else { return false }
            bar.pick(balloonCursor.picked)
            return true
        case "Return":
            guard let i = balloonCursor.picked, currentSuggestions.indices.contains(i) else { return false }
            balloonSelected(currentSuggestions[i])
            return true
        default:
            return false
        }
    }

    private func balloonSelected(_ item: String) {
        if t9CandidateMode {
            insertNineKeyText(item)
        } else if pinyinCandidateMode {
            insertPinyinText(item)
        } else if balloonIsGreetings {
            KeySender.sendText(item)
            textTracker.reset()
            hideSuggestions()
        } else {
            applySuggestion(item)
        }
    }

    private func hideSuggestions() {
        balloonCursor.reset(rows: 0, below: balloonCursor.below)
        currentSuggestions = []
        balloonCaption = ""
        suggestionPanel?.orderOut(nil)
        setTopBarCoveredByCandidates(false)
    }

    /// Dismiss the suggestion balloon when the user clicks away from the keys —
    /// in another app (global) or on the keyboard's own bars/background (local).
    private func installClickDismissMonitors() {
        let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.lastShiftTapTime = 0
            self?.hideSuggestions()
            // The cursor has moved somewhere else: what is typed next is a new
            // word, not the rest of this one. Dropped unsaved, as navigation is
            // (a picked word still counts, see `TextTracker.adopt`), and the
            // space after a picked word is no longer before the caret.
            self?.textTracker.reset()
            self?.autoSpacePending = false
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            // A click on the keyboard lets go of the system ⇧; the Shift key's
            // own action takes it again if it is turning ⇧ on.
            KeySender.holdShift(false)
            KeySender.holdModifiers([])
            // A click in another of our windows — the App Switcher, a phrase
            // in the balloon, Settings — may move the caret: the auto space is
            // no longer known to be before it. Keys on the keyboard decide for
            // themselves in `keyPressed`, and a suggestion picked sets it anew.
            if let self, event.window !== self.view.window { self.autoSpacePending = false }
            self?.handleLocalClick(event)
            return event
        }
        // A click elsewhere went down as a ⇧-click; once it is up, ⇧ is spent.
        // ⌘ ⌥ ⌃ are not: they stay on, lit, for click after click, until
        // tapped again or spent by a key (see `KeySender.holdModifiers`).
        let shiftClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] _ in
            guard let self, KeySender.isHoldingShift else { return }
            self.isShifted = false
        }
        // A click on the keyboard that pressed no key (its bar, its background,
        // a drag) still let ⌘ ⌥ ⌃ go: take them again once it is over.
        let localUp = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] event in
            DispatchQueue.main.async { self?.holdArmedModifiers() }
            return event
        }
        clickMonitors = [global, local, shiftClick, localUp].compactMap { $0 }
        // Another application came to the front — the App Switcher, Translate
        // opening the browser, ⌘Tab, the Dock: what is typed next goes
        // elsewhere, so the word is left, as by a click.
        appActivation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.lastShiftTapTime = 0
            self?.textTracker.reset()
            self?.autoSpacePending = false
        }
    }

    private func handleLocalClick(_ event: NSEvent) {
        guard suggestionPanel?.isVisible == true else { return }
        // Clicking a suggestion selects it — the panel handles that itself.
        if let panel = suggestionPanel, event.window == panel { return }
        // Clicking a key is a normal keystroke (it refreshes suggestions on its own).
        if let window = event.window, window == view.window,
           window.contentView?.hitTest(event.locationInWindow) is KeyButton {
            return
        }
        // Grabbing a corner to resize is the keyboard's own chrome, not a
        // click away: the strip stays up and follows the drag, as it does
        // under a finger.
        if let window = event.window, resizeHaloPanels.contains(where: { $0 === window }) {
            return
        }
        // Anything else — top/bottom bars, background, another window — dismisses.
        hideSuggestions()
    }

    /// Lay the candidate strip across the keyboard's top edge, flush with it,
    /// the way a phone IME has its candidates. With no room above on screen
    /// it docks under the keyboard's bottom edge instead. Returns true when
    /// docked above (so the top corners round and the bottom stays square).
    @discardableResult
    private func positionSuggestionPanel(_ panel: NSPanel, relativeTo keyboard: NSWindow,
                                        size: NSSize, embedded: Bool) -> Bool {
        let kf = keyboard.frame
        if embedded {
            // Same slot as the top toolbar, inside the keyboard's top edge —
            // pushed down below the translation card when one is open.
            let frame = NSRect(x: kf.minX, y: kf.maxY - size.height,
                               width: size.width, height: size.height)
            panel.setFrame(frame, display: true)
            return true
        }
        let visible = (keyboard.screen ?? NSScreen.main)?.visibleFrame ?? kf
        let spaceBelow = kf.minY - visible.minY
        let spaceAbove = visible.maxY - kf.maxY
        let above: Bool
        if spaceAbove >= size.height { above = true }
        else if spaceBelow >= size.height { above = false }
        else { above = spaceAbove >= spaceBelow }
        let y = above ? kf.maxY : kf.minY - size.height
        panel.setFrame(NSRect(x: kf.minX, y: y, width: size.width, height: size.height), display: true)
        return above
    }

    private func observeKeyboardMove() {
        guard let keyboard = view.window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved),
                                               name: NSWindow.didMoveNotification, object: keyboard)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved),
                                               name: NSWindow.didResizeNotification, object: keyboard)
    }

    @objc private func keyboardMoved() {
        // Keep the outside corner panels glued to the keyboard through moves and
        // resizes (including the show/hide slide).
        layoutResizeHandles()
        // While a corner drag is live the window moves every frame; endCornerResize
        // puts the suggestion strip back once, instead of rebuilding it each tick.
        guard cornerResize == nil else { return }
        guard let panel = suggestionPanel, panel.isVisible, isSuggestionStripUp else { return }
        // Keep the strip on the moved keyboard, with the same candidates, the
        // same caption and the same kind of show (九宫格 candidates, words, or
        // saved phrases). A lone caption is a strip too — it has to follow, or
        // it stays behind where the keyboard used to be (the "分开了" bug).
        showBalloon(currentSuggestions, prefixLength: balloonPrefixLength,
                    greetings: balloonIsGreetings, caption: balloonCaption)
    }

    /// The key typed right after a suggestion was picked with its space: if it
    /// is punctuation, Return or Tab, erase that space first (and, for
    /// punctuation, the caller types it again after the mark). Called only
    /// while the space is still pending; the key itself has already ended it.
    private func takeBackAutoSpace(for key: String, literal: String?) -> SmartSpace.Action {
        guard activeModifiers.isEmpty else { return .none }
        let typed: Character?
        switch key {
        case "Return": typed = "\r"
        case "Tab":    typed = "\t"
        default:
            if let literal { typed = literal.first }
            else if let code = KeySender.keyCode(for: key), !Self.nonCharacterKeys.contains(key) {
                typed = InputSourceSwitcher.character(forKeyCode: code, shift: isShifted,
                                                      from: InputSourceSwitcher.currentSource())?.first
            } else { typed = nil }
        }
        guard let typed else { return .none }
        let action = SmartSpace.afterSuggestion(typing: typed)
        if action != .none { KeySender.send("Backspace") }
        return action
    }

    /// Feed one typed character to the word buffer, noting whether the word
    /// is being typed somewhere secret. Checked as it is typed, not only when
    /// it ends: the Enter that ends a password may already have moved the focus.
    /// The full check, with its Accessibility query, on a word's first letter;
    /// the cheap one on every letter after; none for punctuation between words.
    private func track(_ c: Character) {
        let startsWord = !textTracker.hasPartialWord
        if startsWord { wordLanguage = InputSourceSwitcher.currentLanguageCode() }
        textTracker.handle(.character(c))
        guard textTracker.hasPartialWord else { return }
        if startsWord ? KeySender.isSecretInput() : KeySender.isSecureInputOn() {
            textTracker.markSecret()
        }
    }

    /// Replace the partial word with the chosen suggestion — then a space, or,
    /// with that off in Settings, nothing: the word stays open to be typed on.
    private func applySuggestion(_ word: String) {
        let spaced = session.pick(word)
        hideSuggestions()
        // The space may be taken back by the next key (`SmartSpace`).
        if spaced { autoSpacePending = true }
        refreshSuggestions()                        // the next words, or the open word's rest
    }

    // MARK: - Language switch

    /// Show the flag of the current keyboard layout.
    private func updateLangFlag() {
        // 九宫格 and its pages keep their 中/英 label, and the compact 26-key
        // pair its own 中/英: they switch the keyboard 中 ⇄ 英, not the system
        // input source.
        guard !isNineKeyLayout, !isPinyin26Layout, !isPageLayout, !isQwertyPairLayout else { return }
        let source = InputSourceSwitcher.currentSource()
        for button in langSwitchButtons {
            // The glyph is replaced rather than the button's image or title:
            // every key hosts its face in a subview now, so that its brightness
            // can be changed, and a button image set underneath one would not
            // be seen. The key rests dimmed either way — it is a service key,
            // not one of the letters the eye is meant to go to.
            if let region = InputSourceSwitcher.regionCode(for: source),
               let base = NSImage(named: "flag_\(region)") {
                // Render as a rounded card with a thin border. flagpack flags are a
                // uniform 4:3, so every language keeps the same shape.
                let h = button.bounds.height * 0.5
                let size = NSSize(width: h * 4.0 / 3.0, height: h)
                let view = NSImageView()
                view.image = Self.roundedCard(base, size: size, cornerRadius: h * 0.2)
                view.imageScaling = .scaleNone
                button.installGlyph(view, restAlpha: Self.dimAlpha)
            } else {
                let label = NSTextField(labelWithString:
                    InputSourceSwitcher.languageAbbrev(for: source))
                label.font = NSFont.systemFont(ofSize: keyFontSizePrimary, weight: .regular)
                label.textColor = AppConfig.Colors.keyText
                label.alignment = .center
                button.installGlyph(label, restAlpha: Self.dimAlpha)
            }
        }
    }

    /// The 九宫格's top-left key doubles as 分词 once input has started.
    /// A divider matters because 九宫格 digits alone cannot tell xian from
    /// xi'an; the label goes back to @# as soon as nothing is composed.
    private func updateNineKeySegmentFace() {
        guard drawLayout.id == KeyboardLayout.nineKeyID,
              let button = nineKeySegmentButton, let label = button.glyphLabel else { return }
        let composing = nineKeySession.isComposing
        let text = composing ? "分词" : "@#"
        guard label.stringValue != text else { return }
        label.stringValue = text
        let size = keyFontSizePrimary * (composing ? 0.66 : 0.72) * 1.1
        let weight: NSFont.Weight = composing ? .regular : .thin
        label.font = NSFont.systemFont(ofSize: size, weight: weight)
        label.textColor = AppConfig.Colors.keyText
        label.alignment = .center
        button.setRestAlpha(Self.restAlpha(forText: text, keyCode: nil))
    }

    /// On the compact Chinese/English layouts the LangSwitch key reads 中英.
    /// Colour the side in use blue — 中 while typing Chinese, 英 on the 26-key
    /// English side — and leave the other character white.
    private func updateCompactLanguageSwitchFace() {
        guard isNineKeyLayout || isPinyin26Layout || isPageLayout || isQwertyPairLayout else { return }
        let chinese = !isQwertyPairLayout
        for button in langSwitchButtons {
            guard let label = button.glyphLabel else { continue }
            let text = label.stringValue
            let ns = text as NSString
            let cnRange = ns.range(of: "中")
            let enRange = ns.range(of: "英")
            guard cnRange.location != NSNotFound || enRange.location != NSNotFound else { continue }
            let attr = NSMutableAttributedString(string: text)
            let font = label.font ?? NSFont.systemFont(ofSize: keyFontSizePrimary * 0.6, weight: .thin)
            let all = NSRange(location: 0, length: ns.length)
            attr.addAttribute(.font, value: font, range: all)
            attr.addAttribute(.foregroundColor, value: AppConfig.Colors.keyText.withAlphaComponent(0.9), range: all)
            let active = chinese ? cnRange : enRange
            if active.location != NSNotFound {
                attr.addAttribute(.foregroundColor, value: NSColor.systemBlue, range: active)
            }
            label.attributedStringValue = attr
            label.alignment = .center
        }
    }

    /// Draw a flag image as a rounded card with a subtle border.
    private static func roundedCard(_ base: NSImage, size: NSSize, cornerRadius: CGFloat) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        let rect = NSRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
        let clip = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        NSGraphicsContext.current?.saveGraphicsState()
        clip.addClip()
        base.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.current?.restoreGraphicsState()
        clip.lineWidth = 1
        NSColor(white: 1, alpha: 0.35).setStroke()
        clip.stroke()
        image.unlockFocus()
        return image
    }

    /// Refresh everything that depends on the active layout: the flag and the
    /// character-key labels.
    private func refreshForCurrentLayout() {
        updateLangFlag()
        updateCompactLanguageSwitchFace()
        relabelForCurrentLayout()
        textTracker.reset()
        // The Chinese pinyin layouts switch the system input source itself,
        // and that posts a notification which lands here a moment later —
        // while their own candidates are up. They belong to the digits/letters
        // typed, not to the source, so they stay.
        if !t9CandidateMode && !pinyinCandidateMode { hideSuggestions() }
    }

    /// Relabel character keys to match the active keyboard layout (language).
    private func relabelForCurrentLayout() {
        // The 九宫格 / 26-key pinyin keys carry their own faces — nothing to translate.
        guard !isNineKeyLayout, !isPinyin26Layout else { return }
        let source = InputSourceSwitcher.currentSource()
        for (button, code) in characterButtons {
            guard let base = InputSourceSwitcher.character(forKeyCode: code, shift: false, from: source),
                  !base.isEmpty else { continue }
            let shifted = InputSourceSwitcher.character(forKeyCode: code, shift: true, from: source)
            // A key with a second symbol of its own — digits, punctuation — as
            // opposed to a letter, whose shifted form is only its capital.
            let symbol = shifted.flatMap { $0 != base && $0.lowercased() != base.lowercased() ? $0 : nil }
            // Letters follow Shift XOR Caps, exactly as the keystroke does — see
            // `effectiveShift` in `keyPressed`. A key with a second symbol shows,
            // while Shift is held, the symbol it will type — full size, the digit
            // gone — and goes back when Shift is released. Caps Lock leaves those
            // alone, as it does on a real keyboard.
            let isLetter = base.count == 1 && (base.first?.isLetter ?? false)
            let shown: String
            if let symbol, isShifted {
                shown = symbol
            } else {
                shown = (isLetter && (isShifted != isCapsLockOn)) ? base.uppercased() : base
            }
            button.setKeyText(shown)
            button.setRestAlpha(Self.restAlpha(forText: shown, keyCode: code))
            // The small corner symbol only when it is not already the face.
            button.secondaryText = isShifted ? nil : symbol
            button.needsDisplay = true
        }
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        clickMonitors.forEach { NSEvent.removeMonitor($0) }
        if let appActivation { NSWorkspace.shared.notificationCenter.removeObserver(appActivation) }
    }

    private func observeInputSourceChanges() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(inputSourceChanged),
            name: InputSourceSwitcher.changeNotification,
            object: nil)
    }

    @objc private func inputSourceChanged() {
        DispatchQueue.main.async { [weak self] in self?.refreshForCurrentLayout() }
    }
}


/// Floating, non-activating panel: clicking keys must never steal focus
/// from the app the user is typing into.
final class KeyboardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// Clickable while one of the app's own dialogs is up (a rename, a key's
    /// label): a modal session sends events only to windows that say so, and
    /// this keyboard is how its user types into those dialogs. The suggestion
    /// panel says so too.
    override var worksWhenModal: Bool { get { true } set {} }
}

/// A picked suggestion's keys, into the app being typed into.
private final class KeySenderSink: KeyEventSink {
    func sendBackspace() { KeySender.send("Backspace") }
    func sendText(_ text: String) { KeySender.sendText(text) }
}
