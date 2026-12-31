//
//  DirectTouch.swift
//  PadKeyboard
//
//  Touchscreen support for the keyboard's own panels.
//
//  On a touchscreen Mac (a tablet running macOS natively, such as the Erhai
//  project's ports) AppKit hands a finger only to gesture recognizers: a
//  plain view without one gets nothing, and this app's panels never become
//  the active application, so a tap on a key did not even highlight it.
//  These recognizers take the direct touches and drive the same code the
//  mouse does — keys press and type, bars and the launcher drag the window.
//

import AppKit

/// A gesture recognizer that hears raw finger touches (`NSTouchTypeDirect`)
/// and passes every touch event on. Attach one to a view with
/// `addGestureRecognizer(_:)` and read the touches from the event.
final class DirectTouchRecognizer: NSGestureRecognizer {

    var onTouches: ((NSEvent) -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        allowedTouchTypes = .direct
        delaysPrimaryMouseButtonEvents = false
    }

    /// A finger anywhere on our windows is use too: it wakes the keyboard
    /// from its idle/video fade even though the pointer has not moved.
    private func noteActivity() {
        (NSApp.delegate as? AppDelegate)?.noteUserActivity()
    }

    override func touchesBegan(with event: NSEvent) {
        noteActivity()
        onTouches?(event)
        if state == .possible { state = .began }
    }

    override func touchesMoved(with event: NSEvent) {
        noteActivity()
        onTouches?(event)
    }

    override func touchesEnded(with event: NSEvent) {
        noteActivity()
        onTouches?(event)
        let still = event.touches(matching: [.began, .moved, .stationary], in: nil)
        if still.isEmpty { state = .ended }
    }

    override func touchesCancelled(with event: NSEvent) {
        noteActivity()
        onTouches?(event)
        state = .cancelled
    }
}

/// The four corners of the keyboard window that resize it when dragged.
enum ResizeCorner: CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    /// Keeps the handle at its corner while the window resizes.
    var autoresizingMask: NSView.AutoresizingMask {
        switch self {
        case .topLeft:     return [.maxXMargin, .minYMargin]
        case .topRight:    return [.minXMargin, .minYMargin]
        case .bottomLeft:  return [.maxXMargin, .maxYMargin]
        case .bottomRight: return [.minXMargin, .maxYMargin]
        }
    }

    func frame(in size: NSSize, side: CGFloat) -> NSRect {
        let s = min(side, min(size.width, size.height) / 2)
        switch self {
        case .topLeft:
            return NSRect(x: 0, y: size.height - s, width: s, height: s)
        case .topRight:
            return NSRect(x: size.width - s, y: size.height - s, width: s, height: s)
        case .bottomLeft:
            return NSRect(x: 0, y: 0, width: s, height: s)
        case .bottomRight:
            return NSRect(x: size.width - s, y: 0, width: s, height: s)
        }
    }
}

/// A transparent drag target over one corner of the keyboard. It is kept
/// above the bars and keys by the view controller, but lets buttons under it
/// keep their own clicks and taps: dragging resizes, a tap on a button still
/// presses that button. It survives `buildKeyboard()` so a live resize never
/// tears down the gesture that is driving it.
final class CornerResizeHandle: NSView {
    let corner: ResizeCorner
    var onBegin: ((ResizeCorner, NSPoint) -> Void)?
    var onMove: ((NSPoint) -> Void)?
    var onEnd: (() -> Void)?

    private let dragThreshold: CGFloat = 4
    private var mouseActive = false
    private var mouseDragging = false
    private var mouseStart = NSPoint.zero

    private var touchActive = false
    private var touchDragging = false
    private var trackedTouch: Any?
    private var touchStart = NSPoint.zero

    init(corner: ResizeCorner) {
        self.corner = corner
        super.init(frame: .zero)
        let recognizer = DirectTouchRecognizer(target: nil, action: nil)
        recognizer.onTouches = { [weak self] event in self?.handleTouch(event) }
        addGestureRecognizer(recognizer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// The handle resizes the window itself. A custom NSView defaults to
    /// letting AppKit drag its window on mouse-down; left on, a drag from a
    /// top corner both resized and moved the keyboard.
    override var mouseDownCanMoveWindow: Bool { false }

    /// Let a control underneath keep a tap or click; everything else (the
    /// bar backgrounds, the padding) belongs to the resize gesture.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        for sibling in superview.subviews where sibling !== self && !(sibling is CornerResizeHandle) {
            guard !sibling.isHidden, sibling.alphaValue > 0.01 else { continue }
            if let hit = sibling.hitTest(point), hit is NSControl { return nil }
        }
        return self
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        (NSApp.delegate as? AppDelegate)?.noteUserActivity()
        mouseActive = true
        mouseDragging = false
        mouseStart = window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard mouseActive else { return }
        let now = window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        if !mouseDragging, hypot(now.x - mouseStart.x, now.y - mouseStart.y) >= dragThreshold {
            mouseDragging = true
            onBegin?(corner, mouseStart)
        }
        if mouseDragging { onMove?(now) }
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseActive else { return }
        if mouseDragging {
            onMove?(window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation)
            onEnd?()
        }
        mouseActive = false
        mouseDragging = false
    }

    // MARK: Direct touch

    private func isTracked(_ touch: NSTouch) -> Bool {
        guard let tracked = trackedTouch else { return false }
        return (tracked as AnyObject).isEqual(touch.identity as AnyObject)
    }

    private func handleTouch(_ event: NSEvent) {
        let ended = event.touches(matching: .ended, in: nil).union(event.touches(matching: .cancelled, in: nil))
        if touchActive {
            if let touch = event.touches(matching: [.moved, .stationary], in: nil).first(where: isTracked) {
                let now = touchScreenPoint(touch, in: self)
                if !touchDragging, hypot(now.x - touchStart.x, now.y - touchStart.y) >= dragThreshold {
                    touchDragging = true
                    onBegin?(corner, touchStart)
                }
                if touchDragging { onMove?(now) }
            }
            if !ended.isEmpty {
                if touchDragging { onEnd?() }
                touchActive = false
                touchDragging = false
                trackedTouch = nil
            }
            return
        }
        if let touch = event.touches(matching: .began, in: nil).first {
            touchActive = true
            touchDragging = false
            trackedTouch = touch.identity
            touchStart = touchScreenPoint(touch, in: self)
        }
    }
}

/// The screen point of a finger, going through the view's window so the
/// point stays right while the window itself is being moved by that finger.
func touchScreenPoint(_ touch: NSTouch, in view: NSView) -> NSPoint {
    let local = touch.location(in: view)
    let inWindow = view.convert(local, to: nil)
    return view.window?.convertPoint(toScreen: inWindow) ?? inWindow
}

/// Drags a view's window with one finger: press anywhere on the view, move,
/// and the window follows; a plain tap does nothing (let the view's own
/// buttons handle taps). Used by the top bar and the drag handle.
final class TouchWindowDragger {

    private weak var view: NSView?
    private var active = false
    private var startScreen: NSPoint = .zero
    private var startOrigin: NSPoint = .zero

    init(view: NSView) {
        self.view = view
    }

    func install() {
        guard let view else { return }
        let recognizer = DirectTouchRecognizer(target: nil, action: nil)
        recognizer.onTouches = { [weak self] event in self?.handle(event) }
        view.addGestureRecognizer(recognizer)
    }

    private func handle(_ event: NSEvent) {
        guard let view, let window = view.window else { return }
        if active {
            let stopped = event.touches(matching: .ended, in: nil).union(event.touches(matching: .cancelled, in: nil))
            if !stopped.isEmpty {
                active = false
                KeyButton.isDraggingWindow = false
                NSCursor.arrow.set()
                return
            }
            if let touch = event.touches(matching: [.moved, .stationary], in: nil).first {
                let now = touchScreenPoint(touch, in: view)
                KeyButton.isDraggingWindow = true
                window.setFrameOrigin(NSPoint(x: startOrigin.x + now.x - startScreen.x,
                                              y: startOrigin.y + now.y - startScreen.y))
                NSCursor.closedHand.set()
            }
            return
        }
        if let touch = event.touches(matching: .began, in: nil).first {
            active = true
            startScreen = touchScreenPoint(touch, in: view)
            startOrigin = window.frame.origin
        }
    }
}

/// Adds tap-to-click touch support to a plain `NSButton` in one of the
/// keyboard's non-activating panels (the yellow hide button, for example):
/// fingers light it and press it exactly like a click.
extension NSButton {
    func installDirectTouchTap() {
        let recognizer = DirectTouchRecognizer(target: nil, action: nil)
        var fingerDown = false
        var dragged = false
        var start = NSPoint.zero
        recognizer.onTouches = { [weak self] event in
            guard let self else { return }
            let ended = event.touches(matching: .ended, in: nil).union(event.touches(matching: .cancelled, in: nil))
            if fingerDown, !ended.isEmpty {
                fingerDown = false
                self.highlight(false)
                if !dragged { self.performClick(nil) }
                return
            }
            if !fingerDown, let touch = event.touches(matching: .began, in: nil).first {
                fingerDown = true
                dragged = false
                start = touchScreenPoint(touch, in: self)
                self.highlight(true)
                return
            }
            if fingerDown, let touch = event.touches(matching: [.moved, .stationary], in: nil).first {
                let now = touchScreenPoint(touch, in: self)
                if abs(now.x - start.x) > 4 || abs(now.y - start.y) > 4 {
                    dragged = true
                    self.highlight(false)
                }
            }
        }
        addGestureRecognizer(recognizer)
    }
}
