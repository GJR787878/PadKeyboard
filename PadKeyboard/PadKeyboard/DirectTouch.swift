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

    override func touchesBegan(with event: NSEvent) {
        onTouches?(event)
        if state == .possible { state = .began }
    }

    override func touchesMoved(with event: NSEvent) {
        onTouches?(event)
    }

    override func touchesEnded(with event: NSEvent) {
        onTouches?(event)
        let still = event.touches(matching: [.began, .moved, .stationary], in: nil)
        if still.isEmpty { state = .ended }
    }

    override func touchesCancelled(with event: NSEvent) {
        onTouches?(event)
        state = .cancelled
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
