//
//  SettingsWindowController.swift
//  PadKeyboard
//
//  Tabbed settings window:
//   • General     — launch-at-login + keyboard size (percent, 100% = base).
//   • Suggestions — show word predictions while typing, and the learned words.
//                   (Phrases belong to each phrases key, in the layout editor.)
//   • Launcher    — floating-launcher width (points) and opacity (percent).
//

import AppKit
import PadKeyboardCore

final class SettingsWindowController: NSWindowController, NSTextViewDelegate, NSTextFieldDelegate {

    private let onPercentChange: (Int) -> Void
    private let onShowSuggestionsChange: (Bool) -> Void
    private let onSavedPhrasesChange: ([String]) -> Void
    private let onLearnWordsChange: (Bool) -> Void
    private let onSpaceAfterSuggestionChange: (Bool) -> Void
    private let onLearnedWordsChange: (_ added: [String], _ removed: [String]) -> Void
    private let onLauncherWidthChange: (Int) -> Void
    private let onLauncherOpacityChange: (Int) -> Void
    private let onTopBarHeightChange: (Int) -> Void
    private let onTopBarShowChange: (Bool) -> Void
    private let onBottomBarShowChange: (Bool) -> Void
    private let onDragToMoveChange: (Bool) -> Void
    private let onDragCooldownChange: (Int) -> Void
    private var cooldownField: NSTextField!
    private var cooldownRows: [NSGridRow] = []   // shown only when drag-to-move is on
    private let onBottomBarHeightChange: (Int) -> Void
    private let onStartCollapsedChange: (Bool) -> Void
    private let onAutoShowOnTextFocusChange: (Bool) -> Void
    private let onHideFromCaptureChange: (Bool) -> Void
    private let onFadeDuringVideoChange: (Bool) -> Void
    private let onFadeWhenIdleChange: (Bool) -> Void
    private let onIdleFadeMinutesChange: (Int) -> Void
    private var idleMinutesField: NSTextField!
    private let onShowHideSlideChange: (Bool) -> Void
    private let onShowHideFadeChange: (Bool) -> Void
    private let onThemeChange: (String) -> Void
    private let onAppPanelIconChange: (Int) -> Void
    private let onAppPanelOpacityChange: (Int) -> Void
    private let onAppPanelHiddenChange: ([String]) -> Void
    private let onAppPanelAutoHideChange: (Int) -> Void
    private let onAppPanelHoverZoomChange: (Bool) -> Void
    private let onAppPanelOutlineWidthChange: (Int) -> Void
    private let onAppPanelOutlineGapChange: (Int) -> Void
    private var appOutlineWidthValue: NSTextField!
    private var appOutlineGapValue: NSTextField!
    private var appIconSlider: NSSlider!
    private var appOpacitySlider: NSSlider!
    private var appAutoHideSlider: NSSlider!
    private var appOutlineWidthSlider: NSSlider!
    private var appOutlineGapSlider: NSSlider!
    private var appIconSpacingSlider: NSSlider!
    private var appIconSpacingValue: NSTextField!
    private var appEdgeSpacingSlider: NSSlider!
    private var appEdgeSpacingValue: NSTextField!
    private let onAppPanelIconSpacingChange: (Int) -> Void
    private let onAppPanelEdgeSpacingChange: (Int) -> Void
    private let onNineKeySymbolsChange: ([String]) -> Void
    private let onNumberPageSymbolsChange: ([String]) -> Void
    private var nineSymbolsField: NSTextField!
    private var numberSymbolsField: NSTextField!
    private var appIconField: NSTextField!
    private var appOpacityValue: NSTextField!
    private var appAutoHideValue: NSTextField!
    private var appHiddenView: NSTextView!
    private var learnedWordsView: NSTextView!
    /// The learned words as last applied, to send an edit as what changed.
    private var appliedLearnedWords: [String] = []
    private var windowObservers: [NSObjectProtocol] = []
    private let step = 5
    private let sizeStep = 1   // keyboard size, finer than the rest at the user's request
    private var percentField: NSTextField!
    private var widthField: NSTextField!
    private var widthSlider: NSSlider!
    private var opacitySlider: NSSlider!
    private var opacityValue: NSTextField!
    private var topBarField: NSTextField!
    private var bottomBarField: NSTextField!

    init(currentPercent: Int,
         currentShowSuggestions: Bool,
         currentSavedPhrases: [String],
         currentLearnWords: Bool,
         currentSpaceAfterSuggestion: Bool,
         currentLearnedWords: [String],
         currentLauncherWidth: Int,
         currentLauncherOpacity: Int,
         currentTopBarShow: Bool,
         currentTopBarHeight: Int,
         currentBottomBarShow: Bool,
         currentBottomBarHeight: Int,
         currentDragToMove: Bool,
         currentDragCooldownMs: Int,
         currentStartCollapsed: Bool,
         currentAutoShowOnTextFocus: Bool,
         currentHideFromCapture: Bool,
         currentFadeDuringVideo: Bool,
         currentFadeWhenIdle: Bool,
         currentIdleFadeMinutes: Int,
         currentShowHideSlide: Bool,
         currentShowHideFade: Bool,
         currentTheme: String,
         currentAppPanelIcon: Int,
         currentAppPanelOpacity: Int,
         currentAppPanelHidden: [String],
         currentAppPanelAutoHide: Int,
         currentAppPanelHoverZoom: Bool,
         currentAppPanelOutlineWidth: Int,
         currentAppPanelOutlineGap: Int,
         currentAppPanelIconSpacing: Int,
         currentAppPanelEdgeSpacing: Int,
         currentNineKeySymbols: [String],
         currentNumberPageSymbols: [String],
         onPercentChange: @escaping (Int) -> Void,
         onShowSuggestionsChange: @escaping (Bool) -> Void,
         onSavedPhrasesChange: @escaping ([String]) -> Void,
         onLearnWordsChange: @escaping (Bool) -> Void,
         onSpaceAfterSuggestionChange: @escaping (Bool) -> Void,
         onLearnedWordsChange: @escaping (_ added: [String], _ removed: [String]) -> Void,
         onLauncherWidthChange: @escaping (Int) -> Void,
         onLauncherOpacityChange: @escaping (Int) -> Void,
         onTopBarHeightChange: @escaping (Int) -> Void,
         onTopBarShowChange: @escaping (Bool) -> Void,
         onBottomBarShowChange: @escaping (Bool) -> Void,
         onDragToMoveChange: @escaping (Bool) -> Void,
         onDragCooldownChange: @escaping (Int) -> Void,
         onBottomBarHeightChange: @escaping (Int) -> Void,
         onStartCollapsedChange: @escaping (Bool) -> Void,
         onAutoShowOnTextFocusChange: @escaping (Bool) -> Void,
         onHideFromCaptureChange: @escaping (Bool) -> Void,
         onFadeDuringVideoChange: @escaping (Bool) -> Void,
         onFadeWhenIdleChange: @escaping (Bool) -> Void,
         onIdleFadeMinutesChange: @escaping (Int) -> Void,
         onShowHideSlideChange: @escaping (Bool) -> Void,
         onShowHideFadeChange: @escaping (Bool) -> Void,
         onThemeChange: @escaping (String) -> Void,
         onAppPanelIconChange: @escaping (Int) -> Void,
         onAppPanelOpacityChange: @escaping (Int) -> Void,
         onAppPanelHiddenChange: @escaping ([String]) -> Void,
         onAppPanelAutoHideChange: @escaping (Int) -> Void,
         onAppPanelHoverZoomChange: @escaping (Bool) -> Void,
         onAppPanelOutlineWidthChange: @escaping (Int) -> Void,
         onAppPanelOutlineGapChange: @escaping (Int) -> Void,
         onAppPanelIconSpacingChange: @escaping (Int) -> Void,
         onAppPanelEdgeSpacingChange: @escaping (Int) -> Void,
         onNineKeySymbolsChange: @escaping ([String]) -> Void,
         onNumberPageSymbolsChange: @escaping ([String]) -> Void) {
        self.onPercentChange = onPercentChange
        self.onShowSuggestionsChange = onShowSuggestionsChange
        self.onSavedPhrasesChange = onSavedPhrasesChange
        self.onLearnWordsChange = onLearnWordsChange
        self.onSpaceAfterSuggestionChange = onSpaceAfterSuggestionChange
        self.onLearnedWordsChange = onLearnedWordsChange
        self.onLauncherWidthChange = onLauncherWidthChange
        self.onLauncherOpacityChange = onLauncherOpacityChange
        self.onTopBarHeightChange = onTopBarHeightChange
        self.onTopBarShowChange = onTopBarShowChange
        self.onBottomBarShowChange = onBottomBarShowChange
        self.onDragToMoveChange = onDragToMoveChange
        self.onDragCooldownChange = onDragCooldownChange
        self.onBottomBarHeightChange = onBottomBarHeightChange
        self.onStartCollapsedChange = onStartCollapsedChange
        self.onAutoShowOnTextFocusChange = onAutoShowOnTextFocusChange
        self.onHideFromCaptureChange = onHideFromCaptureChange
        self.onFadeDuringVideoChange = onFadeDuringVideoChange
        self.onFadeWhenIdleChange = onFadeWhenIdleChange
        self.onIdleFadeMinutesChange = onIdleFadeMinutesChange
        self.onShowHideSlideChange = onShowHideSlideChange
        self.onShowHideFadeChange = onShowHideFadeChange
        self.onThemeChange = onThemeChange
        self.onAppPanelIconChange = onAppPanelIconChange
        self.onAppPanelOpacityChange = onAppPanelOpacityChange
        self.onAppPanelHiddenChange = onAppPanelHiddenChange
        self.onAppPanelAutoHideChange = onAppPanelAutoHideChange
        self.onAppPanelHoverZoomChange = onAppPanelHoverZoomChange
        self.onAppPanelOutlineWidthChange = onAppPanelOutlineWidthChange
        self.onAppPanelOutlineGapChange = onAppPanelOutlineGapChange
        self.onAppPanelIconSpacingChange = onAppPanelIconSpacingChange
        self.onAppPanelEdgeSpacingChange = onAppPanelEdgeSpacingChange
        self.onNineKeySymbolsChange = onNineKeySymbolsChange
        self.onNumberPageSymbolsChange = onNumberPageSymbolsChange
        // Roomy on purpose. The panes are read and aimed at with a head
        // tracker, so a control that has to be hunted for costs far more here
        // than the screen space it saves.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
                              styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "PadKeyboard 设置"
        window.isReleasedWhenClosed = false
        window.level = AppConfig.Levels.window   // an ordinary window, under the keyboard
        super.init(window: window)
        // Applied when the window closes, and when it stops being the key
        // window — the user went back to typing elsewhere — so that a word
        // deleted from the list stops being suggested then, not at quit.
        // Clicks on the keyboard leave Settings key, so this never fires mid-typing.
        windowObservers = [NSWindow.willCloseNotification, NSWindow.didResignKeyNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: window, queue: .main) { [weak self] _ in
                self?.applyLearnedWordsEdit()
            }
        }
        buildUI(currentPercent: currentPercent,
                currentShowSuggestions: currentShowSuggestions,
                currentSavedPhrases: currentSavedPhrases,
                currentLearnWords: currentLearnWords,
                currentSpaceAfterSuggestion: currentSpaceAfterSuggestion,
                currentLearnedWords: currentLearnedWords,
                currentLauncherWidth: currentLauncherWidth,
                currentLauncherOpacity: currentLauncherOpacity,
                currentTopBarShow: currentTopBarShow,
                currentTopBarHeight: currentTopBarHeight,
                currentBottomBarShow: currentBottomBarShow,
                currentBottomBarHeight: currentBottomBarHeight,
                currentDragToMove: currentDragToMove,
                currentDragCooldownMs: currentDragCooldownMs,
                currentStartCollapsed: currentStartCollapsed,
                currentAutoShowOnTextFocus: currentAutoShowOnTextFocus,
                currentHideFromCapture: currentHideFromCapture,
                currentFadeDuringVideo: currentFadeDuringVideo,
                currentFadeWhenIdle: currentFadeWhenIdle,
                currentIdleFadeMinutes: currentIdleFadeMinutes,
                currentTheme: currentTheme,
                currentShowHideSlide: currentShowHideSlide,
                currentShowHideFade: currentShowHideFade,
                currentAppPanelIcon: currentAppPanelIcon,
                currentAppPanelOpacity: currentAppPanelOpacity,
                currentAppPanelHidden: currentAppPanelHidden,
                currentAppPanelAutoHide: currentAppPanelAutoHide,
                currentAppPanelHoverZoom: currentAppPanelHoverZoom,
                currentAppPanelOutlineWidth: currentAppPanelOutlineWidth,
                currentAppPanelOutlineGap: currentAppPanelOutlineGap,
                currentAppPanelIconSpacing: currentAppPanelIconSpacing,
                currentAppPanelEdgeSpacing: currentAppPanelEdgeSpacing,
                currentNineKeySymbols: currentNineKeySymbols,
                currentNumberPageSymbols: currentNumberPageSymbols)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        windowObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func buildUI(currentPercent: Int, currentShowSuggestions: Bool, currentSavedPhrases: [String],
                         currentLearnWords: Bool, currentSpaceAfterSuggestion: Bool,
                         currentLearnedWords: [String],
                         currentLauncherWidth: Int, currentLauncherOpacity: Int,
                         currentTopBarShow: Bool, currentTopBarHeight: Int,
                         currentBottomBarShow: Bool, currentBottomBarHeight: Int,
                         currentDragToMove: Bool, currentDragCooldownMs: Int,
                         currentStartCollapsed: Bool, currentAutoShowOnTextFocus: Bool,
                         currentHideFromCapture: Bool,
                         currentFadeDuringVideo: Bool, currentFadeWhenIdle: Bool,
                         currentIdleFadeMinutes: Int,
                         currentTheme: String,
                         currentShowHideSlide: Bool, currentShowHideFade: Bool,
                         currentAppPanelIcon: Int, currentAppPanelOpacity: Int,
                         currentAppPanelHidden: [String], currentAppPanelAutoHide: Int,
                         currentAppPanelHoverZoom: Bool,
                         currentAppPanelOutlineWidth: Int, currentAppPanelOutlineGap: Int,
                         currentAppPanelIconSpacing: Int, currentAppPanelEdgeSpacing: Int,
                         currentNineKeySymbols: [String], currentNumberPageSymbols: [String]) {
        guard let content = window?.contentView else { return }

        let tabView = NSTabView(frame: content.bounds)
        tabView.autoresizingMask = [.width, .height]
        let general = NSTabViewItem(identifier: "general")
        general.label = "通用"
        general.view = makeGeneralView(currentPercent: currentPercent,
                                       currentStartCollapsed: currentStartCollapsed,
                                       currentAutoShowOnTextFocus: currentAutoShowOnTextFocus,
                                       currentHideFromCapture: currentHideFromCapture,
                                       currentFadeDuringVideo: currentFadeDuringVideo,
                                       currentFadeWhenIdle: currentFadeWhenIdle,
                                       currentIdleFadeMinutes: currentIdleFadeMinutes,
                                       currentTheme: currentTheme)

        let bars = NSTabViewItem(identifier: "bars")
        bars.label = "工具栏"
        bars.view = makeBarsView(topBarShow: currentTopBarShow,
                                 topBarHeight: currentTopBarHeight,
                                 bottomBarShow: currentBottomBarShow,
                                 bottomBarHeight: currentBottomBarHeight,
                                 dragToMove: currentDragToMove,
                                 dragCooldownMs: currentDragCooldownMs)

        let suggestions = NSTabViewItem(identifier: "suggestions")
        suggestions.label = "联想"
        suggestions.view = makeSuggestionsView(current: currentShowSuggestions,
                                               savedPhrases: currentSavedPhrases,
                                               learnWords: currentLearnWords,
                                               spaceAfter: currentSpaceAfterSuggestion,
                                               learnedWords: currentLearnedWords)

        let launcher = NSTabViewItem(identifier: "launcher")
        launcher.label = "悬浮按钮"
        launcher.view = makeLauncherView(width: currentLauncherWidth, opacity: currentLauncherOpacity)

        let apps = NSTabViewItem(identifier: "apps")
        // Apple's own name for it, from the system's voice-control strings:
        // `System.ShowApplicationSwitcher` is "App Switcher" in English and
        // "переключатель программ" in Russian. Worth borrowing rather than
        // inventing — the user already knows the thing by that name.
        apps.label = "应用切换"
        apps.view = makeAppsView(iconSize: currentAppPanelIcon,
                                 opacity: currentAppPanelOpacity,
                                 hidden: currentAppPanelHidden,
                                 autoHide: currentAppPanelAutoHide,
                                 hoverZoom: currentAppPanelHoverZoom,
                                 outlineWidth: currentAppPanelOutlineWidth,
                                 outlineGap: currentAppPanelOutlineGap,
                                 iconSpacing: currentAppPanelIconSpacing,
                                 edgeSpacing: currentAppPanelEdgeSpacing)

        let animation = NSTabViewItem(identifier: "animation")
        animation.label = "动画"
        animation.view = makeAnimationView(slide: currentShowHideSlide, fade: currentShowHideFade)

        let about = NSTabViewItem(identifier: "about")
        about.label = "关于"
        about.view = makeAboutView()

        let nineKey = NSTabViewItem(identifier: "nineKey")
        nineKey.label = "拼音输入"
        nineKey.view = makeNineKeyView(nineSymbols: currentNineKeySymbols,
                                       numberSymbols: currentNumberPageSymbols)

        // Each pane was laid out for a 340-point window, with positions measured
        // from the bottom — AppKit's origin — so in a taller window its controls
        // sat in the lower half under a field of nothing. Autoresizing masks do
        // not fix it: the pane is stretched once, before any mask is set, and
        // never resized again. Lifting the content here is not subject to that
        // order of events.
        [general, bars, suggestions, nineKey, launcher, apps, animation, about]
            .forEach { tabView.addTabViewItem($0) }
        content.addSubview(tabView)
    }

    // MARK: - 九宫格 tab

    /// The 九宫格 options, read from and written to the keyboard directly —
    /// they are few and all its own, like the next-word ones.
    private func makeNineKeyView(nineSymbols: [String], numberSymbols: [String]) -> NSView {
        let settings = keyboard?.currentSettings ?? Settings()
        let layoutPopup = NSPopUpButton()
        layoutPopup.addItems(withTitles: ["9键拼音（九宫格）", "26键拼音"])
        layoutPopup.selectItem(at: keyboard?.currentChineseLayoutID == KeyboardLayout.pinyin26ID ? 1 : 0)
        layoutPopup.target = self
        layoutPopup.action = #selector(chineseLayoutChanged(_:))
        let pinyinCheck = NSButton(checkboxWithTitle: "显示正在输入的拼音",
                                   target: self, action: #selector(t9PinyinToggled(_:)))
        pinyinCheck.state = settings.t9ShowsPinyin ? .on : .off
        let fuzzyCheck = NSButton(checkboxWithTitle: "模糊音（南方口音）",
                                  target: self, action: #selector(t9FuzzyToggled(_:)))
        fuzzyCheck.state = settings.t9FuzzyPinyin ? .on : .off
        let traditionalCheck = NSButton(checkboxWithTitle: "输出繁体字",
                                        target: self, action: #selector(t9TraditionalToggled(_:)))
        traditionalCheck.state = settings.t9Traditional ? .on : .off
        let learnCheck = NSButton(checkboxWithTitle: "学习你选过的词",
                                  target: self, action: #selector(t9LearnToggled(_:)))
        learnCheck.state = settings.t9LearnWords ? .on : .off

        t9LimitField = numberField(value: settings.t9CandidateLimit,
                                   range: Settings.t9CandidateLimitRange,
                                   action: #selector(t9LimitChanged(_:)))
        let limitRow = NSStackView(views: [t9LimitField, NSTextField(labelWithString: "个")])
        limitRow.spacing = 6

        nineSymbolsField = makeSymbolsField(nineSymbols, action: #selector(nineSymbolsChanged(_:)))
        numberSymbolsField = makeSymbolsField(numberSymbols, action: #selector(numberSymbolsChanged(_:)))

        return pane([
            .setting("中文键盘", layoutPopup),
            .note("选择 9 键拼音或 26 键拼音；键盘顶栏的「9键 / 26键」和菜单栏「布局 → 中文拼音键盘」也能切换。"),
            .setting("九宫格符号", symbolRow(field: nineSymbolsField, reset: #selector(resetNineSymbols))),
            .setting("数字页符号", symbolRow(field: numberSymbolsField, reset: #selector(resetNumberSymbols))),
            .note("用空格分隔，按填写顺序从上到下显示，可滚动选择；留空或点「恢复默认」使用内置符号。"),
            .setting("候选词数量", limitRow),
            .note("候选栏只给出词库里的真实词和短语，按词频排序；数量多时可以左右滑动，不必翻页。"),
            .wide(pinyinCheck),
            .note("候选栏左侧显示正在输入的拼音：9 键显示数字对应的拼音，26 键显示输入的字母串，打错时能看出来。"),
            .wide(fuzzyCheck),
            .note("z/zh、c/ch、s/sh、n/l、f/h、前后鼻音不分时开启：按其中任一种拼写输入，"
                  + "两种读音的词都会出现在候选里。"),
            .wide(traditionalCheck),
            .note("候选以繁体显示和上屏；词库本身是简体，学习记录也按简体记。"),
            .wide(learnCheck),
            .note("选过的词下次排在候选前面，不用的会慢慢淡出。"),
            .gap,
            .note("词库：雾凇拼音（rime-ice，GPL-3.0）的字表、基础词库、扩展词库和大字表，"
                  + "权重用 SUBTLEX-CH 口语语料（Cai & Brysbaert 2010，CC BY 4.0）校准；"
                  + "繁简转换表来自 OpenCC（Apache-2.0）。"
                  + "用 tools/build_t9_dictionary.py 重建。"),
        ])
    }

    private var t9LimitField: NSTextField!

    @objc private func chineseLayoutChanged(_ sender: NSPopUpButton) {
        let id = sender.indexOfSelectedItem == 1 ? KeyboardLayout.pinyin26ID : KeyboardLayout.nineKeyID
        keyboard?.chooseChineseLayout(id)
    }

    @objc private func t9LimitChanged(_ sender: NSTextField) {
        let limit = Settings.clampT9CandidateLimit(sender.integerValue)
        sender.integerValue = limit
        keyboard?.applyT9CandidateLimit(limit)
    }

    @objc private func t9PinyinToggled(_ sender: NSButton) {
        keyboard?.applyT9ShowsPinyin(sender.state == .on)
    }

    @objc private func t9FuzzyToggled(_ sender: NSButton) {
        keyboard?.applyT9FuzzyPinyin(sender.state == .on)
    }

    @objc private func t9TraditionalToggled(_ sender: NSButton) {
        keyboard?.applyT9Traditional(sender.state == .on)
    }

    @objc private func t9LearnToggled(_ sender: NSButton) {
        keyboard?.applyT9LearnWords(sender.state == .on)
    }

    // MARK: - Custom symbol columns

    private func makeSymbolsField(_ symbols: [String], action: Selector) -> NSTextField {
        let field = NSTextField()
        field.stringValue = SymbolList.format(symbols)
        field.placeholderString = "用空格分隔符号"
        field.font = NSFont.systemFont(ofSize: 12)
        field.target = self
        field.action = action
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 300).isActive = true
        return field
    }

    private func symbolRow(field: NSTextField, reset: Selector) -> NSView {
        let resetButton = NSButton(title: "恢复默认", target: self, action: reset)
        resetButton.bezelStyle = .rounded
        resetButton.controlSize = .small
        let stack = NSStackView(views: [field, resetButton])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        return stack
    }

    @objc private func nineSymbolsChanged(_ sender: NSTextField) {
        applySymbolsField(sender, defaults: KeyboardLayout.nineKeySymbols,
                          change: onNineKeySymbolsChange)
    }

    @objc private func numberSymbolsChanged(_ sender: NSTextField) {
        applySymbolsField(sender, defaults: KeyboardLayout.numberPageSymbols,
                          change: onNumberPageSymbolsChange)
    }

    @objc private func resetNineSymbols() {
        nineSymbolsField.stringValue = SymbolList.format(KeyboardLayout.nineKeySymbols)
        onNineKeySymbolsChange(KeyboardLayout.nineKeySymbols)
    }

    @objc private func resetNumberSymbols() {
        numberSymbolsField.stringValue = SymbolList.format(KeyboardLayout.numberPageSymbols)
        onNumberPageSymbolsChange(KeyboardLayout.numberPageSymbols)
    }

    private func applySymbolsField(_ sender: NSTextField, defaults: [String],
                                   change: ([String]) -> Void) {
        let parsed = SymbolList.parse(sender.stringValue)
        if parsed.isEmpty {
            // Clearing the field means the factory list; show it again so
            // the keyboard and the field stay in step.
            sender.stringValue = SymbolList.format(defaults)
            change(defaults)
        } else {
            sender.stringValue = SymbolList.format(parsed)
            change(parsed)
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        if field === nineSymbolsField { nineSymbolsChanged(field) }
        else if field === numberSymbolsField { numberSymbolsChanged(field) }
    }

    // MARK: - Apps tab (the running-applications panel)

    // MARK: - Form building
    //
    // Every pane is an NSGridView under constraints. Nothing here is positioned
    // by hand, which is the whole point: fixed frames measured from AppKit's
    // bottom-left origin are what put the controls in the wrong half of the
    // window each time it was resized, and no amount of shifting them
    // afterwards could survive NSTabView laying the pane out again.
    //
    // The shape follows System Settings: labels right-aligned in the first
    // column, controls left-aligned in the second, one set of margins for the
    // whole application.

    private enum Metrics {
        static let margin: CGFloat = 24
        static let rowGap: CGFloat = 12
        static let columnGap: CGFloat = 12
        static let sliderWidth: CGFloat = 220
        static let sectionGap: CGFloat = 10
    }

    private enum FormRow {
        case setting(String, NSView)      // label | control
        case tall(String, NSView)         // same, with the label at the top
        case wide(NSView)                 // no label: sits in the control column
        case note(String)                 // secondary text under a setting
        case gap
    }

    @discardableResult
    private func pane(_ rows: [FormRow], keep: ((String, NSGridRow) -> Void)? = nil) -> NSView {
        let grid = NSGridView(numberOfColumns: 2, rows: 0)
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = Metrics.rowGap
        grid.columnSpacing = Metrics.columnGap
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading

        for row in rows {
            switch row {
            case .setting(let title, let control):
                let label = NSTextField(labelWithString: title)
                let r = grid.addRow(with: [label, control])
                r.yPlacement = .center
                keep?(title, r)
            case .tall(let title, let control):
                let label = NSTextField(labelWithString: title)
                let r = grid.addRow(with: [label, control])
                // A label beside a tall box belongs at its top edge, not
                // floating in the middle of it.
                r.yPlacement = .top
                keep?(title, r)
            case .wide(let view):
                // In the control column, not across both: a merged cell takes
                // the first column's alignment, and that one is right-aligned
                // because it holds the labels — which is how every standalone
                // checkbox ended up hugging the right edge.
                let r = grid.addRow(with: [NSGridCell.emptyContentView, view])
                keep?("", r)
            case .note(let text):
                let label = NSTextField(wrappingLabelWithString: text)
                label.font = .systemFont(ofSize: 11)
                label.textColor = .secondaryLabelColor
                label.preferredMaxLayoutWidth = 380
                let r = grid.addRow(with: [NSGridCell.emptyContentView, label])
                keep?(text, r)
            case .gap:
                let r = grid.addRow(with: [NSGridCell.emptyContentView])
                r.height = Metrics.sectionGap
            }
        }

        let container = NSView()
        grid.setContentHuggingPriority(.defaultHigh, for: .vertical)
        container.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: container.topAnchor, constant: Metrics.margin),
            grid.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Metrics.margin),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor,
                                           constant: -Metrics.margin),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor,
                                         constant: -Metrics.margin),
        ])
        return container
    }

    /// A slider with its readout beside it — the shape most settings here take.
    private func sliderRow(value: Int, range: ClosedRange<Int>, action: Selector)
        -> (NSSlider, NSTextField, NSView) {
        let slider = NSSlider(value: Double(value),
                              minValue: Double(range.lowerBound),
                              maxValue: Double(range.upperBound),
                              target: self, action: action)
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: Metrics.sliderWidth).isActive = true

        let readout = NSTextField(labelWithString: "\(value)")
        readout.alignment = .left
        readout.translatesAutoresizingMaskIntoConstraints = false
        readout.widthAnchor.constraint(greaterThanOrEqualToConstant: 62).isActive = true

        let stack = NSStackView(views: [slider, readout])
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.alignment = .centerY
        return (slider, readout, stack)
    }

    /// − [slider] + [field] unit — the shape every numeric setting takes.
    ///
    /// The stepper buttons are not decoration here: a head tracker hits a
    /// button far more easily than it drags a slider, so the buttons are the
    /// reliable way in and the slider is for a quick sweep.
    private func sliderWithSteppers(slider: NSSlider, field: NSTextField, unit: String,
                                    sliderWidth: CGFloat = 150,
                                    minus: Selector, plus: Selector) -> NSView {
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: sliderWidth).isActive = true
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 56).isActive = true
        let stack = NSStackView(views: [makeStepButton("\u{2212}", minus),
                                        slider,
                                        makeStepButton("+", plus),
                                        field,
                                        NSTextField(labelWithString: unit)])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        return stack
    }

    /// − [field] unit + — the stepper shape.
    private func stepperRow(field: NSTextField, unit: String,
                            minus: Selector, plus: Selector) -> NSView {
        let minusButton = makeStepButton("\u{2212}", minus)
        let plusButton = makeStepButton("+", plus)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 62).isActive = true
        let unitLabel = NSTextField(labelWithString: unit)
        let stack = NSStackView(views: [minusButton, field, unitLabel, plusButton])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        return stack
    }

    private func textArea(_ contents: [String], height: CGFloat) -> (NSTextView, NSView) {
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: 420).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true

        let text = NSTextView()
        text.isEditable = true
        text.isRichText = false
        text.font = .systemFont(ofSize: 13)
        text.string = contents.joined(separator: "\n")
        text.autoresizingMask = [.width]
        text.delegate = self
        scroll.documentView = text
        return (text, scroll)
    }

    private func makeAppsView(iconSize: Int, opacity: Int,
                              hidden: [String], autoHide: Int,
                              hoverZoom: Bool,
                              outlineWidth: Int, outlineGap: Int,
                              iconSpacing: Int, edgeSpacing: Int) -> NSView {

        /// Every numeric setting here takes the same shape as the rest of the
        /// window: buttons to step, a slider to sweep, a field to read.
        func numeric(_ value: Int, _ range: ClosedRange<Int>, _ unit: String,
                     slider action: Selector, field: Selector,
                     minus: Selector, plus: Selector) -> (NSSlider, NSTextField, NSView) {
            let slider = NSSlider(value: Double(value),
                                  minValue: Double(range.lowerBound),
                                  maxValue: Double(range.upperBound),
                                  target: self, action: action)
            let field = numberField(value: value, range: range, action: field)
            let row = sliderWithSteppers(slider: slider, field: field, unit: unit,
                                         minus: minus, plus: plus)
            return (slider, field, row)
        }

        let (iconSlider, iconField, iconRow) = numeric(
            iconSize, Settings.appPanelIconRange, "点",
            slider: #selector(appIconSliderChanged(_:)), field: #selector(appIconFieldChanged(_:)),
            minus: #selector(appIconMinus), plus: #selector(appIconPlus))
        appIconSlider = iconSlider; appIconField = iconField

        let (opacitySl, opacityFl, opacityRow) = numeric(
            opacity, Settings.appPanelOpacityRange, "%",
            slider: #selector(appOpacitySliderChanged(_:)), field: #selector(appOpacityFieldChanged(_:)),
            minus: #selector(appOpacityMinus), plus: #selector(appOpacityPlus))
        appOpacitySlider = opacitySl; appOpacityValue = opacityFl

        let (hideSl, hideFl, hideRow) = numeric(
            autoHide, Settings.appPanelAutoHideRange, "秒",
            slider: #selector(appAutoHideSliderChanged(_:)), field: #selector(appAutoHideFieldChanged(_:)),
            minus: #selector(appAutoHideMinus), plus: #selector(appAutoHidePlus))
        appAutoHideSlider = hideSl; appAutoHideValue = hideFl

        let (widthSl, widthFl, widthRow) = numeric(
            outlineWidth, Settings.appPanelOutlineWidthRange, "点",
            slider: #selector(appOutlineWidthChanged(_:)), field: #selector(appOutlineWidthFieldChanged(_:)),
            minus: #selector(appOutlineWidthMinus), plus: #selector(appOutlineWidthPlus))
        appOutlineWidthSlider = widthSl; appOutlineWidthValue = widthFl

        let (gapSl, gapFl, gapRow) = numeric(
            outlineGap, Settings.appPanelOutlineGapRange, "点",
            slider: #selector(appOutlineGapChanged(_:)), field: #selector(appOutlineGapFieldChanged(_:)),
            minus: #selector(appOutlineGapMinus), plus: #selector(appOutlineGapPlus))
        appOutlineGapSlider = gapSl; appOutlineGapValue = gapFl

        let (spacingSl, spacingFl, spacingRow) = numeric(
            iconSpacing, Settings.appPanelIconSpacingRange, "点",
            slider: #selector(appIconSpacingChanged(_:)), field: #selector(appIconSpacingFieldChanged(_:)),
            minus: #selector(appIconSpacingMinus), plus: #selector(appIconSpacingPlus))
        appIconSpacingSlider = spacingSl; appIconSpacingValue = spacingFl

        let (edgeSl, edgeFl, edgeRow) = numeric(
            edgeSpacing, Settings.appPanelEdgeSpacingRange, "点",
            slider: #selector(appEdgeSpacingChanged(_:)), field: #selector(appEdgeSpacingFieldChanged(_:)),
            minus: #selector(appEdgeSpacingMinus), plus: #selector(appEdgeSpacingPlus))
        appEdgeSpacingSlider = edgeSl; appEdgeSpacingValue = edgeFl

        let zoomBox = NSButton(checkboxWithTitle: "鼠标指向图标时放大",
                               target: self, action: #selector(appHoverZoomToggled(_:)))
        zoomBox.state = hoverZoom ? .on : .off

        let (text, scroll) = textArea(hidden, height: 90)
        appHiddenView = text

        return pane([
            .note("从键盘顶栏左上角的「应用切换」图标（四个小方块）打开运行中的应用面板；"
                  + "完整键盘布局里的应用切换键也能打开它。"),
            .gap,
            .setting("图标大小", iconRow),
            .setting("图标间距", spacingRow),
            .setting("边缘留白", edgeRow),
            .setting("背景不透明度", opacityRow),
            .setting("自动收起", hideRow),
            .note("0 表示不自动收起，需要手动关闭。"),
            .gap,
            .setting("描边粗细", widthRow),
            .setting("描边距离", gapRow),
            .note("白色描边标记当前指向的图标，0 表示不画描边。"),
            .wide(zoomBox),
            .note("放大效果需要鼠标指针悬停在图标上；只用触屏点按时不会触发。"),
            .gap,
            .tall("从不显示的应用", scroll),
            .note("每行一个应用名称。"),
        ])
    }

    // Each setting: the slider, the field and the two buttons all end in one
    // place, so they cannot drift apart from each other.

    private func applyAppIcon(_ raw: Int) {
        let pt = Settings.clampAppPanelIcon(raw)
        appIconField.integerValue = pt; appIconSlider.integerValue = pt
        onAppPanelIconChange(pt)
    }
    @objc private func appIconSliderChanged(_ s: NSSlider) { applyAppIcon(s.integerValue) }
    @objc private func appIconFieldChanged(_ f: NSTextField) { applyAppIcon(f.integerValue) }
    @objc private func appIconMinus() { applyAppIcon(appIconField.integerValue - 4) }
    @objc private func appIconPlus()  { applyAppIcon(appIconField.integerValue + 4) }

    private func applyAppOpacity(_ raw: Int) {
        let percent = Settings.clampAppPanelOpacity(raw)
        appOpacityValue.integerValue = percent; appOpacitySlider.integerValue = percent
        onAppPanelOpacityChange(percent)
    }
    @objc private func appOpacitySliderChanged(_ s: NSSlider) { applyAppOpacity(s.integerValue) }
    @objc private func appOpacityFieldChanged(_ f: NSTextField) { applyAppOpacity(f.integerValue) }
    @objc private func appOpacityMinus() { applyAppOpacity(appOpacityValue.integerValue - step) }
    @objc private func appOpacityPlus()  { applyAppOpacity(appOpacityValue.integerValue + step) }

    private func applyAppAutoHide(_ raw: Int) {
        let seconds = Settings.clampAppPanelAutoHide(raw)
        appAutoHideValue.integerValue = seconds; appAutoHideSlider.integerValue = seconds
        onAppPanelAutoHideChange(seconds)
    }
    @objc private func appAutoHideSliderChanged(_ s: NSSlider) { applyAppAutoHide(s.integerValue) }
    @objc private func appAutoHideFieldChanged(_ f: NSTextField) { applyAppAutoHide(f.integerValue) }
    @objc private func appAutoHideMinus() { applyAppAutoHide(appAutoHideValue.integerValue - 1) }
    @objc private func appAutoHidePlus()  { applyAppAutoHide(appAutoHideValue.integerValue + 1) }

    private func applyAppOutlineWidth(_ raw: Int) {
        let pt = Settings.clampAppPanelOutlineWidth(raw)
        appOutlineWidthValue.integerValue = pt; appOutlineWidthSlider.integerValue = pt
        onAppPanelOutlineWidthChange(pt)
    }
    @objc private func appOutlineWidthChanged(_ s: NSSlider) { applyAppOutlineWidth(s.integerValue) }
    @objc private func appOutlineWidthFieldChanged(_ f: NSTextField) { applyAppOutlineWidth(f.integerValue) }
    @objc private func appOutlineWidthMinus() { applyAppOutlineWidth(appOutlineWidthValue.integerValue - 1) }
    @objc private func appOutlineWidthPlus()  { applyAppOutlineWidth(appOutlineWidthValue.integerValue + 1) }

    private func applyAppIconSpacing(_ raw: Int) {
        let pt = Settings.clampAppPanelIconSpacing(raw)
        appIconSpacingValue.integerValue = pt; appIconSpacingSlider.integerValue = pt
        onAppPanelIconSpacingChange(pt)
    }
    @objc private func appIconSpacingChanged(_ s: NSSlider) { applyAppIconSpacing(s.integerValue) }
    @objc private func appIconSpacingFieldChanged(_ f: NSTextField) { applyAppIconSpacing(f.integerValue) }
    @objc private func appIconSpacingMinus() { applyAppIconSpacing(appIconSpacingValue.integerValue - 2) }
    @objc private func appIconSpacingPlus()  { applyAppIconSpacing(appIconSpacingValue.integerValue + 2) }

    private func applyAppEdgeSpacing(_ raw: Int) {
        let pt = Settings.clampAppPanelEdgeSpacing(raw)
        appEdgeSpacingValue.integerValue = pt; appEdgeSpacingSlider.integerValue = pt
        onAppPanelEdgeSpacingChange(pt)
    }
    @objc private func appEdgeSpacingChanged(_ s: NSSlider) { applyAppEdgeSpacing(s.integerValue) }
    @objc private func appEdgeSpacingFieldChanged(_ f: NSTextField) { applyAppEdgeSpacing(f.integerValue) }
    @objc private func appEdgeSpacingMinus() { applyAppEdgeSpacing(appEdgeSpacingValue.integerValue - 2) }
    @objc private func appEdgeSpacingPlus()  { applyAppEdgeSpacing(appEdgeSpacingValue.integerValue + 2) }

    private func applyAppOutlineGap(_ raw: Int) {
        let pt = Settings.clampAppPanelOutlineGap(raw)
        appOutlineGapValue.integerValue = pt; appOutlineGapSlider.integerValue = pt
        onAppPanelOutlineGapChange(pt)
    }
    @objc private func appOutlineGapChanged(_ s: NSSlider) { applyAppOutlineGap(s.integerValue) }
    @objc private func appOutlineGapFieldChanged(_ f: NSTextField) { applyAppOutlineGap(f.integerValue) }
    @objc private func appOutlineGapMinus() { applyAppOutlineGap(appOutlineGapValue.integerValue - 1) }
    @objc private func appOutlineGapPlus()  { applyAppOutlineGap(appOutlineGapValue.integerValue + 1) }

    @objc private func appHoverZoomToggled(_ sender: NSButton) {
        onAppPanelHoverZoomChange(sender.state == .on)
    }

    private func makeAboutView() -> NSView {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "\u{2014}"
        let build = (info?["CFBundleVersion"] as? String) ?? ""

        let icon = NSImageView()
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true

        let name = NSTextField(labelWithString: "PadKeyboard")
        name.font = .systemFont(ofSize: 18, weight: .semibold)

        let ver = NSTextField(labelWithString: "版本 \(version)" + (build.isEmpty ? "" : "（\(build)）"))
        ver.textColor = .secondaryLabelColor

        let desc = NSTextField(labelWithString: "悬浮屏幕键盘 · 九宫格 / 26 键拼音中文输入 · 最初基于 AllyKeyboard（MIT，© Oleg Tishkin）")
        desc.textColor = .secondaryLabelColor

        let link = NSButton(title: "在 GitHub 上查看", target: self, action: #selector(openRepo))
        link.bezelStyle = .rounded

        let stack = NSStackView(views: [icon, name, ver, desc, link])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 40),
        ])
        return container
    }

    @objc private func openRepo() {
        if let url = URL(string: "https://github.com/GJR787878/PadKeyboard") {
            NSWorkspace.shared.open(url)
        }
    }

    private func makeGeneralView(currentPercent: Int, currentStartCollapsed: Bool,
                                 currentAutoShowOnTextFocus: Bool,
                                 currentHideFromCapture: Bool, currentFadeDuringVideo: Bool,
                                 currentFadeWhenIdle: Bool, currentIdleFadeMinutes: Int,
                                 currentTheme: String) -> NSView {
        let loginCheck = NSButton(checkboxWithTitle: "开机自动启动（启动时隐藏键盘）",
                                  target: self, action: #selector(loginToggled(_:)))
        loginCheck.state = LoginItem.isEnabled ? .on : .off

        let collapsedCheck = NSButton(checkboxWithTitle: "启动后收起（不显示键盘）",
                                      target: self, action: #selector(startCollapsedToggled(_:)))
        collapsedCheck.state = currentStartCollapsed ? .on : .off

        let autoShowCheck = NSButton(checkboxWithTitle: "点到输入框时自动弹出",
                                     target: self, action: #selector(autoShowOnTextFocusToggled(_:)))
        autoShowCheck.state = currentAutoShowOnTextFocus ? .on : .off

        let captureCheck = NSButton(checkboxWithTitle: "截图和录屏中隐藏",
                                    target: self, action: #selector(hideFromCaptureToggled(_:)))
        captureCheck.state = currentHideFromCapture ? .on : .off

        let videoCheck = NSButton(checkboxWithTitle: "全屏播放视频时变淡",
                                  target: self, action: #selector(fadeDuringVideoToggled(_:)))
        videoCheck.state = currentFadeDuringVideo ? .on : .off

        let idleCheck = NSButton(checkboxWithTitle: "无操作时变淡",
                                 target: self, action: #selector(fadeWhenIdleToggled(_:)))
        idleCheck.state = currentFadeWhenIdle ? .on : .off
        idleMinutesField = numberField(value: currentIdleFadeMinutes, range: Settings.idleFadeMinutesRange,
                                       action: #selector(idleMinutesFieldChanged(_:)))

        let fmt = NumberFormatter()
        fmt.numberStyle = .none
        fmt.allowsFloats = false
        fmt.minimum = NSNumber(value: Settings.percentRange.lowerBound)
        fmt.maximum = NSNumber(value: Settings.percentRange.upperBound)
        percentField = NSTextField()
        percentField.formatter = fmt
        percentField.integerValue = currentPercent
        percentField.alignment = .center
        percentField.target = self
        percentField.action = #selector(fieldChanged(_:))

        let themePopup = NSPopUpButton()
        for t in AppConfig.Theme.allCases {
            themePopup.addItem(withTitle: t.displayName)
            themePopup.lastItem?.representedObject = t.rawValue
        }
        if let idx = AppConfig.Theme.allCases.firstIndex(where: { $0.rawValue == currentTheme }) {
            themePopup.selectItem(at: idx)
        }
        themePopup.target = self
        themePopup.action = #selector(themeChanged(_:))

        return pane([
            .setting("启动", loginCheck),
            .wide(collapsedCheck),
            .wide(autoShowCheck),
            .note("焦点进入文本框时自动升起键盘，离开时自动收起——像平板上的悬浮键盘。"
                  + "覆盖普通输入框、搜索框、下拉框、对话框和密码框，每半秒复查一次焦点，"
                  + "弹窗里也能自动弹出。需要辅助功能权限。"),
            .note("「开机自动启动」和「启动后收起」在下次启动 PadKeyboard 时生效。"),
            .gap,
            .setting("截图", captureCheck),
            .note("键盘照常显示，但不会出现在截图、录屏和屏幕共享里。关闭后即可截下键盘。"),
            .gap,
            .setting("淡出", idleCheck),
            .setting("无操作多久后", stepperRow(field: idleMinutesField, unit: "分钟",
                                                  minus: #selector(idleMinutesMinus),
                                                  plus: #selector(idleMinutesPlus))),
            .note("这么久不操作后，键盘和悬浮按钮会变淡到几乎看不见；"
                  + "动一下鼠标、点一下或触摸键盘、滚动页面都会立刻恢复。"),
            .wide(videoCheck),
            .note("全屏播放视频时，键盘和悬浮按钮会变淡；把鼠标移到键盘上、或点一下 / 触摸键盘会恢复，"
                  + "离开后 30 秒再次变淡。"),
            .gap,
            .setting("键盘大小", stepperRow(field: percentField, unit: "%",
                                                 minus: #selector(minusTapped),
                                                 plus: #selector(plusTapped))),
            .setting("主题", themePopup),
        ])
    }

    private func makeBarsView(topBarShow: Bool, topBarHeight: Int, bottomBarShow: Bool, bottomBarHeight: Int,
                              dragToMove: Bool, dragCooldownMs: Int) -> NSView {
        let topShowCheck = NSButton(checkboxWithTitle: "显示顶栏",
                                    target: self, action: #selector(topShowToggled(_:)))
        topShowCheck.state = topBarShow ? .on : .off
        topBarField = makeBarField(value: topBarHeight, range: Settings.topBarHeightRange,
                                   action: #selector(topBarFieldChanged(_:)))

        let showCheck = NSButton(checkboxWithTitle: "显示底栏",
                                 target: self, action: #selector(bottomShowToggled(_:)))
        showCheck.state = bottomBarShow ? .on : .off
        bottomBarField = makeBarField(value: bottomBarHeight, range: Settings.bottomBarHeightRange,
                                      action: #selector(bottomBarFieldChanged(_:)))

        let dragCheck = NSButton(checkboxWithTitle: "拖动按键移动键盘",
                                 target: self, action: #selector(dragToMoveToggled(_:)))
        dragCheck.state = dragToMove ? .on : .off

        let cdFmt = NumberFormatter()
        cdFmt.numberStyle = .none; cdFmt.allowsFloats = false
        cdFmt.minimum = NSNumber(value: Settings.dragCooldownRange.lowerBound)
        cdFmt.maximum = NSNumber(value: Settings.dragCooldownRange.upperBound)
        cooldownField = NSTextField()
        cooldownField.formatter = cdFmt
        cooldownField.integerValue = dragCooldownMs
        cooldownField.alignment = .center
        cooldownField.target = self
        cooldownField.action = #selector(cooldownChanged(_:))
        cooldownField.translatesAutoresizingMaskIntoConstraints = false
        cooldownField.widthAnchor.constraint(equalToConstant: 62).isActive = true
        let cdUnit = NSTextField(labelWithString: "毫秒")
        let cdStack = NSStackView(views: [cooldownField, cdUnit])
        cdStack.orientation = .horizontal
        cdStack.spacing = 8

        let cooldownTitle = "拖动冷却"
        let cooldownNote = "用按键把键盘拖走之后，这段时间内忽略按键，防止松手时的点击误打出字符。"
            + "0 表示不启用。"

        // The cooldown row belongs to drag-to-move and is hidden with it. Whole
        // grid rows are hidden, not the views inside them, so nothing leaves a
        // hole behind.
        var rows: [NSGridRow] = []
        let view = pane([
            .wide(topShowCheck),
            .setting("顶栏高度", stepperRow(field: topBarField, unit: "点",
                                                  minus: #selector(topBarMinusTapped),
                                                  plus: #selector(topBarPlusTapped))),
            .gap,
            .wide(showCheck),
            .setting("底栏高度", stepperRow(field: bottomBarField, unit: "点",
                                                     minus: #selector(bottomBarMinusTapped),
                                                     plus: #selector(bottomBarPlusTapped))),
            .gap,
            .wide(dragCheck),
            .setting(cooldownTitle, cdStack),
            .note(cooldownNote),
        ], keep: { title, row in
            if title == cooldownTitle || title == cooldownNote { rows.append(row) }
        })
        cooldownRows = rows
        cooldownRows.forEach { $0.isHidden = !dragToMove }
        return view
    }

    private func makeBarField(value: Int, range: ClosedRange<Int>, action: Selector) -> NSTextField {
        let fmt = NumberFormatter()
        fmt.numberStyle = .none
        fmt.allowsFloats = false
        fmt.minimum = NSNumber(value: range.lowerBound)
        fmt.maximum = NSNumber(value: range.upperBound)
        let field = NSTextField()
        field.formatter = fmt
        field.integerValue = value
        field.alignment = .center
        field.target = self
        field.action = action
        return field
    }

    /// Show/hide animation: a word on what it is, then the effects as a
    /// checklist — one, the other, both, or none for no animation at all.
    private func makeAnimationView(slide: Bool, fade: Bool) -> NSView {
        let intro = NSTextField(wrappingLabelWithString:
            "键盘显示和隐藏时的动画：从悬浮按钮或菜单栏打开、收起键盘时播放。"
            + "可选一种效果，也可以两种都选。")
        intro.preferredMaxLayoutWidth = 380

        let slideCheck = NSButton(checkboxWithTitle: "从底部滑入",
                                  target: self, action: #selector(showHideSlideToggled(_:)))
        slideCheck.state = slide ? .on : .off
        let fadeCheck = NSButton(checkboxWithTitle: "淡入淡出",
                                 target: self, action: #selector(showHideFadeToggled(_:)))
        fadeCheck.state = fade ? .on : .off
        let effects = NSStackView(views: [slideCheck, fadeCheck])
        effects.orientation = .vertical
        effects.alignment = .leading
        effects.spacing = 8

        return pane([
            .wide(intro),
            .gap,
            .tall("效果", effects),
            .note("都不勾选时，键盘直接出现和消失。系统开启「减弱动态效果」时不播放滑动。"),
        ])
    }

    private func makeSuggestionsView(current: Bool, savedPhrases: [String],
                                     learnWords: Bool, spaceAfter: Bool,
                                     learnedWords: [String]) -> NSView {
        let check = NSButton(checkboxWithTitle: "打字时显示联想词",
                             target: self, action: #selector(suggestionsToggled(_:)))
        check.state = current ? .on : .off
        let spaceCheck = NSButton(checkboxWithTitle: "选中联想词后自动加空格",
                                  target: self, action: #selector(spaceAfterToggled(_:)))
        spaceCheck.state = spaceAfter ? .on : .off
        let learnCheck = NSButton(checkboxWithTitle: "学习你输入过的词",
                                  target: self, action: #selector(learnWordsToggled(_:)))
        learnCheck.state = learnWords ? .on : .off
        let nextCheck = NSButton(checkboxWithTitle: "联想下一个词",
                                 target: self, action: #selector(nextWordToggled(_:)))
        nextCheck.state = (keyboard?.currentSuggestNextWord ?? true) ? .on : .off
        let forgetPairs = NSButton(title: "清除词组联想…", target: self, action: #selector(forgetWordPairs))
        forgetPairs.bezelStyle = .rounded
        pairCountLabel.stringValue = Self.pairCountText(keyboard?.learnedPairCount ?? 0)
        pairCountLabel.textColor = .secondaryLabelColor
        let pairsRow = NSStackView(views: [forgetPairs, pairCountLabel])
        pairsRow.spacing = 10
        let (wordsView, wordsScroll) = textArea(learnedWords, height: 110)
        learnedWordsView = wordsView
        appliedLearnedWords = learnedWords
        return pane([
            .wide(check),
            .wide(spaceCheck),
            .note("开启后，接着输入的标点（. , ! ? : ;）、回车或 Tab 会自动收回那个空格；"
                  + "关闭则词保持未结束，需要自己继续输入或收尾。"),
            .wide(learnCheck),
            .wide(nextCheck),
            .note("打完一个词和空格后、下一个词还没开始输入时，优先显示你常接在它后面的词——"
                  + "可以接着选下去，凑成常用短语。一个组合用到两次后才会出现，不用了会慢慢消失；"
                  + "句末和密码框里不会出现。"),
            .wide(pairsRow),
            .gap,
            .tall("已学会的词", wordsScroll),
            .note("你常用的词会在候选里排前面。新词和带连字符的词用两次后收录，词典里有的词三次；"
                  + "不用的会淡出。密码框里输入的内容不会记录。每行一个词：删掉一行即忘记它，"
                  + "加一行即保留它；离开列表后生效。"),
            .gap,
            .note("短语现在属于各个「短语键」，可以给不同按键设不同列表：布局 ▸ 编辑布局…，"
                  + "选中按键 →「编辑按键…」。没有自己列表的按键沿用以前保存在这里的列表。"),
        ])
    }

    private func makeLauncherView(width: Int, opacity: Int) -> NSView {
        widthField = numberField(value: width, range: Settings.launcherWidthRange,
                                 action: #selector(widthFieldChanged(_:)))
        widthSlider = NSSlider(value: Double(width),
                               minValue: Double(Settings.launcherWidthRange.lowerBound),
                               maxValue: Double(Settings.launcherWidthRange.upperBound),
                               target: self, action: #selector(widthSliderChanged(_:)))

        opacityValue = numberField(value: opacity, range: Settings.launcherOpacityRange,
                                   action: #selector(opacityFieldChanged(_:)))
        opacitySlider = NSSlider(value: Double(opacity),
                                 minValue: Double(Settings.launcherOpacityRange.lowerBound),
                                 maxValue: Double(Settings.launcherOpacityRange.upperBound),
                                 target: self, action: #selector(opacitySliderChanged(_:)))

        return pane([
            .setting("悬浮按钮大小", sliderWithSteppers(slider: widthSlider, field: widthField,
                                                          unit: "点",
                                                          minus: #selector(widthMinusTapped),
                                                          plus: #selector(widthPlusTapped))),
            .setting("不透明度", sliderWithSteppers(slider: opacitySlider, field: opacityValue,
                                                   unit: "%",
                                                   minus: #selector(opacityMinusTapped),
                                                   plus: #selector(opacityPlusTapped))),
            .note("键盘隐藏时的小悬浮按钮，点它把键盘叫回来。"),
        ])
    }

    /// A field that only takes whole numbers in range.
    private func numberField(value: Int, range: ClosedRange<Int>, action: Selector) -> NSTextField {
        let fmt = NumberFormatter()
        fmt.numberStyle = .none
        fmt.allowsFloats = false
        fmt.minimum = NSNumber(value: range.lowerBound)
        fmt.maximum = NSNumber(value: range.upperBound)
        let field = NSTextField()
        field.formatter = fmt
        field.integerValue = value
        field.alignment = .center
        field.target = self
        field.action = action
        return field
    }

    private func makeStepButton(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.font = NSFont.systemFont(ofSize: 16, weight: .medium)
        return b
    }

    @objc private func minusTapped()  { applyPercent(percentField.integerValue - sizeStep) }
    @objc private func plusTapped()   { applyPercent(percentField.integerValue + sizeStep) }
    @objc private func fieldChanged(_ sender: NSTextField) { applyPercent(sender.integerValue) }

    private func applyPercent(_ raw: Int) {
        let percent = Settings.clampPercent(raw)
        percentField.integerValue = percent
        onPercentChange(percent)
    }

    @objc private func widthMinusTapped() { applyWidth(widthField.integerValue - step) }
    @objc private func widthPlusTapped()  { applyWidth(widthField.integerValue + step) }
    @objc private func widthFieldChanged(_ sender: NSTextField) { applyWidth(sender.integerValue) }
    @objc private func widthSliderChanged(_ sender: NSSlider) { applyWidth(sender.integerValue) }

    private func applyWidth(_ raw: Int) {
        let width = Settings.clampLauncherWidth(raw)
        widthField.integerValue = width
        widthSlider.integerValue = width
        onLauncherWidthChange(width)
    }

    @objc private func opacitySliderChanged(_ sender: NSSlider) { applyOpacity(sender.integerValue) }
    @objc private func opacityMinusTapped() { applyOpacity(opacityValue.integerValue - step) }
    @objc private func opacityPlusTapped()  { applyOpacity(opacityValue.integerValue + step) }
    @objc private func opacityFieldChanged(_ sender: NSTextField) { applyOpacity(sender.integerValue) }

    private func applyOpacity(_ raw: Int) {
        let percent = Settings.clampLauncherOpacity(raw)
        opacityValue.integerValue = percent
        opacitySlider.integerValue = percent
        onLauncherOpacityChange(percent)
    }

    @objc private func topBarMinusTapped() { applyTopBar(topBarField.integerValue - 1) }
    @objc private func topBarPlusTapped()  { applyTopBar(topBarField.integerValue + 1) }
    @objc private func topBarFieldChanged(_ sender: NSTextField) { applyTopBar(sender.integerValue) }

    private func applyTopBar(_ raw: Int) {
        let pt = Settings.clampTopBarHeight(raw)
        topBarField.integerValue = pt
        onTopBarHeightChange(pt)
    }

    @objc private func dragToMoveToggled(_ sender: NSButton) {
        onDragToMoveChange(sender.state == .on)
        cooldownRows.forEach { $0.isHidden = sender.state != .on }
    }
    @objc private func cooldownChanged(_ sender: NSTextField) {
        let ms = Settings.clampDragCooldown(sender.integerValue)
        cooldownField.integerValue = ms
        onDragCooldownChange(ms)
    }

    @objc private func topShowToggled(_ sender: NSButton) { onTopBarShowChange(sender.state == .on) }
    @objc private func bottomShowToggled(_ sender: NSButton) { onBottomBarShowChange(sender.state == .on) }
    @objc private func bottomBarMinusTapped() { applyBottomBar(bottomBarField.integerValue - 1) }
    @objc private func bottomBarPlusTapped()  { applyBottomBar(bottomBarField.integerValue + 1) }
    @objc private func bottomBarFieldChanged(_ sender: NSTextField) { applyBottomBar(sender.integerValue) }

    private func applyBottomBar(_ raw: Int) {
        let pt = Settings.clampBottomBarHeight(raw)
        bottomBarField.integerValue = pt
        onBottomBarHeightChange(pt)
    }

    @objc private func loginToggled(_ sender: NSButton) {
        let wanted = sender.state == .on
        if !LoginItem.setEnabled(wanted) {
            // The system refused (for example a moved or unsigned copy): do
            // not leave a check mark that says something was turned on.
            sender.state = LoginItem.isEnabled ? .on : .off
            NSSound.beep()
        }
    }

    @objc private func hideFromCaptureToggled(_ sender: NSButton) {
        onHideFromCaptureChange(sender.state == .on)
    }

    @objc private func fadeDuringVideoToggled(_ sender: NSButton) {
        onFadeDuringVideoChange(sender.state == .on)
    }

    @objc private func fadeWhenIdleToggled(_ sender: NSButton) {
        onFadeWhenIdleChange(sender.state == .on)
    }

    @objc private func idleMinutesMinus() { applyIdleMinutes(idleMinutesField.integerValue - 1) }
    @objc private func idleMinutesPlus()  { applyIdleMinutes(idleMinutesField.integerValue + 1) }
    @objc private func idleMinutesFieldChanged(_ sender: NSTextField) { applyIdleMinutes(sender.integerValue) }

    private func applyIdleMinutes(_ raw: Int) {
        let minutes = Settings.clampIdleFadeMinutes(raw)
        idleMinutesField.integerValue = minutes
        onIdleFadeMinutesChange(minutes)
    }

    @objc private func startCollapsedToggled(_ sender: NSButton) {
        onStartCollapsedChange(sender.state == .on)
    }

    @objc private func autoShowOnTextFocusToggled(_ sender: NSButton) {
        onAutoShowOnTextFocusChange(sender.state == .on)
    }

    @objc private func showHideSlideToggled(_ sender: NSButton) {
        onShowHideSlideChange(sender.state == .on)
    }

    @objc private func showHideFadeToggled(_ sender: NSButton) {
        onShowHideFadeChange(sender.state == .on)
    }

    @objc private func themeChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String { onThemeChange(raw) }
    }

    @objc private func suggestionsToggled(_ sender: NSButton) {
        onShowSuggestionsChange(sender.state == .on)
    }

    @objc private func spaceAfterToggled(_ sender: NSButton) {
        onSpaceAfterSuggestionChange(sender.state == .on)
    }

    @objc private func learnWordsToggled(_ sender: NSButton) {
        onLearnWordsChange(sender.state == .on)
    }

    // MARK: - Next words

    /// The keyboard, for the next-word options: asked directly rather than
    /// through another pair of init arguments.
    private var keyboard: ViewController? {
        NSApp.windows.first(where: { $0 is KeyboardPanel })?.contentViewController as? ViewController
    }

    private let pairCountLabel = NSTextField(labelWithString: "")

    private static func pairCountText(_ n: Int) -> String {
        "已学会 \(n) 个词组"
    }

    @objc private func nextWordToggled(_ sender: NSButton) {
        keyboard?.applySuggestNextWord(sender.state == .on)
    }

    @objc private func forgetWordPairs() {
        let alert = NSAlert()
        alert.messageText = "清除已学会的全部词组？"
        alert.informativeText = "下一个词的联想会从头开始学习，且无法恢复。"
        alert.addButton(withTitle: "清除")
        alert.addButton(withTitle: "取消")
        guard let window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            self.keyboard?.forgetWordPairs()
            self.pairCountLabel.stringValue = Self.pairCountText(0)
        }
    }

    /// Two text views share this delegate — the learned words and the list of
    /// applications to leave out — so it must ask which one changed.
    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView else { return }
        let lines = textView.string
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if textView === appHiddenView {
            onAppPanelHiddenChange(lines)
        } else if textView === learnedWordsView {
            // Nothing here: the list is applied when editing is over — focus
            // leaves it, the window closes or stops being key, Settings is
            // reopened, or the app quits — never in the middle. At head-mouse speed any pause can
            // fall inside a word, and a half-typed line would be taken for a
            // word added, and the word being edited for one removed.
        }
    }

    func textDidEndEditing(_ notification: Notification) {
        if (notification.object as? NSTextView) === learnedWordsView { applyLearnedWordsEdit() }
    }

    /// Apply the edits made to the learned words since last applied: when the
    /// list loses focus, when the window closes, before it is replaced by a
    /// new one, and at quit.
    func applyLearnedWordsEdit() {
        guard let view = learnedWordsView else { return }
        let lines = view.string
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let edit = UserVocabulary.listEdit(from: appliedLearnedWords, to: lines)
        appliedLearnedWords = lines
        if !edit.added.isEmpty || !edit.removed.isEmpty { onLearnedWordsChange(edit.added, edit.removed) }
    }

    func present() {
        window?.center()
        positionClearOfKeyboard()
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The settings window is ordinary-level while the keyboard sits in the
    /// accessibility level above everything. Centred on a 1060-point tablet
    /// screen the keyboard covers the right edge of the panes, so slide the
    /// window beside the keyboard when there is room.
    private func positionClearOfKeyboard() {
        guard let w = window,
              let panel = NSApp.windows.first(where: { $0 is KeyboardPanel }),
              panel.isVisible else { return }
        let screen = panel.screen ?? w.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let keyboard = panel.frame
        var frame = w.frame
        frame.origin.x = visible.midX - frame.width / 2
        frame.origin.y = visible.midY - frame.height / 2
        if frame.intersects(keyboard) {
            let gap: CGFloat = 8
            if keyboard.minX - gap - frame.width >= visible.minX {
                frame.origin.x = keyboard.minX - gap - frame.width
            } else if keyboard.maxX + gap + frame.width <= visible.maxX {
                frame.origin.x = keyboard.maxX + gap
            } else if keyboard.minY - gap - frame.height >= visible.minY {
                frame.origin.y = keyboard.minY - gap - frame.height
            } else if keyboard.maxY + gap + frame.height <= visible.maxY {
                frame.origin.y = keyboard.maxY + gap
            }
        }
        frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        w.setFrame(frame, display: true)
    }
}
