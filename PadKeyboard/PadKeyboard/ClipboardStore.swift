//
//  ClipboardStore.swift
//  PadKeyboard
//
//  Recent text clipboard entries, persisted between launches. Polls the
//  general pasteboard while the app runs; only plain text is kept.
//

import AppKit

final class ClipboardStore {

    private(set) var items: [String] = []
    var onChange: (([String]) -> Void)?

    private let defaults: UserDefaults
    private let storageKey = "PadKeyboard.clipboardHistory"
    private let maxItems = 30
    private let maxLength = 2000
    private var lastChangeCount: Int
    private var timer: Timer?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let saved = defaults.stringArray(forKey: storageKey) {
            items = saved
        }
        lastChangeCount = NSPasteboard.general.changeCount
        // Show what is already on the clipboard the first time the panel opens.
        if let text = NSPasteboard.general.string(forType: .string) {
            record(text, notify: false)
        }
    }

    deinit { timer?.invalidate() }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount
        guard let text = pb.string(forType: .string) else { return }
        record(text, notify: true)
    }

    private func record(_ raw: String, notify: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let text = trimmed.count > maxLength ? String(trimmed.prefix(maxLength)) : trimmed
        if items.first == text { return }
        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        if items.count > maxItems { items = Array(items.prefix(maxItems)) }
        save()
        if notify { onChange?(items) }
    }

    private func save() {
        defaults.set(items, forKey: storageKey)
    }

    /// Remove one entry and return the remaining list.
    @discardableResult
    func remove(at index: Int) -> [String] {
        guard items.indices.contains(index) else { return items }
        items.remove(at: index)
        save()
        onChange?(items)
        return items
    }

    /// Clear all entries and return the (empty) list.
    @discardableResult
    func clear() -> [String] {
        items.removeAll()
        save()
        onChange?(items)
        return items
    }
}
