//
//  SuggestionBarView.swift
//  PadKeyboard
//
//  The word-candidate strip of the compact keyboard, laid out the way a
//  phone IME has it: one row of candidates running left to right along the
//  keyboard's top edge. When there are more candidates than fit, the strip
//  scrolls sideways — drag it with a finger or the pointer, or use the
//  scroll wheel — and the arrow keys walk along it. The same view shows the
//  English word predictions and the saved phrases.
//

import AppKit

final class SuggestionBarView: NSView {

    /// Called with the chosen suggestion when a candidate is tapped.
    var onSelect: ((String) -> Void)?

    /// Candidate font size — follows the keyboard zoom (`keyFontSizePrimary`).
    /// The owner refreshes it on every show so a zoomed keyboard's strip is
    /// drawn at the same scale; it used to keep the size it was created with,
    /// so shrinking the keyboard left the candidates huge and clipped.
    var fontSize: CGFloat {
        didSet {
            guard fontSize != oldValue else { return }
            refreshPaddings()
            needsDisplay = true
        }
    }
    private var itemPadding: CGFloat
    private var itemSpacing: CGFloat
    private var sidePadding: CGFloat

    /// Candidate gaps scale with the font, as they always did.
    private func refreshPaddings() {
        itemPadding = (fontSize * 0.25).rounded()
        itemSpacing = (fontSize * 0.1).rounded()
        sidePadding = (fontSize * 0.3).rounded()
    }

    private var items: [String] = []
    private var itemWidths: [CGFloat] = []
    private var titles: [(rest: NSAttributedString, lit: NSAttributedString)] = []
    /// The dimmed text at the strip's left — the pinyin of what is typed on
    /// the 九宫格, so a wrong guess can be seen before picking. It sits on its
    /// own tiny line along the top edge, not inside the candidate row.
    private var caption: String = ""
    /// Height reserved for the caption's line along the top edge; 0 when there
    /// is no caption, so the candidates centre in the whole strip.
    private var captionLineHeight: CGFloat = 0
    /// The candidates' widths plus the gaps between them, without the sides.
    private var contentWidth: CGFloat = 0
    /// How far the row is scrolled right, in points (0 = the first candidate).
    private var scrollOffset: CGFloat = 0
    private var pickedIndex: Int?
    private var hoveredIndex: Int?
    private var pressedIndex: Int?

    // Pointer drag
    private var dragStartX: CGFloat = 0
    private var dragStartOffset: CGFloat = 0
    private var didDrag = false

    // Finger drag (DirectTouchRecognizer)
    private var trackedTouch: Any?
    private var touchStartX: CGFloat = 0
    private var touchStartOffset: CGFloat = 0
    private var touchDidDrag = false
    private var touchPoint: NSPoint = .zero

    init(frame: NSRect, fontSize: CGFloat) {
        self.fontSize = fontSize
        // A candidate's visible gap to the next one is the trailing padding +
        // itemSpacing + the next leading padding. Halve that whole gap from
        // the old 0.5 + 0.2 + 0.5 (= 1.2 × fontSize) to 0.25 + 0.1 + 0.25.
        self.itemPadding = (fontSize * 0.25).rounded()
        self.itemSpacing = (fontSize * 0.1).rounded()
        self.sidePadding = (fontSize * 0.3).rounded()
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = AppConfig.Colors.keyboardBg.darkCGColor
        layer?.masksToBounds = true
        let recognizer = DirectTouchRecognizer(target: nil, action: nil)
        recognizer.onTouches = { [weak self] event in self?.handleTouch(event) }
        addGestureRecognizer(recognizer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Hover needs pointer moves, not just enter/exit: the strip lies in a
        // panel of its own, so it asks for them itself.
        window?.acceptsMouseMovedEvents = true
    }

    /// - Parameters:
    ///   - dockedAbove: the strip rides on the keyboard's top edge, so its top
    ///     corners round and its bottom stays square to the keys; false is the
    ///     other way round for a strip docked below the keyboard.
    ///   - caption: dimmed text drawn before the first candidate and not
    ///     swiped away with them — it says what the candidates are readings of.
    func setSuggestions(_ words: [String], prefixLength: Int, dockedAbove: Bool,
                        cornerRadius: CGFloat, caption: String = "",
                        embeddedInTopBar: Bool = false) {
        items = words
        titles = []
        itemWidths = []
        contentWidth = 0
        scrollOffset = 0
        pickedIndex = nil
        hoveredIndex = nil
        pressedIndex = nil
        self.caption = caption
        captionLineHeight = 0
        if !caption.isEmpty {
            let capFont = NSFont.systemFont(ofSize: fontSize * 0.55, weight: .regular)
            let capSize = (caption as NSString).size(withAttributes: [.font: capFont])
            captionLineHeight = ceil(capSize.height) + 5
        }

        if embeddedInTopBar {
            // The candidate strip is its own borderless panel laid over the
            // top bar: match the keyboard window's top-corner radius so the
            // silhouette lines up instead of poking square corners over it.
            layer?.cornerRadius = cornerRadius
            layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            layer?.backgroundColor = AppConfig.Colors.statusBarBg.darkCGColor
        } else {
            layer?.cornerRadius = min(cornerRadius, bounds.height / 2)
            layer?.maskedCorners = dockedAbove
                ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
                : [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            layer?.backgroundColor = AppConfig.Colors.keyboardBg.darkCGColor
        }

        guard !words.isEmpty else { needsDisplay = true; return }

        let para = NSMutableParagraphStyle()
        para.alignment = .left
        para.lineBreakMode = .byClipping

        for word in words {
            let ns = word as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .regular),
                .foregroundColor: AppConfig.Colors.candidateRest,   // what is not typed yet is dimmed
                .paragraphStyle: para,
            ]
            let rest = NSMutableAttributedString(string: word, attributes: attributes)
            let bright = max(0, min(prefixLength, ns.length))        // already-typed prefix stays bright
            if bright > 0 {
                rest.addAttribute(.foregroundColor, value: AppConfig.Colors.candidateBright,
                                  range: NSRange(location: 0, length: bright))
            }
            // Under the pointer, or picked with the arrow keys, the whole
            // candidate lights up, as well as its background.
            let lit = NSMutableAttributedString(string: word, attributes: attributes)
            lit.addAttribute(.foregroundColor, value: AppConfig.Colors.candidateBright,
                             range: NSRange(location: 0, length: ns.length))
            titles.append((rest, lit))
            itemWidths.append(ceil(lit.size().width) + itemPadding * 2)
        }
        contentWidth = itemWidths.reduce(0, +) + itemSpacing * CGFloat(max(0, itemWidths.count - 1))
        needsDisplay = true
    }

    /// How many candidates the strip holds.
    var itemCount: Int { items.count }

    // MARK: - Geometry

    private var maxOffset: CGFloat {
        max(0, contentWidth + sidePadding * 2 - bounds.width)
    }

    private func clampOffset(_ x: CGFloat) -> CGFloat { min(max(0, x), maxOffset) }

    /// The strip's height left to the candidate row once the caption's line
    /// (if any) is taken off the top.
    private var candidateAreaHeight: CGFloat { bounds.height - captionLineHeight }

    /// A candidate's pill in view coordinates (its text sits inside it).
    private func itemRect(_ i: Int) -> NSRect {
        var x = sidePadding
        for j in 0..<i { x += itemWidths[j] + itemSpacing }
        return NSRect(x: x - scrollOffset, y: 0, width: itemWidths[i], height: candidateAreaHeight)
    }

    private func itemIndex(at point: NSPoint) -> Int? {
        guard point.y <= candidateAreaHeight else { return nil }   // the caption line is not a candidate
        guard point.x >= sidePadding - scrollOffset else { return nil }
        for i in itemWidths.indices where itemRect(i).contains(point) { return i }
        return nil
    }

    /// Scroll just enough to bring a candidate fully into view.
    private func scrollToShow(_ i: Int) {
        var x = sidePadding
        for j in 0..<i { x += itemWidths[j] + itemSpacing }
        let w = itemWidths[i]
        if x - sidePadding < scrollOffset { scrollOffset = clampOffset(x - sidePadding) }
        if x + w + sidePadding > scrollOffset + bounds.width {
            scrollOffset = clampOffset(x + w + sidePadding - bounds.width)
        }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !titles.isEmpty || !caption.isEmpty else { return }
        let areaTop = candidateAreaHeight
        // The pinyin sits on its own tiny line at the top-left; the candidate
        // row runs beneath it, full width, so no pinyin is mixed in.
        if !caption.isEmpty {
            let capFont = NSFont.systemFont(ofSize: fontSize * 0.55, weight: .regular)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: capFont,
                .foregroundColor: AppConfig.Colors.candidateCaption,
            ]
            let size = (caption as NSString).size(withAttributes: attributes)
            (caption as NSString).draw(
                at: NSPoint(x: sidePadding, y: areaTop + (captionLineHeight - size.height) / 2),
                withAttributes: attributes)
        }
        let pillHeight = max(0, areaTop - 6)
        let pillRadius = min(6, pillHeight / 2)
        for i in titles.indices {
            let rect = itemRect(i)
            guard rect.maxX >= 0, rect.minX <= bounds.width else { continue }
            let highlighted = i == pickedIndex || i == hoveredIndex
            if highlighted {
                let pill = NSBezierPath(roundedRect: NSRect(x: rect.minX, y: (areaTop - pillHeight) / 2,
                                                            width: rect.width, height: pillHeight),
                                        xRadius: pillRadius, yRadius: pillRadius)
                AppConfig.Colors.keyHover.setFill()
                pill.fill()
            }
            let title = highlighted ? titles[i].lit : titles[i].rest
            let size = title.size()
            title.draw(at: NSPoint(x: rect.minX + itemPadding, y: (areaTop - size.height) / 2))
        }
    }

    /// Light the candidate chosen with the arrow keys, as the pointer lights one.
    func pick(_ index: Int?) {
        pickedIndex = index
        if let index, itemWidths.indices.contains(index) { scrollToShow(index) }
        needsDisplay = true
    }

    // MARK: - Pointer

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas
            .filter { $0.owner === self }
            .forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) { updateHover(event) }
    override func mouseMoved(with event: NSEvent) { updateHover(event) }

    override func mouseExited(with event: NSEvent) {
        if hoveredIndex != nil { hoveredIndex = nil; needsDisplay = true }
        if !KeyButton.isDraggingWindow { NSCursor.arrow.set() }
    }

    private func updateHover(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let idx = didDrag || trackedTouch != nil ? nil : itemIndex(at: p)
        if idx != hoveredIndex { hoveredIndex = idx; needsDisplay = true }
        if idx != nil { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        dragStartX = p.x
        dragStartOffset = scrollOffset
        didDrag = false
        pressedIndex = itemIndex(at: p)
        hoveredIndex = pressedIndex
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let dx = p.x - dragStartX
        if !didDrag, abs(dx) > 3 {
            didDrag = true
            pressedIndex = nil
            hoveredIndex = nil
            NSCursor.closedHand.set()
        }
        if didDrag {
            scrollOffset = clampOffset(dragStartOffset - dx)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let wasDrag = didDrag
        didDrag = false
        if wasDrag {
            if !KeyButton.isDraggingWindow { NSCursor.pointingHand.set() }
            pressedIndex = nil
            hoveredIndex = itemIndex(at: p)
            needsDisplay = true
            return
        }
        pressedIndex = nil
        hoveredIndex = itemIndex(at: p)
        needsDisplay = true
        if let i = itemIndex(at: p), items.indices.contains(i) {
            onSelect?(items[i])
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard maxOffset > 0 else { return }
        let raw = event.scrollingDeltaX != 0 ? event.scrollingDeltaX : event.scrollingDeltaY
        guard raw != 0 else { return }
        let step = event.hasPreciseScrollingDeltas ? raw : raw * 12
        let next = clampOffset(scrollOffset - step)
        if next != scrollOffset {
            scrollOffset = next
            needsDisplay = true
        }
    }

    // MARK: - Finger (touchscreen)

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
            touchStartX = local.x
            touchStartOffset = scrollOffset
            pressedIndex = itemIndex(at: local)
            hoveredIndex = pressedIndex
            needsDisplay = true
        }
    }

    private func moveTouch(_ touch: NSTouch) {
        let local = touch.location(in: self)
        touchPoint = local
        let dx = local.x - touchStartX
        if !touchDidDrag, abs(dx) > 5 {
            touchDidDrag = true
            pressedIndex = nil
            hoveredIndex = nil
        }
        if touchDidDrag {
            scrollOffset = clampOffset(touchStartOffset - dx)
            needsDisplay = true
        }
    }

    private func finishTouch(cancelled: Bool) {
        let local = touchPoint
        let wasDrag = touchDidDrag
        trackedTouch = nil
        touchDidDrag = false
        pressedIndex = nil
        hoveredIndex = nil
        needsDisplay = true
        if !wasDrag, !cancelled, let i = itemIndex(at: local), items.indices.contains(i) {
            onSelect?(items[i])
        }
    }
}
