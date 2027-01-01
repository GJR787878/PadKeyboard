//
//  SymbolScrollColumn.swift
//  PadKeyboard
//
//  A vertically scrollable column of symbol keys, drawn over the left three
//  rows of the 123 page and the 九宫格. Drag with a finger or the pointer, or
//  use the scroll wheel, to reach the symbols below the visible rows; tap one
//  to type it. The layout leaves those left-hand places empty for it.
//

import AppKit

final class SymbolScrollColumn: NSView {

    /// Called when a symbol is tapped (not when the column was dragged).
    var onSelect: ((String) -> Void)?

    private var items: [String]
    private var rowsPerPage: Int
    private var selectedIndex: Int?
    private let fontSize: CGFloat

    /// How far the content is scrolled up, in points (0 = first row at top).
    private var scrollOffset: CGFloat = 0
    private var hoveredIndex: Int?
    private var pressedIndex: Int?

    // Mouse drag state
    private var mouseTracking = false
    private var mouseDidDrag = false
    private var mouseStart = NSPoint.zero
    private var mouseStartOffset: CGFloat = 0

    // Direct-touch state
    private var trackedTouch: Any?
    private var touchDidDrag = false
    private var touchStart = NSPoint.zero
    private var touchStartOffset: CGFloat = 0
    private var touchPoint = NSPoint.zero

    // The row height; the visible rows line up with the keyboard's rows.
    // Symbol mode shows three; pinyin combination mode packs up to five so
    // the readings of one key code fit without scrolling.
    private var itemHeight: CGFloat {
        bounds.height / CGFloat(max(rowsPerPage, 1))
    }
    private var contentHeight: CGFloat {
        CGFloat(items.count) * itemHeight
    }
    private var maxOffset: CGFloat {
        max(0, contentHeight - bounds.height)
    }

    init(frame: NSRect, symbols: [String], visibleRows: Int, fontSize: CGFloat) {
        self.items = symbols
        self.rowsPerPage = visibleRows
        self.fontSize = fontSize
        super.init(frame: frame)
        let recognizer = DirectTouchRecognizer(target: nil, action: nil)
        recognizer.onTouches = { [weak self] event in self?.handleTouch(event) }
        addGestureRecognizer(recognizer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Replace the column's entries — symbols at rest, pinyin combinations
    /// while composing on the 九宫格. Keeps the scroll position when only the
    /// selection changes, and starts at the top when the entries change.
    func setItems(_ newItems: [String], selectedIndex newSelected: Int? = nil,
                  rowsPerPage newRows: Int? = nil) {
        let itemsChanged = newItems != items
        let rowsChanged = newRows.map { $0 != rowsPerPage } ?? false
        let selectionChanged = newSelected != selectedIndex
        guard itemsChanged || rowsChanged || selectionChanged else { return }
        items = newItems
        selectedIndex = newSelected.flatMap { newItems.indices.contains($0) ? $0 : nil }
        if let newRows { rowsPerPage = max(1, newRows) }
        if itemsChanged || rowsChanged {
            scrollOffset = 0
            hoveredIndex = nil
            pressedIndex = nil
            mouseTracking = false
            mouseDidDrag = false
            trackedTouch = nil
            touchDidDrag = false
        }
        clampOffset()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        clampOffset()
    }

    private func clampOffset() {
        let maxOff = maxOffset
        if scrollOffset > maxOff { scrollOffset = maxOff }
        if scrollOffset < 0 { scrollOffset = 0 }
    }

    private func setOffset(_ value: CGFloat) {
        let clamped = min(max(value, 0), maxOffset)
        if clamped != scrollOffset {
            scrollOffset = clamped
            needsDisplay = true
        }
    }

    private func index(at point: NSPoint) -> Int? {
        let y = point.y + scrollOffset
        guard y >= 0, y < contentHeight else { return nil }
        let i = Int(y / max(itemHeight, 1))
        return items.indices.contains(i) ? i : nil
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current else { return }
        ctx.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()

        let rowHeight = itemHeight
        let radius = max(4, min(7, bounds.width * 0.18))
        let baseFont = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let gap: CGFloat = 1.5
        let maxTextWidth = max(bounds.width - 8, 8)

        for (i, symbol) in items.enumerated() {
            let y = CGFloat(i) * rowHeight - scrollOffset
            let cell = NSRect(x: 0, y: y + gap, width: bounds.width, height: rowHeight - gap * 2)
            guard cell.maxY >= 0, cell.minY <= bounds.height else { continue }

            let selected = selectedIndex == i
            let pressed = pressedIndex == i && !mouseDidDrag && !touchDidDrag
            let hovered = hoveredIndex == i && !mouseDidDrag && !touchDidDrag
            let background = selected
                ? AppConfig.Colors.keyAccent
                : (pressed ? AppConfig.Colors.keyPressed
                           : (hovered ? AppConfig.Colors.keyHover : AppConfig.Colors.keyNormal))
            background.setFill()
            NSBezierPath(roundedRect: cell, xRadius: radius, yRadius: radius).fill()

            var font = baseFont
            var size = (symbol as NSString).size(withAttributes: [.font: font])
            if size.width > maxTextWidth {
                let scale = max(0.45, maxTextWidth / size.width)
                font = NSFont.systemFont(ofSize: fontSize * scale, weight: .regular)
                size = (symbol as NSString).size(withAttributes: [.font: font])
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: (pressed || selected) ? NSColor.white : AppConfig.Colors.keyText,
                .paragraphStyle: para,
            ]
            let textRect = NSRect(x: 0, y: cell.midY - size.height / 2,
                                  width: bounds.width, height: size.height)
            (symbol as NSString).draw(in: textRect, withAttributes: attrs)
        }

        // Scroll indicator: a faint track and thumb along the right edge so
        // it is visible that more symbols wait below.
        if maxOffset > 0 {
            let trackW: CGFloat = 2.5
            let trackX = bounds.width - trackW - 1.5
            let trackRect = NSRect(x: trackX, y: 3, width: trackW, height: bounds.height - 6)
            AppConfig.Colors.keyText.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: trackRect, xRadius: trackW / 2, yRadius: trackW / 2).fill()

            let thumbH = max(14, trackRect.height * bounds.height / max(contentHeight, 1))
            let progress = maxOffset > 0 ? scrollOffset / maxOffset : 0
            let thumbY = trackRect.minY + (trackRect.height - thumbH) * progress
            AppConfig.Colors.keyText.withAlphaComponent(0.45).setFill()
            NSBezierPath(roundedRect: NSRect(x: trackX, y: thumbY, width: trackW, height: thumbH),
                         xRadius: trackW / 2, yRadius: trackW / 2).fill()
        }

        ctx.restoreGraphicsState()
    }

    // MARK: - Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { updateHover(event) }
    override func mouseMoved(with event: NSEvent) { updateHover(event) }
    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != nil { hoveredIndex = nil; needsDisplay = true }
    }

    private func updateHover(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let idx = mouseDidDrag || trackedTouch != nil ? nil : index(at: p)
        if idx != hoveredIndex { hoveredIndex = idx; needsDisplay = true }
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        mouseStart = p
        mouseStartOffset = scrollOffset
        mouseDidDrag = false
        mouseTracking = true
        pressedIndex = index(at: p)
        hoveredIndex = pressedIndex
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard mouseTracking else { return }
        let p = convert(event.locationInWindow, from: nil)
        let dy = p.y - mouseStart.y
        if !mouseDidDrag, abs(dy) > 4 {
            mouseDidDrag = true
            pressedIndex = nil
            hoveredIndex = nil
            NSCursor.closedHand.set()
        }
        if mouseDidDrag {
            setOffset(mouseStartOffset - dy)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseTracking else { return }
        mouseTracking = false
        let p = convert(event.locationInWindow, from: nil)
        let wasDrag = mouseDidDrag
        let chosen = pressedIndex
        mouseDidDrag = false
        pressedIndex = nil
        hoveredIndex = index(at: p)
        needsDisplay = true
        NSCursor.arrow.set()
        if !wasDrag, let i = chosen, items.indices.contains(i) {
            onSelect?(items[i])
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard maxOffset > 0 else { return }
        let raw = event.scrollingDeltaY
        guard raw != 0 else { return }
        let step = event.hasPreciseScrollingDeltas ? raw : raw * 12
        setOffset(scrollOffset - step)
    }

    // MARK: - Direct touch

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
            }
            return
        }
        if let touch = event.touches(matching: .began, in: nil).first {
            trackedTouch = touch.identity
            touchDidDrag = false
            let local = touch.location(in: self)
            touchPoint = local
            touchStart = local
            touchStartOffset = scrollOffset
            pressedIndex = index(at: local)
            hoveredIndex = pressedIndex
            needsDisplay = true
        }
    }

    private func moveTouch(_ touch: NSTouch) {
        let local = touch.location(in: self)
        touchPoint = local
        let dy = local.y - touchStart.y
        if !touchDidDrag, abs(dy) > 5 {
            touchDidDrag = true
            pressedIndex = nil
            hoveredIndex = nil
        }
        if touchDidDrag {
            setOffset(touchStartOffset - dy)
        }
    }

    private func finishTouch(cancelled: Bool) {
        let wasDrag = touchDidDrag
        let chosen = pressedIndex
        trackedTouch = nil
        touchDidDrag = false
        pressedIndex = nil
        hoveredIndex = nil
        needsDisplay = true
        if !wasDrag, !cancelled, let i = chosen, items.indices.contains(i) {
            onSelect?(items[i])
        }
    }
}
