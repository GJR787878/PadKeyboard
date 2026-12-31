//
//  AppConfig.swift
//  PadKeyboard
//
//  Global feature flags, colors, and layout defaults.
//  These will be driven by SettingsManager (UserDefaults) in Phase 5.
//

import Cocoa

enum AppConfig {

    // MARK: - Window levels

    /// How high the keyboard floats, kept here so the four windows that make up
    /// this application cannot drift apart from each other.
    ///
    /// **Above everything**, which is what an on-screen keyboard has to be: if a
    /// panel or a dialog can cover it, then whatever that panel asks for cannot
    /// be typed. macOS's own Accessibility Keyboard behaves the same way.
    ///
    /// A menu-bar extra's panel — the BetterDisplay menu, for one — once covered
    /// the keys, and this file used to blame `.statusBar` for it. That was wrong.
    /// The window was measured at **3** on 2026-10-04 and had never been at 25 at
    /// all, because `isFloatingPanel` was resetting it; a menu at 101 covered the
    /// keys for that reason, not because 25 was too low. Whatever stands here only
    /// matters if it is the *last* thing applied to the window — see
    /// `viewWillAppear`.
    ///
    /// The price is real and worth knowing: at this level the keyboard covers
    /// notification banners and system alerts, and, unlike `.screenSaver` (1000),
    /// it also sits above the screen saver itself (the keyboard joins all spaces
    /// and is stationary, so it stays drawn there). For a user whose only way to
    /// answer an alert is this keyboard, that is the right side of the trade.
    /// Whether the keyboard's windows show up in screenshots and screen
    /// recordings. Hidden, a window is skipped by every capture — ⌘⇧3/4/5,
    /// QuickTime, screen sharing — and stays on screen as before (checked on
    /// the device 2026-11-09 with screencapture: the window's place shows
    /// what is under it). Settings is left out of this: it is the window most
    /// likely to be wanted in a picture.
    enum Capture {
        /// Set from Settings before the first window is made.
        static var hidden = true
        static var sharingType: NSWindow.SharingType { hidden ? .none : .readOnly }

        /// Apply `hidden` to the windows already on screen. They are all
        /// panels — keyboard, suggestions, launcher, App Switcher — and
        /// Settings is not.
        static func applyToOpenWindows() {
            for window in NSApp.windows where window is NSPanel {
                window.sharingType = sharingType
            }
        }
    }

    enum Levels {
        /// The level macOS reserves for assistive technology, which is exactly
        /// what this keyboard is — Apple's own on-screen keyboard sits here.
        /// `.screenSaver` would also clear every ordinary window, but this one
        /// says what the window is *for*, and the system can tell the difference.
        static let keyboard =
            NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        /// Every other window the app has — Settings, the layout editor, its
        /// dialogs and confirmations, open and save panels: ordinary windows.
        /// Only the keyboard (with its launcher, suggestions and app
        /// switcher) is on a level of its own, above everything; the rest sit
        /// under it and under any app's window clicked over them, so
        /// instructions open beside them stay readable (the user's call,
        /// 2026-11-14). `runModal` puts a dialog at the modal-panel level,
        /// above every app, so dialogs are set back to this once shown.
        static let window = NSWindow.Level.normal
    }

    // MARK: - Feature flags

    /// Hide the native macOS title bar and use CustomStatusBar instead.
    static let useCustomTitleBar = true

    // MARK: - Colors

    /// Selectable background palette (persisted in Settings, applied at launch / on change).
    ///
    /// `darkSystem` is the original dark keyboard look, `light` is a fixed
    /// light keyboard palette, and `system` follows macOS's current
    /// light/dark appearance live (resolved to one of the two palettes).
    enum Theme: String, CaseIterable {
        case darkSystem = "darkSystem"
        case light = "light"
        case system = "system"

        static var allCases: [Theme] { [.darkSystem, .light, .system] }

        /// Which palette to actually draw: `.light` stays light, `.system`
        /// asks the current appearance, everything else is the dark palette.
        func resolved(for appearance: NSAppearance) -> Theme {
            switch self {
            case .light:
                return .light
            case .system:
                let match = appearance.bestMatch(from: [.darkAqua, .aqua])
                return match == .darkAqua ? .darkSystem : .light
            case .darkSystem:
                return .darkSystem
            }
        }

        /// Window appearance to force: explicit for the fixed themes, nil for
        /// 跟随系统 so AppKit reports the system's light/dark appearance.
        var windowAppearance: NSAppearance? {
            switch self {
            case .light: return NSAppearance(named: .aqua)
            case .system: return nil
            case .darkSystem: return NSAppearance(named: .darkAqua)
            }
        }

        /// Overall keyboard window background.
        var bodyBg: NSColor {
            if self == .light { return NSColor(white: 0.82, alpha: 1) }
            return NSColor(white: 0.13, alpha: 1)
        }
        /// Top / bottom panel background.
        var panelBg: NSColor {
            if self == .light { return NSColor(white: 0.70, alpha: 1) }
            return NSColor(white: 0.22, alpha: 1)
        }
        /// Key face (default state).
        var keyBg: NSColor {
            if self == .light { return NSColor(white: 0.985, alpha: 1) }
            return NSColor(white: 0.23, alpha: 1)   // 2026-11-01: was 0.20, a touch lighter at the user's request
        }
        /// Key face while pointed at / picked.
        var keyHoverBg: NSColor {
            if self == .light { return NSColor(white: 0.86, alpha: 1) }
            return NSColor(white: 0.36, alpha: 1)
        }
        /// Main glyph colour on ordinary keys.
        var keyText: NSColor {
            if self == .light { return NSColor(white: 0.08, alpha: 1) }
            return .white
        }
        /// Corner secondary label (shifted symbol) on ordinary keys.
        var keySecondaryText: NSColor {
            if self == .light { return NSColor(white: 0.28, alpha: 0.9) }
            return NSColor(white: 1.0, alpha: 0.75)
        }
        /// Gear / layout-switcher icons in the top bar.
        var barIconTint: NSColor {
            if self == .light { return NSColor(white: 0.10, alpha: 1) }
            return NSColor(white: 1.0, alpha: 1.0)
        }
        /// Background of an unselected 9键 / 26键 chip.
        var layoutChipBg: NSColor {
            if self == .light { return NSColor(white: 0, alpha: 0.13) }
            return NSColor(white: 1, alpha: 0.14)
        }
        /// The three dots of the bottom drag handle.
        var dragDots: NSColor {
            if self == .light { return NSColor(white: 0, alpha: 0.38) }
            return NSColor(white: 1.0, alpha: 0.5)
        }
        /// Candidate strip caption (typed pinyin / letters).
        var candidateCaption: NSColor {
            if self == .light { return NSColor(white: 0, alpha: 0.50) }
            return NSColor(white: 1, alpha: 0.5)
        }
        /// Candidate text not typed yet (dimmed part).
        var candidateRest: NSColor {
            if self == .light { return NSColor(white: 0, alpha: 0.42) }
            return NSColor(white: 1, alpha: 0.45)
        }
        /// Candidate text already typed / highlighted candidate.
        var candidateBright: NSColor {
            if self == .light { return NSColor(white: 0.05, alpha: 1) }
            return .white
        }

        var displayName: String {
            switch self {
            case .darkSystem: return "深色"
            case .light: return "浅色"
            case .system: return "跟随系统"
            }
        }
    }

    enum Colors {

        /// Active theme — set from Settings before the keyboard is built.
        static var theme: Theme = .darkSystem

        // MARK: Theme-driven backgrounds
        static var statusBarBg: NSColor { theme.panelBg }
        static var dragBarBg:   NSColor { theme.panelBg }
        static var keyboardBg:  NSColor { theme.bodyBg }
        static var keyNormal:   NSColor { theme.keyBg }

        // MARK: Shared across themes
        /// Key — mouse hover / candidate highlight
        static var keyHover: NSColor { theme.keyHoverBg }
        /// Key — pressed flash
        static let keyPressed  = NSColor(red: 0.72, green: 0.13, blue: 0.13, alpha: 1)
        /// Key — active/toggled (e.g. Shift on) — systemRed, matching ally-clicker's active panel
        static let keyActive   = NSColor.systemRed
        /// The green accent key of the compact layouts — 搜索, ← 返回.
        static let keyAccent   = NSColor(red: 0.36, green: 0.79, blue: 0.59, alpha: 1)
        static var keyText: NSColor { theme.keyText }
        static var keySecondaryText: NSColor { theme.keySecondaryText }
        static var barIconTint: NSColor { theme.barIconTint }
        static var layoutChipBg: NSColor { theme.layoutChipBg }
        static var dragDots: NSColor { theme.dragDots }
        static var candidateCaption: NSColor { theme.candidateCaption }
        static var candidateRest: NSColor { theme.candidateRest }
        static var candidateBright: NSColor { theme.candidateBright }
    }

    // MARK: - Layout (base values at scale = 1.0)

    enum Layout {
        static let keyWidth:        CGFloat = 36
        static let keyHeight:       CGFloat = 32
        static let keySpacing:      CGFloat = 3
        static let rowSpacing:      CGFloat = 3
        static let padding:         CGFloat = 8
        /// Corner radius of key buttons
        static let keyCornerRadius: CGFloat = 5
        /// Outer corner radius of the keyboard window itself (the titled
        /// panel's system corner radius). The candidate strip takes over the
        /// top bar, so its top corners must use this radius to line up with
        /// the window silhouette instead of squaring it off.
        static let windowCornerRadius: CGFloat = 16
        /// Font size for primary key label (e.g. letter, symbol).
        ///
        /// **Measured against the Windows keyboard the user came from**, on the
        /// same physical monitor, both screenshots normalised to its pixels:
        /// there a letter stands 28% of the key's height, here it stood 24%.
        /// The keys had grown and the type had not, which reads as a keyboard
        /// with small letters however large the keys are. 13 → 15 closes it.
        static let fontSizePrimary:   CGFloat = 15
        /// Font size for secondary key label (shifted symbol shown top-left)
        static let fontSizeSecondary: CGFloat = 9.6   // was 8; +20% so the shifted symbols can be read
        /// Default keyboard scale factor
        static let keyboardScale:   CGFloat = 1.5
    }
}
