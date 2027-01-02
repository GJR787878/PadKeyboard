//
//  Settings.swift
//  PadKeyboardCore
//
//  User-configurable settings — platform-independent (no AppKit), so it builds
//  and is unit-tested on Linux. The macOS app applies these to the window.
//

import Foundation   // UUID, for the active layout

public struct Settings: Codable, Equatable {

    /// Base keyboard scale that corresponds to 100% ("small").
    public static let baseScale = 1.2
    /// Allowed size range, in percent.
    public static let percentRange = 50...250
    /// Allowed floating-launcher width, in points.
    public static let launcherWidthRange = 30...200
    /// Allowed floating-launcher opacity, in percent.
    public static let launcherOpacityRange = 20...100
    public static let idleFadeMinutesRange = 1...60
    /// Allowed top-bar height, in points.
    public static let topBarHeightRange = 20...60
    /// Allowed bottom-bar (drag handle) height, in points.
    public static let bottomBarHeightRange = 20...40
    /// Allowed drag cooldown, in milliseconds.
    public static let dragCooldownRange = 0...1500
    /// Allowed icon side for the running-applications panel, in points.
    /// It is aimed at with a head tracker, so the range starts where the Dock
    /// ends rather than where it begins.
    public static let appPanelIconRange = 40...140
    /// Allowed background opacity of that panel, in percent.
    public static let appPanelOpacityRange = 20...100
    /// Allowed auto-hide delay, in seconds. Zero means it stays until dismissed.
    public static let appPanelAutoHideRange = 0...60
    /// Allowed outline thickness, in points. Zero draws no outline at all.
    public static let appPanelOutlineWidthRange = 0...12
    /// Allowed distance between the icon and its outline, in points.
    public static let appPanelOutlineGapRange = 0...24
    /// Allowed space between two icons, in points.
    public static let appPanelIconSpacingRange = 0...60
    /// Allowed space between the icons and the panel's edge, in points.
    public static let appPanelEdgeSpacingRange = 0...60
    /// Default saved phrases shown by the list ("Hi") key.
    public static let defaultGreetings = [
        "Hello!",
        "Hi there!",
        "Good morning!",
        "Good afternoon!",
        "How are you?",
    ]

    /// Factory order of the top-bar tool icons. The app maps these string ids
    /// onto its own tools; ids it does not recognise are dropped, and tools the
    /// user has never reordered are appended in this order.
    public static let defaultToolOrder = [
        "settings", "keyboard", "emoji", "appSwitcher", "clipboard",
    ]

    /// Keyboard size as a percentage; 100% == `baseScale`.
    public var sizePercent: Int {
        didSet { sizePercent = Settings.clampPercent(sizePercent) }
    }

    /// Icon side for the running-applications panel, in points.
    public var appPanelIconSize: Int {
        didSet { appPanelIconSize = Settings.clampAppPanelIcon(appPanelIconSize) }
    }

    /// Background opacity of that panel, in percent.
    public var appPanelOpacityPercent: Int {
        didSet { appPanelOpacityPercent = Settings.clampAppPanelOpacity(appPanelOpacityPercent) }
    }

    /// Applications to leave out of that panel, by name, one per line in the
    /// settings window. Matched case-insensitively against the name macOS shows.
    public var appPanelHiddenApps: [String]

    /// Seconds before the panel closes on its own. Zero keeps it until it is
    /// dismissed — which is the honest default, because a panel that vanishes
    /// while somebody is still aiming at it is worse than one that lingers.
    public var appPanelAutoHideSeconds: Int {
        didSet { appPanelAutoHideSeconds = Settings.clampAppPanelAutoHide(appPanelAutoHideSeconds) }
    }

    /// Space between two icons.
    public var appPanelIconSpacing: Int {
        didSet { appPanelIconSpacing = Settings.clampAppPanelIconSpacing(appPanelIconSpacing) }
    }

    /// Space between the icons and the panel's edge.
    public var appPanelEdgeSpacing: Int {
        didSet { appPanelEdgeSpacing = Settings.clampAppPanelEdgeSpacing(appPanelEdgeSpacing) }
    }

    /// Whether an icon grows a little while the pointer is on it. Not
    /// decoration: with a head tracker it confirms which icon is under the
    /// cursor before the click, which is the moment a mistake still costs
    /// nothing.
    public var appPanelHoverZoom: Bool

    /// Thickness of the outline drawn around the icon under the pointer.
    public var appPanelOutlineWidth: Int {
        didSet { appPanelOutlineWidth = Settings.clampAppPanelOutlineWidth(appPanelOutlineWidth) }
    }

    /// How far that outline stands off the icon.
    public var appPanelOutlineGap: Int {
        didSet { appPanelOutlineGap = Settings.clampAppPanelOutlineGap(appPanelOutlineGap) }
    }

    /// Whether the word-prediction panel appears while typing.
    public var showSuggestions: Bool

    /// Type a space after a picked suggestion. Off, the word stays open to be
    /// typed on, and is counted once it ends.
    public var spaceAfterSuggestion: Bool

    /// Count the words typed, to suggest the ones used most. Off, nothing more is
    /// learned; words learned already are still suggested.
    public var learnWords: Bool

    /// Before a letter of a word is typed, offer the words the user usually
    /// writes after the one before it (`NextWords`).
    public var suggestNextWord: Bool

    /// Move the whole keyboard by pressing-and-dragging a key (a plain click still types).
    public var dragToMove: Bool

    /// After a key-drag moves the window, key presses are ignored for this many ms
    /// (absorbs the synthetic click a head tracker emits at the end of a drag-select).
    public var dragCooldownMs: Int {
        didSet { dragCooldownMs = Settings.clampDragCooldown(dragCooldownMs) }
    }

    /// Launch with the keyboard collapsed (hidden; only the floating launcher shown).
    public var startCollapsed: Bool

    /// Show the keyboard by itself when the focused UI element is a text field,
    /// and hide it again when that field loses focus — the way a tablet's
    /// floating keyboard comes up when you tap a text box. On by default: the
    /// keyboard is the only way to type on the tablet; it can be turned off in
    /// Settings → 通用.
    public var autoShowOnTextFocus: Bool

    /// The layout the keyboard shows; Standard Multilingual on a new install
    /// (it keeps the input-language key, for Chinese/English switching). An id
    /// no layout has any more falls back to Standard Multilingual. Never
    /// optional: it is always written, so a missing field can only mean
    /// settings from before layouts (see `init(from:)`).
    public var activeLayoutID: UUID

    /// Leave the keyboard's own windows out of screenshots and screen
    /// recordings; they stay on screen. Off, they can be photographed.
    public var hideFromCapture: Bool

    /// While a film plays full screen, fade the keyboard and the launcher
    /// almost away until the pointer comes to them.
    public var fadeDuringVideo: Bool

    /// Fade the keyboard and the launcher almost away after the pointer has
    /// stood still for `idleFadeMinutes`; any movement brings them back.
    public var fadeWhenIdle: Bool

    /// How long the pointer must stand still before `fadeWhenIdle` fades.
    public var idleFadeMinutes: Int {
        didSet { idleFadeMinutes = Settings.clampIdleFadeMinutes(idleFadeMinutes) }
    }

    /// Show and hide the keyboard with a slide up from below. With neither this
    /// nor `showHideFade`, it appears and hides at once.
    public var showHideSlide: Bool

    /// Show and hide the keyboard with a fade in and out.
    public var showHideFade: Bool

    /// Background theme identifier (e.g. "darkCustom" / "darkSystem"); interpreted by the app.
    public var theme: String

    /// User-defined phrases opened by the list key, inserted on tap.
    public var savedPhrases: [String]

    /// Order of the top-bar tool icons, as the string ids in `defaultToolOrder`.
    /// Reordered by long-pressing an icon and dragging; the app maps each id to
    /// its tool and drops ids it does not know.
    public var toolOrder: [String]

    // MARK: - 九宫格 (T9)

    /// How many candidates the 九宫格 strip offers.
    public var t9CandidateLimit: Int {
        didSet { t9CandidateLimit = Settings.clampT9CandidateLimit(t9CandidateLimit) }
    }

    /// Which pinyin pairs the user does not tell apart on the 九宫格 — the
    /// southern-Chinese confusions, off by default.
    public var t9FuzzyPinyin: Bool

    /// Write 九宫格 candidates in traditional characters.
    public var t9Traditional: Bool

    /// Learn the words picked on the 九宫格, so they come first next time.
    public var t9LearnWords: Bool

    /// Show the pinyin of what is typed above the 九宫格 candidates.
    public var t9ShowsPinyin: Bool

    /// Custom symbol order for the 九宫格's left scrollable column. Empty means
    /// the factory list (`KeyboardLayout.nineKeySymbols`).
    public var nineKeySymbols: [String]

    /// Custom symbol order for the 123 page's left scrollable column. Empty
    /// means the factory list (`KeyboardLayout.numberPageSymbols`).
    public var numberPageSymbols: [String]

    /// Allowed number of 九宫格 candidates.
    public static let t9CandidateLimitRange = 6...48

    public static func clampT9CandidateLimit(_ limit: Int) -> Int {
        min(t9CandidateLimitRange.upperBound, max(t9CandidateLimitRange.lowerBound, limit))
    }

    /// Floating-launcher width (and height — it's square), in points.
    public var launcherWidth: Int {
        didSet { launcherWidth = Settings.clampLauncherWidth(launcherWidth) }
    }

    /// Floating-launcher opacity, in percent.
    public var launcherOpacityPercent: Int {
        didSet { launcherOpacityPercent = Settings.clampLauncherOpacity(launcherOpacityPercent) }
    }

    /// Whether the top bar (minimize strip) is shown at all.
    public var topBarShow: Bool

    /// Top-bar (minimize strip) height, in points.
    public var topBarHeight: Int {
        didSet { topBarHeight = Settings.clampTopBarHeight(topBarHeight) }
    }

    /// Whether the bottom drag bar is shown at all.
    public var bottomBarShow: Bool

    /// Bottom-bar (drag handle) height, in points.
    public var bottomBarHeight: Int {
        didSet { bottomBarHeight = Settings.clampBottomBarHeight(bottomBarHeight) }
    }

    /// Concrete scale factor applied to the base layout metrics.
    public var scale: Double { Settings.baseScale * Double(sizePercent) / 100.0 }

    /// Launcher opacity as a 0...1 alpha value.
    public var launcherAlpha: Double { Double(launcherOpacityPercent) / 100.0 }

    public init(sizePercent: Int = 100,
                showSuggestions: Bool = true,
                learnWords: Bool = true,
                suggestNextWord: Bool = true,
                spaceAfterSuggestion: Bool = true,
                savedPhrases: [String] = Settings.defaultGreetings,
                toolOrder: [String] = Settings.defaultToolOrder,
                launcherWidth: Int = 50,
                launcherOpacityPercent: Int = 100,
                topBarShow: Bool = true,
                topBarHeight: Int = 44,
                bottomBarShow: Bool = true,
                bottomBarHeight: Int = 28,
                dragToMove: Bool = true,
                dragCooldownMs: Int = 400,
                startCollapsed: Bool = false,
                autoShowOnTextFocus: Bool = true,
                hideFromCapture: Bool = true,
                fadeDuringVideo: Bool = true,
                fadeWhenIdle: Bool = true,
                idleFadeMinutes: Int = 5,
                activeLayoutID: UUID = KeyboardLayout.standardMultilingualID,
                showHideSlide: Bool = true,
                showHideFade: Bool = true,
                theme: String = "darkSystem",
                appPanelIconSize: Int = 64,
                appPanelOpacityPercent: Int = 92,
                appPanelHiddenApps: [String] = [],
                appPanelAutoHideSeconds: Int = 0,
                appPanelHoverZoom: Bool = true,
                appPanelOutlineWidth: Int = 3,
                appPanelOutlineGap: Int = 4,
                appPanelIconSpacing: Int = 14,
                appPanelEdgeSpacing: Int = 10,
                t9CandidateLimit: Int = 24,
                t9FuzzyPinyin: Bool = false,
                t9Traditional: Bool = false,
                t9LearnWords: Bool = true,
                t9ShowsPinyin: Bool = true,
                nineKeySymbols: [String] = KeyboardLayout.nineKeySymbols,
                numberPageSymbols: [String] = KeyboardLayout.numberPageSymbols) {
        self.sizePercent = Settings.clampPercent(sizePercent)   // didSet does not run in init
        self.showSuggestions = showSuggestions
        self.learnWords = learnWords
        self.suggestNextWord = suggestNextWord
        self.spaceAfterSuggestion = spaceAfterSuggestion
        self.startCollapsed = startCollapsed
        self.autoShowOnTextFocus = autoShowOnTextFocus
        self.hideFromCapture = hideFromCapture
        self.fadeDuringVideo = fadeDuringVideo
        self.fadeWhenIdle = fadeWhenIdle
        self.idleFadeMinutes = Settings.clampIdleFadeMinutes(idleFadeMinutes)
        self.activeLayoutID = activeLayoutID
        self.showHideSlide = showHideSlide
        self.showHideFade = showHideFade
        self.theme = theme
        self.savedPhrases = savedPhrases
        self.toolOrder = Self.sanitizeToolOrder(toolOrder)
        self.launcherWidth = Settings.clampLauncherWidth(launcherWidth)
        self.launcherOpacityPercent = Settings.clampLauncherOpacity(launcherOpacityPercent)
        self.topBarShow = topBarShow
        self.topBarHeight = Settings.clampTopBarHeight(topBarHeight)
        self.bottomBarShow = bottomBarShow
        self.bottomBarHeight = Settings.clampBottomBarHeight(bottomBarHeight)
        self.dragToMove = dragToMove
        self.dragCooldownMs = Settings.clampDragCooldown(dragCooldownMs)
        self.appPanelIconSize = Settings.clampAppPanelIcon(appPanelIconSize)
        self.appPanelOpacityPercent = Settings.clampAppPanelOpacity(appPanelOpacityPercent)
        self.appPanelHiddenApps = appPanelHiddenApps
        self.appPanelAutoHideSeconds = Settings.clampAppPanelAutoHide(appPanelAutoHideSeconds)
        self.appPanelHoverZoom = appPanelHoverZoom
        self.appPanelOutlineWidth = Settings.clampAppPanelOutlineWidth(appPanelOutlineWidth)
        self.appPanelOutlineGap = Settings.clampAppPanelOutlineGap(appPanelOutlineGap)
        self.appPanelIconSpacing = Settings.clampAppPanelIconSpacing(appPanelIconSpacing)
        self.appPanelEdgeSpacing = Settings.clampAppPanelEdgeSpacing(appPanelEdgeSpacing)
        self.t9CandidateLimit = Settings.clampT9CandidateLimit(t9CandidateLimit)
        self.t9FuzzyPinyin = t9FuzzyPinyin
        self.t9Traditional = t9Traditional
        self.t9LearnWords = t9LearnWords
        self.t9ShowsPinyin = t9ShowsPinyin
        self.nineKeySymbols = SymbolList.sanitize(nineKeySymbols)
        self.numberPageSymbols = SymbolList.sanitize(numberPageSymbols)
    }

    public static func clampPercent(_ percent: Int) -> Int {
        min(percentRange.upperBound, max(percentRange.lowerBound, percent))
    }

    public static func clampLauncherWidth(_ width: Int) -> Int {
        min(launcherWidthRange.upperBound, max(launcherWidthRange.lowerBound, width))
    }

    public static func clampIdleFadeMinutes(_ minutes: Int) -> Int {
        min(idleFadeMinutesRange.upperBound, max(idleFadeMinutesRange.lowerBound, minutes))
    }

    public static func clampLauncherOpacity(_ percent: Int) -> Int {
        min(launcherOpacityRange.upperBound, max(launcherOpacityRange.lowerBound, percent))
    }

    public static func clampTopBarHeight(_ pt: Int) -> Int {
        min(topBarHeightRange.upperBound, max(topBarHeightRange.lowerBound, pt))
    }

    public static func clampBottomBarHeight(_ pt: Int) -> Int {
        min(bottomBarHeightRange.upperBound, max(bottomBarHeightRange.lowerBound, pt))
    }

    public static func clampAppPanelIcon(_ pt: Int) -> Int {
        min(max(pt, appPanelIconRange.lowerBound), appPanelIconRange.upperBound)
    }

    public static func clampAppPanelOpacity(_ percent: Int) -> Int {
        min(max(percent, appPanelOpacityRange.lowerBound), appPanelOpacityRange.upperBound)
    }

    public static func clampAppPanelOutlineWidth(_ pt: Int) -> Int {
        min(max(pt, appPanelOutlineWidthRange.lowerBound), appPanelOutlineWidthRange.upperBound)
    }

    public static func clampAppPanelOutlineGap(_ pt: Int) -> Int {
        min(max(pt, appPanelOutlineGapRange.lowerBound), appPanelOutlineGapRange.upperBound)
    }

    public static func clampAppPanelIconSpacing(_ pt: Int) -> Int {
        min(max(pt, appPanelIconSpacingRange.lowerBound), appPanelIconSpacingRange.upperBound)
    }

    public static func clampAppPanelEdgeSpacing(_ pt: Int) -> Int {
        min(max(pt, appPanelEdgeSpacingRange.lowerBound), appPanelEdgeSpacingRange.upperBound)
    }

    public static func clampAppPanelAutoHide(_ seconds: Int) -> Int {
        min(max(seconds, appPanelAutoHideRange.lowerBound), appPanelAutoHideRange.upperBound)
    }

    public static func clampDragCooldown(_ ms: Int) -> Int {
        min(dragCooldownRange.upperBound, max(dragCooldownRange.lowerBound, ms))
    }

    /// Keep the tool order to known ids, one of each, and fold in any id the
    /// saved list is missing so a future tool still gets a place. The app maps
    /// ids onto tools, so a stale id (a tool that no longer exists) is dropped
    /// here rather than shown as a dead icon.
    public static func sanitizeToolOrder(_ order: [String]) -> [String] {
        let known = Set(defaultToolOrder)
        var seen = Set<String>()
        var result: [String] = []
        for id in order where known.contains(id) && !seen.contains(id) {
            seen.insert(id)
            result.append(id)
        }
        for id in defaultToolOrder where !seen.contains(id) {
            seen.insert(id)
            result.append(id)
        }
        return result
    }

    // Decode leniently so older saved settings (missing new keys) still load.
    private enum CodingKeys: String, CodingKey {
        case sizePercent, showSuggestions, learnWords, suggestNextWord, spaceAfterSuggestion, savedPhrases, launcherWidth, launcherOpacityPercent,
             topBarShow, topBarHeight, bottomBarShow, bottomBarHeight,
             dragToMove, dragCooldownMs, startCollapsed, autoShowOnTextFocus, hideFromCapture, fadeDuringVideo, fadeWhenIdle, idleFadeMinutes, activeLayoutID, showHideSlide, showHideFade, theme,
             appPanelIconSize, appPanelOpacityPercent, appPanelHiddenApps, appPanelAutoHideSeconds,
             appPanelHoverZoom, appPanelOutlineWidth, appPanelOutlineGap,
             appPanelIconSpacing, appPanelEdgeSpacing,
             t9CandidateLimit, t9FuzzyPinyin, t9Traditional,
             t9LearnWords, t9ShowsPinyin,
             nineKeySymbols, numberPageSymbols, toolOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sizePercent = Settings.clampPercent(try c.decodeIfPresent(Int.self, forKey: .sizePercent) ?? 100)
        self.showSuggestions = try c.decodeIfPresent(Bool.self, forKey: .showSuggestions) ?? true
        self.learnWords = try c.decodeIfPresent(Bool.self, forKey: .learnWords) ?? true
        self.suggestNextWord = try c.decodeIfPresent(Bool.self, forKey: .suggestNextWord) ?? true
        self.spaceAfterSuggestion = try c.decodeIfPresent(Bool.self, forKey: .spaceAfterSuggestion) ?? true
        self.savedPhrases = try c.decodeIfPresent([String].self, forKey: .savedPhrases) ?? Settings.defaultGreetings
        self.launcherWidth = Settings.clampLauncherWidth(try c.decodeIfPresent(Int.self, forKey: .launcherWidth) ?? 50)
        self.launcherOpacityPercent = Settings.clampLauncherOpacity(try c.decodeIfPresent(Int.self, forKey: .launcherOpacityPercent) ?? 100)
        self.topBarShow = try c.decodeIfPresent(Bool.self, forKey: .topBarShow) ?? true
        self.topBarHeight = Settings.clampTopBarHeight(try c.decodeIfPresent(Int.self, forKey: .topBarHeight) ?? 44)
        self.bottomBarShow = try c.decodeIfPresent(Bool.self, forKey: .bottomBarShow) ?? true
        self.bottomBarHeight = Settings.clampBottomBarHeight(try c.decodeIfPresent(Int.self, forKey: .bottomBarHeight) ?? 28)
        self.dragToMove = try c.decodeIfPresent(Bool.self, forKey: .dragToMove) ?? true
        self.dragCooldownMs = Settings.clampDragCooldown(try c.decodeIfPresent(Int.self, forKey: .dragCooldownMs) ?? 400)
        self.startCollapsed = try c.decodeIfPresent(Bool.self, forKey: .startCollapsed) ?? false
        self.autoShowOnTextFocus = try c.decodeIfPresent(Bool.self, forKey: .autoShowOnTextFocus) ?? true
        self.hideFromCapture = try c.decodeIfPresent(Bool.self, forKey: .hideFromCapture) ?? true
        self.fadeDuringVideo = try c.decodeIfPresent(Bool.self, forKey: .fadeDuringVideo) ?? true
        self.fadeWhenIdle = try c.decodeIfPresent(Bool.self, forKey: .fadeWhenIdle) ?? true
        self.idleFadeMinutes = Settings.clampIdleFadeMinutes(try c.decodeIfPresent(Int.self, forKey: .idleFadeMinutes) ?? 5)
        // Settings saved before there were layouts have no layout at all:
        // that keyboard is Extended, key for key, so an update keeps it.
        // Every save since writes the field (Standard included), so only those
        // lack it. A malformed id costs only the layout choice — Standard —
        // not every setting.
        if c.contains(.activeLayoutID) {
            self.activeLayoutID = (try? c.decodeIfPresent(UUID.self, forKey: .activeLayoutID)) ?? KeyboardLayout.standardMultilingualID
        } else {
            self.activeLayoutID = KeyboardLayout.extendedID
        }
        self.showHideSlide = try c.decodeIfPresent(Bool.self, forKey: .showHideSlide) ?? true
        self.showHideFade = try c.decodeIfPresent(Bool.self, forKey: .showHideFade) ?? true
        self.theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "darkSystem"
        self.appPanelIconSize = Settings.clampAppPanelIcon(
            try c.decodeIfPresent(Int.self, forKey: .appPanelIconSize) ?? 64)
        self.appPanelOpacityPercent = Settings.clampAppPanelOpacity(
            try c.decodeIfPresent(Int.self, forKey: .appPanelOpacityPercent) ?? 92)
        self.appPanelHiddenApps = try c.decodeIfPresent([String].self, forKey: .appPanelHiddenApps) ?? []
        self.appPanelAutoHideSeconds = Settings.clampAppPanelAutoHide(
            try c.decodeIfPresent(Int.self, forKey: .appPanelAutoHideSeconds) ?? 0)
        self.appPanelHoverZoom = try c.decodeIfPresent(Bool.self, forKey: .appPanelHoverZoom) ?? true
        self.appPanelOutlineWidth = Settings.clampAppPanelOutlineWidth(
            try c.decodeIfPresent(Int.self, forKey: .appPanelOutlineWidth) ?? 3)
        self.appPanelOutlineGap = Settings.clampAppPanelOutlineGap(
            try c.decodeIfPresent(Int.self, forKey: .appPanelOutlineGap) ?? 4)
        self.appPanelIconSpacing = Settings.clampAppPanelIconSpacing(
            try c.decodeIfPresent(Int.self, forKey: .appPanelIconSpacing) ?? 14)
        self.appPanelEdgeSpacing = Settings.clampAppPanelEdgeSpacing(
            try c.decodeIfPresent(Int.self, forKey: .appPanelEdgeSpacing) ?? 10)
        // Settings saved before the 九宫格 had options of its own: the
        // defaults of a new install, so an update changes nothing.
        self.t9CandidateLimit = Settings.clampT9CandidateLimit(
            try c.decodeIfPresent(Int.self, forKey: .t9CandidateLimit) ?? 24)
        self.t9FuzzyPinyin = try c.decodeIfPresent(Bool.self, forKey: .t9FuzzyPinyin) ?? false
        self.t9Traditional = try c.decodeIfPresent(Bool.self, forKey: .t9Traditional) ?? false
        self.t9LearnWords = try c.decodeIfPresent(Bool.self, forKey: .t9LearnWords) ?? true
        self.t9ShowsPinyin = try c.decodeIfPresent(Bool.self, forKey: .t9ShowsPinyin) ?? true
        self.nineKeySymbols = SymbolList.sanitize(
            try c.decodeIfPresent([String].self, forKey: .nineKeySymbols) ?? KeyboardLayout.nineKeySymbols)
        self.numberPageSymbols = SymbolList.sanitize(
            try c.decodeIfPresent([String].self, forKey: .numberPageSymbols) ?? KeyboardLayout.numberPageSymbols)
        self.toolOrder = Settings.sanitizeToolOrder(
            try c.decodeIfPresent([String].self, forKey: .toolOrder) ?? Settings.defaultToolOrder)
    }
}
