//
//  KeyboardAreaPanels.swift
//  PadKeyboard
//
//  Full-keyboard-area tools reached from the top bar: the keyboard chooser,
//  the emoji grid and the clipboard / common-phrases panel.
//

import AppKit
import PadKeyboardCore

enum KeyboardAreaPanelKind {
    case keyboard
    case emoji
    case clipboard
}

// MARK: - Shared drawing helpers

private enum PanelDraw {
    static func fill(_ rect: NSRect, radius: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    static func stroke(_ rect: NSRect, radius: CGFloat, color: NSColor, lineWidth: CGFloat) {
        color.setStroke()
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        path.lineWidth = lineWidth
        path.stroke()
    }

    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .medium,
                       color: NSColor) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return base.withSymbolConfiguration(cfg)
    }

    static func drawSymbol(_ name: String, in rect: NSRect, size: CGFloat,
                           weight: NSFont.Weight = .medium, color: NSColor) {
        guard let image = symbol(name, size: size, weight: weight, color: color) else { return }
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: nil)
    }

    static func text(_ string: String, in rect: NSRect, font: NSFont, color: NSColor,
                     alignment: NSTextAlignment = .center,
                     lineBreak: NSLineBreakMode = .byTruncatingTail,
                     options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = lineBreak
        style.lineSpacing = 1
        (string as NSString).draw(with: rect, options: options,
                                  attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}

/// Common mouse / direct-touch plumbing for the full-area panels. Coordinates
/// are flipped (origin top-left) so layout is written like a phone UI.
class AreaPanelView: NSView {
    private var trackedTouch: Any?
    private var pressStart: NSPoint?
    private var pressDragging = false
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = AppConfig.Colors.keyboardBg.darkCGColor
        let recognizer = DirectTouchRecognizer(target: nil, action: nil)
        recognizer.onTouches = { [weak self] event in self?.handleTouch(event) }
        addGestureRecognizer(recognizer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        pointerHover(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseMoved(with event: NSEvent) {
        pointerHover(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) { pointerHover(at: nil) }

    override func mouseDown(with event: NSEvent) {
        beginPointer(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseDragged(with event: NSEvent) {
        movePointer(to: convert(event.locationInWindow, from: nil))
    }
    override func mouseUp(with event: NSEvent) {
        endPointer(at: convert(event.locationInWindow, from: nil), cancelled: false)
    }

    // MARK: Overridable interaction hooks
    func pointerDown(at point: NSPoint) {}
    func pointerDragged(to point: NSPoint, from start: NSPoint, dragging: Bool) {}
    func pointerUp(at point: NSPoint, start: NSPoint, dragging: Bool, cancelled: Bool) {}
    func pointerHover(at point: NSPoint?) {}

    // MARK: Direct touch

    private func isTracked(_ touch: NSTouch) -> Bool {
        guard let trackedTouch else { return false }
        return (trackedTouch as AnyObject).isEqual(touch.identity as AnyObject)
    }

    private func touchLocation(_ touch: NSTouch) -> NSPoint {
        let screen = touchScreenPoint(touch, in: self)
        guard let window else { return .zero }
        return convert(window.convertPoint(fromScreen: screen), from: nil)
    }

    private func handleTouch(_ event: NSEvent) {
        if trackedTouch != nil {
            let ended = event.touches(matching: .ended, in: nil)
            let cancelled = event.touches(matching: .cancelled, in: nil)
            if ended.union(cancelled).contains(where: isTracked) {
                let last = event.touches(matching: [.moved, .stationary], in: nil).first(where: isTracked)
                let p = last.map(touchLocation) ?? lastKnownTouchPoint ?? .zero
                let start = pressStart ?? p
                let wasDragging = pressDragging
                trackedTouch = nil
                pressStart = nil
                pressDragging = false
                lastKnownTouchPoint = nil
                pointerUp(at: p, start: start, dragging: wasDragging,
                          cancelled: cancelled.contains(where: isTracked))
            } else if let touch = event.touches(matching: [.moved, .stationary], in: nil).first(where: isTracked) {
                let p = touchLocation(touch)
                lastKnownTouchPoint = p
                movePointer(to: p)
            }
            return
        }
        if let touch = event.touches(matching: .began, in: nil).first {
            trackedTouch = touch.identity
            let p = touchLocation(touch)
            lastKnownTouchPoint = p
            beginPointer(at: p)
        }
    }

    private var lastKnownTouchPoint: NSPoint?

    private func beginPointer(at point: NSPoint) {
        pressStart = point
        pressDragging = false
        pointerDown(at: point)
    }

    private func movePointer(to point: NSPoint) {
        guard let start = pressStart else { return }
        if !pressDragging, abs(point.x - start.x) > 4 || abs(point.y - start.y) > 4 {
            pressDragging = true
        }
        pointerDragged(to: point, from: start, dragging: pressDragging)
    }

    private func endPointer(at point: NSPoint, cancelled: Bool) {
        guard let start = pressStart else { return }
        let wasDragging = pressDragging
        pressStart = nil
        pressDragging = false
        pointerUp(at: point, start: start, dragging: wasDragging, cancelled: cancelled)
    }
}

// MARK: - Keyboard chooser

final class KeyboardTypePanelView: AreaPanelView {

    struct Choice {
        let id: UUID
        let title: String
        let subtitle: String
        let symbol: String
    }

    var onSelect: ((UUID) -> Void)?

    private let choices: [Choice] = [
        .init(id: KeyboardLayout.nineKeyID, title: "九宫格拼音", subtitle: "9 键", symbol: "square.grid.3x3.fill"),
        .init(id: KeyboardLayout.pinyin26ID, title: "全键盘拼音", subtitle: "26 键", symbol: "keyboard.fill"),
    ]
    private let selectedID: UUID
    private var hovered = -1
    private var tileRects: [NSRect] = []

    init(frame: NSRect, selectedID: UUID) {
        self.selectedID = selectedID
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        tileRects = computeTiles()
    }

    private func computeTiles() -> [NSRect] {
        let margin: CGFloat = 14
        let gap: CGFloat = 10
        let tileW = (bounds.width - margin * 2 - gap) / 2
        let tileH = min(100, max(76, bounds.height * 0.56))
        let y = (bounds.height - tileH) / 2 - 5
        return (0..<2).map { i in
            NSRect(x: margin + CGFloat(i) * (tileW + gap), y: y, width: tileW, height: tileH)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        AppConfig.Colors.keyboardBg.darkResolved.setFill()
        NSBezierPath(rect: bounds).fill()
        if tileRects.count != choices.count { tileRects = computeTiles() }
        let keyText = AppConfig.Colors.keyText.darkResolved
        let secondary = AppConfig.Colors.keySecondaryText.darkResolved

        for (i, rect) in tileRects.enumerated() {
            let selected = choices[i].id == selectedID
            let background: NSColor
            if selected {
                background = NSColor.systemBlue.withAlphaComponent(0.24)
            } else if hovered == i {
                background = AppConfig.Colors.keyHover.darkResolved
            } else {
                background = AppConfig.Colors.keyNormal.darkResolved
            }
            PanelDraw.fill(rect, radius: 10, color: background)
            if selected {
                PanelDraw.stroke(rect, radius: 10, color: .systemBlue, lineWidth: 1.6)
            }

            let iconRect = NSRect(x: rect.midX - 15, y: rect.minY + 13, width: 30, height: 26)
            PanelDraw.drawSymbol(choices[i].symbol, in: iconRect, size: 22,
                                 weight: .medium, color: selected ? .white : keyText)
            PanelDraw.text(choices[i].title,
                           in: NSRect(x: rect.minX + 4, y: rect.minY + 43, width: rect.width - 8, height: 18),
                           font: .systemFont(ofSize: 12.5, weight: .semibold), color: keyText)
            PanelDraw.text(choices[i].subtitle,
                           in: NSRect(x: rect.minX + 4, y: rect.minY + 62, width: rect.width - 8, height: 15),
                           font: .systemFont(ofSize: 10, weight: .regular), color: secondary)
        }

        let footer = "目前支持九宫格与全键盘拼音"
        PanelDraw.text(footer,
                       in: NSRect(x: 8, y: bounds.height - 21, width: bounds.width - 16, height: 14),
                       font: .systemFont(ofSize: 10), color: secondary)
    }

    private func tileIndex(at point: NSPoint) -> Int? {
        if tileRects.count != choices.count { tileRects = computeTiles() }
        return tileRects.firstIndex(where: { $0.contains(point) })
    }

    override func pointerDown(at point: NSPoint) {}
    override func pointerHover(at point: NSPoint?) {
        let next = point.flatMap(tileIndex) ?? -1
        if next != hovered { hovered = next; needsDisplay = true }
    }
    override func pointerUp(at point: NSPoint, start: NSPoint, dragging: Bool, cancelled: Bool) {
        guard !dragging, !cancelled, let i = tileIndex(at: point) else { return }
        onSelect?(choices[i].id)
    }
}

// MARK: - Emoji grid

final class EmojiPanelView: AreaPanelView {

    static let emojis: [String] = [
        "😀", "😁", "😂", "🤣", "😊", "😍", "😘", "😎", "🤔", "😅",
        "😢", "😭", "😡", "😱", "😴", "🥰", "😉", "😋", "🤗", "🙄",
        "😃", "😄", "😆", "😌", "😔", "😪", "😷", "🤒", "🤢", "🥳",
        "🤩", "🤓", "🧐", "😇", "😈", "👻", "💀", "🤖", "🎃", "😺",
        "😸", "😹", "😻", "😼", "😽", "🙀", "😿", "😾", "🙈", "🙉",
        "👍", "👎", "👌", "🙏", "👏", "💪", "❤️", "💔", "🎉", "🔥",
        "🌸", "🌟", "✨", "🍎", "🍺", "☕", "🍜", "🎵", "📱", "💤",
        "👋", "🤚", "🖐", "✋", "🖖", "✌️", "🤞", "🤟", "🤘", "🤙",
        "👈", "👉", "👆", "👇", "☝️", "✊", "👊", "🤛", "🤜", "🙌",
        "👐", "🤝", "💯", "💥", "💫", "💦", "💨", "💬", "💭", "👀",
    ]

    var onSelect: ((String) -> Void)?

    private let columns = 6
    private var scrollOffset: CGFloat = 0
    private var hovered = -1
    private var pressed: Int?
    private var lastDragPoint: NSPoint?

    private var cellWidth: CGFloat { bounds.width / CGFloat(columns) }
    private var cellHeight: CGFloat { max(34, cellWidth * 0.86) }
    private var rowCount: Int { Int(ceil(Double(Self.emojis.count) / Double(columns))) }
    private var contentHeight: CGFloat { CGFloat(rowCount) * cellHeight }
    private var maxOffset: CGFloat { max(0, contentHeight - bounds.height) }

    override func layout() {
        super.layout()
        clampScroll()
    }

    private func clampScroll() {
        scrollOffset = min(max(0, scrollOffset), maxOffset)
    }

    private func cellRect(_ index: Int) -> NSRect {
        let row = index / columns
        let col = index % columns
        return NSRect(x: CGFloat(col) * cellWidth,
                      y: CGFloat(row) * cellHeight - scrollOffset,
                      width: cellWidth, height: cellHeight)
    }

    private func index(at point: NSPoint) -> Int? {
        guard bounds.contains(point) else { return nil }
        let row = Int((point.y + scrollOffset) / cellHeight)
        let col = Int(point.x / cellWidth)
        let i = row * columns + col
        guard row >= 0, row < rowCount, col >= 0, col < columns, i < Self.emojis.count else { return nil }
        return i
    }

    override func draw(_ dirtyRect: NSRect) {
        AppConfig.Colors.keyboardBg.darkResolved.setFill()
        NSBezierPath(rect: bounds).fill()
        guard bounds.width > 0, bounds.height > 0 else { return }

        NSGraphicsContext.current?.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        let textColor = AppConfig.Colors.keyText.darkResolved
        let fontSize = min(cellWidth, cellHeight) * 0.56
        let font = NSFont.systemFont(ofSize: fontSize)

        for (i, emoji) in Self.emojis.enumerated() {
            let rect = cellRect(i)
            let padded = rect.insetBy(dx: 3, dy: 2)
            if i == pressed {
                PanelDraw.fill(padded, radius: 7, color: NSColor.systemBlue.withAlphaComponent(0.35))
            } else if i == hovered {
                PanelDraw.fill(padded, radius: 7, color: AppConfig.Colors.keyHover.darkResolved)
            }
            let drawRect = rect.insetBy(dx: 0, dy: (cellHeight - fontSize * 1.32) / 2)
            PanelDraw.text(emoji, in: drawRect, font: font, color: textColor,
                           lineBreak: .byClipping)
        }
        NSGraphicsContext.current?.restoreGraphicsState()

        if maxOffset > 0 {
            let track = NSRect(x: bounds.width - 3, y: 4, width: 2, height: bounds.height - 8)
            PanelDraw.fill(track, radius: 1, color: NSColor(white: 1, alpha: 0.10))
            let frac = bounds.height / contentHeight
            let thumbH = max(16, track.height * frac)
            let thumbY = 4 + (track.height - thumbH) * (scrollOffset / maxOffset)
            PanelDraw.fill(NSRect(x: bounds.width - 3, y: thumbY, width: 2, height: thumbH),
                           radius: 1, color: NSColor(white: 1, alpha: 0.42))
        }
    }

    override func pointerDown(at point: NSPoint) {
        pressed = index(at: point)
        lastDragPoint = point
        needsDisplay = true
    }

    override func pointerDragged(to point: NSPoint, from start: NSPoint, dragging: Bool) {
        guard dragging else { return }
        if pressed != nil { pressed = nil; needsDisplay = true }
        let last = lastDragPoint ?? point
        scrollOffset -= point.y - last.y
        lastDragPoint = point
        clampScroll()
        needsDisplay = true
    }

    override func pointerUp(at point: NSPoint, start: NSPoint, dragging: Bool, cancelled: Bool) {
        let i = pressed
        pressed = nil
        lastDragPoint = nil
        needsDisplay = true
        guard !dragging, !cancelled, let i, let tapped = index(at: point), tapped == i else { return }
        onSelect?(Self.emojis[i])
    }

    override func pointerHover(at point: NSPoint?) {
        let next = point.flatMap(index) ?? -1
        if next != hovered { hovered = next; needsDisplay = true }
    }

    override func scrollWheel(with event: NSEvent) {
        guard maxOffset > 0 else { return }
        scrollOffset -= event.scrollingDeltaY
        clampScroll()
        needsDisplay = true
    }
}

// MARK: - Clipboard / phrases panel

final class ClipboardPanelView: AreaPanelView {

    enum Tab { case clipboard, phrases }

    var onInsert: ((String) -> Void)?
    var onClose: (() -> Void)?
    var onAddPhrase: ((String) -> [String])?
    var onDeleteClipboard: ((Int) -> [String])?
    var onDeletePhrases: ((Int) -> [String])?
    var onClearClipboard: (() -> [String])?
    var onClearPhrases: (() -> [String])?

    private(set) var items: [String]
    private(set) var phrases: [String]
    private var tab: Tab = .clipboard
    private var scrollOffset: CGFloat = 0
    private var selectedIndex: Int?
    private var clearMode = false
    private var hoveredRow = -1
    private var hoveredArea = ""
    private var pressedArea = ""
    private var lastDragPoint: NSPoint?

    private let topBarHeight: CGFloat = 30
    private let actionBarHeight: CGFloat = 31
    private let rowHeight: CGFloat = 38
    private let rowGap: CGFloat = 4
    private let listPadding: CGFloat = 4
    private let sideMargin: CGFloat = 8

    init(frame: NSRect, items: [String], phrases: [String]) {
        self.items = items
        self.phrases = phrases
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Data

    private var rows: [String] { tab == .clipboard ? items : phrases }
    private var hasActionBar: Bool { selectedIndex != nil || clearMode }
    private var listRect: NSRect {
        let bottom = bounds.height - (hasActionBar ? actionBarHeight : 0)
        return NSRect(x: 0, y: topBarHeight, width: bounds.width, height: max(0, bottom - topBarHeight))
    }
    private var contentHeight: CGFloat {
        guard !rows.isEmpty else { return 0 }
        return listPadding * 2 + CGFloat(rows.count) * rowHeight + CGFloat(rows.count - 1) * rowGap
    }
    private var maxOffset: CGFloat { max(0, contentHeight - listRect.height) }

    private func clampScroll() {
        scrollOffset = min(max(0, scrollOffset), maxOffset)
    }

    func setItems(_ newItems: [String]) {
        guard newItems != items else { return }
        items = newItems
        selectedIndex = nil
        clearMode = false
        clampScroll()
        needsDisplay = true
    }

    func setPhrases(_ newPhrases: [String]) {
        guard newPhrases != phrases else { return }
        phrases = newPhrases
        selectedIndex = nil
        clearMode = false
        clampScroll()
        needsDisplay = true
    }

    // MARK: Geometry

    private var closeRect: NSRect { NSRect(x: 8, y: 3, width: 24, height: 24) }
    private var moreRect: NSRect { NSRect(x: bounds.width - 32, y: 3, width: 24, height: 24) }
    private var segmentRect: NSRect {
        let w: CGFloat = min(140, bounds.width - 78)
        return NSRect(x: (bounds.width - w) / 2, y: 3, width: w, height: 24)
    }
    private var clipboardTabRect: NSRect {
        let r = segmentRect
        return NSRect(x: r.minX, y: r.minY, width: r.width / 2, height: r.height)
    }
    private var phrasesTabRect: NSRect {
        let r = segmentRect
        return NSRect(x: r.midX, y: r.minY, width: r.width / 2, height: r.height)
    }
    private var actionBarY: CGFloat { bounds.height - actionBarHeight }
    private var addPhraseRect: NSRect {
        let w = min(92, max(0, bounds.width * 0.36))
        return NSRect(x: sideMargin, y: actionBarY + 4, width: w, height: 23)
    }
    private var deleteRect: NSRect {
        NSRect(x: bounds.width - sideMargin - 68, y: actionBarY + 4, width: 68, height: 23)
    }
    private var cancelClearRect: NSRect { NSRect(x: sideMargin, y: actionBarY + 4, width: 58, height: 23) }
    private var clearAllRect: NSRect {
        NSRect(x: bounds.width - sideMargin - 118, y: actionBarY + 4, width: 118, height: 23)
    }

    private func rowRect(_ index: Int) -> NSRect {
        let y = listRect.minY + listPadding + CGFloat(index) * (rowHeight + rowGap) - scrollOffset
        return NSRect(x: sideMargin, y: y, width: bounds.width - sideMargin * 2, height: rowHeight)
    }
    private func menuRect(for index: Int) -> NSRect {
        let r = rowRect(index)
        return NSRect(x: r.maxX - 28, y: r.minY + (rowHeight - 26) / 2, width: 26, height: 26)
    }
    private func ensureRowVisible(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        let r = rowRect(index)
        let visible = listRect
        if r.maxY > visible.maxY { scrollOffset += r.maxY - visible.maxY }
        else if r.minY < visible.minY { scrollOffset -= visible.minY - r.minY }
        clampScroll()
    }
    private func rowIndex(at point: NSPoint) -> Int? {
        guard listRect.contains(point), !rows.isEmpty else { return nil }
        let local = point.y - listRect.minY - listPadding + scrollOffset
        guard local >= 0 else { return nil }
        let i = Int(local / (rowHeight + rowGap))
        guard i >= 0, i < rows.count else { return nil }
        let r = rowRect(i)
        guard r.contains(point) else { return nil }
        return i
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        AppConfig.Colors.keyboardBg.darkResolved.setFill()
        NSBezierPath(rect: bounds).fill()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let keyText = AppConfig.Colors.keyText.darkResolved
        let secondary = AppConfig.Colors.keySecondaryText.darkResolved
        let chipBg = AppConfig.Colors.layoutChipBg.darkResolved

        // Top bar
        PanelDraw.fill(closeRect, radius: closeRect.width / 2, color: chipBg)
        PanelDraw.drawSymbol("chevron.down", in: closeRect.insetBy(dx: 5, dy: 5),
                             size: 12, weight: .semibold, color: AppConfig.Colors.barIconTint.darkResolved)
        PanelDraw.stroke(NSRect(x: 0, y: topBarHeight - 0.5, width: bounds.width, height: 0.5),
                         radius: 0, color: AppConfig.Colors.keyHover.darkResolved.withAlphaComponent(0.35),
                         lineWidth: 0.5)

        PanelDraw.fill(segmentRect, radius: 7, color: chipBg)
        for (rect, title, active) in [(clipboardTabRect, "剪贴板", tab == .clipboard),
                                      (phrasesTabRect, "常用语", tab == .phrases)] {
            if active {
                PanelDraw.fill(rect.insetBy(dx: 2, dy: 2), radius: 5,
                               color: AppConfig.Colors.keyHover.darkResolved)
            }
            PanelDraw.text(title, in: NSRect(x: rect.minX, y: rect.minY + 4, width: rect.width, height: 16),
                           font: .systemFont(ofSize: 12, weight: active ? .semibold : .regular),
                           color: active ? keyText : secondary)
        }

        let moreBg: NSColor = clearMode ? NSColor.systemBlue.withAlphaComponent(0.78)
            : (hoveredArea == "more" ? AppConfig.Colors.keyHover.darkResolved : chipBg)
        PanelDraw.fill(moreRect, radius: 12, color: moreBg)
        PanelDraw.drawSymbol("ellipsis", in: moreRect.insetBy(dx: 5, dy: 5),
                             size: 12, weight: .semibold, color: clearMode ? .white : AppConfig.Colors.barIconTint.darkResolved)

        // List
        if rows.isEmpty {
            let message = tab == .clipboard
                ? "暂无剪贴板内容\n复制文字后会出现在这里"
                : "暂无常用语\n在剪贴板条目点「＋ 常用语」添加"
            PanelDraw.text(message,
                           in: NSRect(x: 14, y: listRect.midY - 26, width: bounds.width - 28, height: 52),
                           font: .systemFont(ofSize: 12), color: secondary,
                           lineBreak: .byWordWrapping)
        } else {
            NSGraphicsContext.current?.saveGraphicsState()
            NSBezierPath(rect: listRect).addClip()
            for (i, text) in rows.enumerated() {
                let rect = rowRect(i)
                guard rect.maxY >= listRect.minY - 1, rect.minY <= listRect.maxY + 1 else { continue }
                let selected = selectedIndex == i
                let bg: NSColor = selected ? NSColor.systemBlue.withAlphaComponent(0.24)
                    : (hoveredRow == i ? AppConfig.Colors.keyHover.darkResolved
                        : AppConfig.Colors.keyNormal.darkResolved)
                PanelDraw.fill(rect, radius: 6, color: bg)
                if selected { PanelDraw.stroke(rect, radius: 6, color: .systemBlue, lineWidth: 1.2) }

                let textRect = NSRect(x: rect.minX + 8, y: rect.minY + 5,
                                      width: rect.width - 42, height: rect.height - 10)
                PanelDraw.text(text, in: textRect, font: .systemFont(ofSize: 12), color: keyText,
                               alignment: .left, lineBreak: .byTruncatingTail)

                let mRect = menuRect(for: i)
                if hoveredArea == "rowMenu:\(i)" || selectedIndex == i {
                    PanelDraw.fill(mRect.insetBy(dx: 1, dy: 1), radius: 5,
                                   color: AppConfig.Colors.keyHover.darkResolved)
                }
                PanelDraw.drawSymbol("ellipsis", in: mRect.insetBy(dx: 6, dy: 6),
                                     size: 12, weight: .semibold, color: secondary)
            }
            NSGraphicsContext.current?.restoreGraphicsState()

            if maxOffset > 0 {
                let track = NSRect(x: bounds.width - 4, y: listRect.minY + 3,
                                   width: 2, height: listRect.height - 6)
                PanelDraw.fill(track, radius: 1, color: NSColor(white: 1, alpha: 0.08))
                let thumbH = max(16, track.height * listRect.height / contentHeight)
                let thumbY = track.minY + (track.height - thumbH) * (scrollOffset / maxOffset)
                PanelDraw.fill(NSRect(x: track.minX, y: thumbY, width: 2, height: thumbH),
                               radius: 1, color: NSColor(white: 1, alpha: 0.42))
            }
        }

        // Bottom action bar
        guard hasActionBar else { return }
        PanelDraw.stroke(NSRect(x: 0, y: actionBarY, width: bounds.width, height: 0.5),
                         radius: 0, color: AppConfig.Colors.keyHover.darkResolved.withAlphaComponent(0.35),
                         lineWidth: 0.5)
        if clearMode {
            PanelDraw.fill(cancelClearRect, radius: 6, color: chipBg)
            PanelDraw.text("取消", in: NSRect(x: cancelClearRect.minX, y: cancelClearRect.minY + 3,
                                              width: cancelClearRect.width, height: 17),
                           font: .systemFont(ofSize: 11.5, weight: .medium), color: keyText)
            PanelDraw.fill(clearAllRect, radius: 6, color: NSColor.systemRed.withAlphaComponent(0.86))
            let label = tab == .clipboard ? "清空剪贴板" : "清空常用语"
            PanelDraw.text(label, in: NSRect(x: clearAllRect.minX, y: clearAllRect.minY + 3,
                                             width: clearAllRect.width, height: 17),
                           font: .systemFont(ofSize: 11.5, weight: .semibold), color: .white)
        } else if let selected = selectedIndex, rows.indices.contains(selected) {
            if tab == .clipboard {
                PanelDraw.fill(addPhraseRect, radius: 6, color: chipBg)
                PanelDraw.text("＋ 常用语", in: NSRect(x: addPhraseRect.minX, y: addPhraseRect.minY + 3,
                                                      width: addPhraseRect.width, height: 17),
                               font: .systemFont(ofSize: 11.5, weight: .medium), color: keyText)
            }
            PanelDraw.fill(deleteRect, radius: 6, color: NSColor.systemRed.withAlphaComponent(0.86))
            PanelDraw.drawSymbol("trash", in: NSRect(x: deleteRect.minX + 10, y: deleteRect.minY + 4,
                                                     width: 15, height: 15),
                                 size: 11, weight: .semibold, color: .white)
            PanelDraw.text("删除", in: NSRect(x: deleteRect.minX + 27, y: deleteRect.minY + 3,
                                             width: 34, height: 17),
                           font: .systemFont(ofSize: 11.5, weight: .semibold), color: .white,
                           alignment: .left)
        }
    }

    // MARK: Hit testing

    private func area(at point: NSPoint) -> String {
        if closeRect.contains(point) { return "close" }
        if clipboardTabRect.contains(point) { return "tabClipboard" }
        if phrasesTabRect.contains(point) { return "tabPhrases" }
        if moreRect.contains(point) { return "more" }
        if hasActionBar {
            if clearMode {
                if cancelClearRect.contains(point) { return "cancelClear" }
                if clearAllRect.contains(point) { return "clearAll" }
            } else if selectedIndex != nil {
                if tab == .clipboard, addPhraseRect.contains(point) { return "addPhrase" }
                if deleteRect.contains(point) { return "deleteItem" }
            }
        }
        if let i = rowIndex(at: point) {
            if menuRect(for: i).contains(point) { return "rowMenu:\(i)" }
            return "row:\(i)"
        }
        return ""
    }

    override func pointerDown(at point: NSPoint) {
        pressedArea = area(at: point)
        lastDragPoint = point
        needsDisplay = true
    }

    override func pointerDragged(to point: NSPoint, from start: NSPoint, dragging: Bool) {
        guard dragging else { return }
        if pressedArea.hasPrefix("row") { pressedArea = ""; needsDisplay = true }
        guard listRect.contains(start), maxOffset > 0 else { lastDragPoint = point; return }
        let last = lastDragPoint ?? point
        scrollOffset -= point.y - last.y
        lastDragPoint = point
        clampScroll()
        needsDisplay = true
    }

    override func pointerUp(at point: NSPoint, start: NSPoint, dragging: Bool, cancelled: Bool) {
        pressedArea = ""
        lastDragPoint = nil
        if dragging { needsDisplay = true; return }
        guard !cancelled else { needsDisplay = true; return }
        handleTap(at: point)
        clampScroll()
        needsDisplay = true
    }

    override func pointerHover(at point: NSPoint?) {
        let nextRow = point.flatMap(rowIndex) ?? -1
        let nextArea = point.map(area) ?? ""
        if nextRow != hoveredRow || nextArea != hoveredArea {
            hoveredRow = nextRow
            hoveredArea = nextArea
            needsDisplay = true
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard maxOffset > 0 else { return }
        scrollOffset -= event.scrollingDeltaY
        clampScroll()
        needsDisplay = true
    }

    private func handleTap(at point: NSPoint) {
        let target = area(at: point)
        switch target {
        case "close":
            onClose?()
        case "tabClipboard":
            if tab != .clipboard {
                tab = .clipboard; selectedIndex = nil; clearMode = false; scrollOffset = 0
            }
        case "tabPhrases":
            if tab != .phrases {
                tab = .phrases; selectedIndex = nil; clearMode = false; scrollOffset = 0
            }
        case "more":
            clearMode.toggle()
            selectedIndex = nil
            if clearMode { scrollOffset = min(scrollOffset, maxOffset) }
        case "cancelClear":
            clearMode = false
        case "clearAll":
            let wasClipboard = tab == .clipboard
            if wasClipboard {
                items = onClearClipboard?() ?? []
            } else {
                phrases = onClearPhrases?() ?? []
            }
            clearMode = false
            selectedIndex = nil
            scrollOffset = 0
        case "addPhrase":
            guard let selected = selectedIndex, rows.indices.contains(selected) else { return }
            let text = rows[selected]
            let updated = onAddPhrase?(text) ?? phrases
            phrases = updated
            tab = .phrases
            selectedIndex = nil
            clearMode = false
            scrollOffset = 0
        case "deleteItem":
            guard let selected = selectedIndex, rows.indices.contains(selected) else { return }
            if tab == .clipboard {
                items = onDeleteClipboard?(selected) ?? items
            } else {
                phrases = onDeletePhrases?(selected) ?? phrases
            }
            selectedIndex = nil
            clearMode = false
            clampScroll()
        default:
            if target.hasPrefix("rowMenu:") {
                guard let i = Int(target.dropFirst("rowMenu:".count)) else { return }
                selectedIndex = (selectedIndex == i) ? nil : i
                clearMode = false
                if let selectedIndex { ensureRowVisible(selectedIndex) }
            } else if target.hasPrefix("row:") {
                guard let i = Int(target.dropFirst("row:".count)), rows.indices.contains(i) else { return }
                onInsert?(rows[i])
            } else {
                selectedIndex = nil
                clearMode = false
            }
        }
    }
}
