//
//  AppDelegate.swift
//  PadKeyboard
//
//  Created by user945037 on 5/24/26.
//

import Cocoa
import PadKeyboardCore

@main
class AppDelegate: NSObject, NSApplicationDelegate {

    /// Held for the life of the process: the system may not throttle us (see below).
    private var activity: NSObjectProtocol?

    private var statusBar: StatusBarController!
    private var settingsWindow: SettingsWindowController?
    private var layoutEditor: LayoutEditorWindowController?
    private var launcher: LauncherWindowController?
    /// Fades the keyboard and the launcher while a film plays full screen or
    /// nobody is at the Mac.
    private let dimmer = AutoDimmer()
    /// How opaque the keyboard is when shown: faded while a film plays.
    private var keyboardAlpha: CGFloat { dimmer.isDimmed ? AutoDimmer.fadedAlpha : 1 }

    // MARK: - Show when a text field is focused (tablet-style auto keyboard)

    /// Watches the frontmost app's focused UI element (Accessibility API).
    private var focusWatcher: FocusWatcher?
    /// Re-attaches the focus watcher whenever another app comes to the front.
    private var workspaceObserver: NSObjectProtocol?
    /// Re-reads the focused element twice a second: catches dialogs whose app
    /// posts no Accessibility notification, and starts working if the permission
    /// arrives after launch. Cheap: a couple of AX reads per tick.
    private var focusPollTimer: Timer?
    /// Pending "focus left the field" hide, cancelled when a text field takes
    /// focus again in time (see `textFocusChanged`).
    private var autoHideWorkItem: DispatchWorkItem?
    /// The setting as last applied (Settings → General → "Show when a text field is focused").
    private var autoShowEnabled = false
    /// The keyboard is on screen only because a text field got focus: leaving
    /// the field may hide it again. A keyboard opened by hand is left alone.
    private var autoShownByTextFocus = false

    // App Nap off, as AllyClicker and SmartNav Lite do. The keyboard has no Dock
    // icon and is never the active application — exactly what App Nap looks for —
    // and a napping app's events and timers are slowed and coalesced: a key that
    // lands late. The defaults key is the measured mechanism, read at launch, so it
    // is written as early as AppKit lets us; the activity is the documented one and
    // covers this launch too. Latency-critical keeps timers from being coalesced;
    // idle system sleep stays allowed, so the Mac still sleeps.
    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(true, forKey: "NSAppSleepDisabled")
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "The on-screen keyboard is this user's only way to type and must not be throttled")
    }

    /// The app-support folder was renamed together with the app. Move the
    /// AllyKeyboard one into place the first time PadKeyboard starts, so custom
    /// layouts, the learned words and the phrases carry over. Does nothing when
    /// the new folder already exists or there is no old one.
    private static func migrateLegacySupportFolderIfNeeded() {
        let fm = FileManager.default
        guard let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let legacy = base.appendingPathComponent("AllyKeyboard")
        let current = base.appendingPathComponent("PadKeyboard")
        guard fm.fileExists(atPath: legacy.path), !fm.fileExists(atPath: current.path) else { return }
        try? fm.moveItem(at: legacy, to: current)
    }

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        // Enforce single instance: if another copy is already running, quit this one.
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1 {
            NSApp.terminate(nil)
            return
        }

        // 应用从 AllyKeyboard 更名为 PadKeyboard：把旧的应用支持目录搬过来，
        // 学过的词、自定义布局和短语不用重新来。
        Self.migrateLegacySupportFolderIfNeeded()

        // Run as a menu-bar accessory: no Dock icon (controls live in the menu bar / launcher).
        NSApp.setActivationPolicy(.accessory)

        // Always dark, so the semantic system colors resolve to their dark variants.
        NSApp.appearance = NSAppearance(named: .darkAqua)

        // Request Accessibility permission needed for CGEvent key simulation.
        KeySender.requestAccessibilityIfNeeded()
        // A key pressed without the permission lights up and types nothing:
        // take the user straight to the switch instead of failing silently.
        KeySender.onUntrusted = { KeySender.openAccessibilitySettings() }
        // Load the 九宫格 dictionary off the main thread so the first digit of
        // the first word does not wait for it.
        DispatchQueue.global(qos: .utility).async { _ = T9Engine.shared }
        // Let go of a modifier left held down by anyone — see the guard itself.
        KeySender.startStuckModifierGuard()

        // Menu-bar entry: left click toggles the keyboard, right click opens the menu.
        statusBar = StatusBarController(
            onToggleKeyboard: { [weak self] in self?.togglePanel() },
            onOpenSettings: { [weak self] in self?.openSettings() },
            layoutMenuItem: { [weak self] in self?.layoutMenuItem() })

        // Floating launcher shown while the keyboard is hidden; click brings it back.
        let s = SettingsStore().load()
        AppConfig.Capture.hidden = s.hideFromCapture   // before the launcher is made
        launcher = LauncherWindowController(width: CGFloat(s.launcherWidth),
                                            alpha: CGFloat(s.launcherAlpha)) { [weak self] in
            self?.showKeyboard()
        }
        dimmer.onChange = { [weak self] dimmed in self?.applyDim(dimmed) }
        dimmer.fadesDuringVideo = s.fadeDuringVideo
        dimmer.fadesWhenIdle = s.fadeWhenIdle
        dimmer.idleDelay = TimeInterval(s.idleFadeMinutes * 60)

        // Start hidden when launched at login, or when "start collapsed" is enabled.
        if LoginItem.isEnabled || s.startCollapsed {
            DispatchQueue.main.async { [weak self] in self?.hideKeyboard(animated: false) }
        }

        // Tablet-style: bring the keyboard up when a text field is focused.
        setUpAutoShow(s.autoShowOnTextFocus)
    }

    private func keyboardPanel() -> NSWindow? {
        NSApp.windows.first(where: { $0 is KeyboardPanel })
    }

    // MARK: - Show / hide animation

    /// How far below its place the keyboard starts (and ends) its slide: the
    /// display's height less the keyboard's, at the user's request 2026-11-01,
    /// after 36, 60, 120, 240 and 480 pt each read as too short.
    ///
    /// The slide goes through `setFrame(_:display:)`: an animator's
    /// `setFrameOrigin` does nothing at all — measured — so the keyboard was
    /// placed low for the slide and left there, a step lower on every show.
    private static let slideDuration: TimeInterval = 0.15
    /// Not linear: arriving, it starts fast and settles softly (ease-out quint);
    /// leaving, it gathers speed as it goes (ease-in), the way CSS slide-ins read.
    private static let showCurve = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
    private static let hideCurve = CAMediaTimingFunction(controlPoints: 0.55, 0, 1, 0.45)

    /// Where the keyboard rests while a show or hide is in flight, so that a
    /// toggle mid-way returns it to its real place, not to a point on the slide.
    private var restingOrigin: NSPoint?
    /// Bumped on every show/hide, so a hide that was overtaken by a show does
    /// not order the window out when its animation finishes.
    private var showHideGeneration = 0
    /// What the last show/hide asked for — the window's own state lags behind
    /// it while an animation runs: a keyboard fading out is still "visible".
    private var keyboardWanted: Bool?

    /// The effects are chosen in Settings → Animation; with neither, no animation.
    private var slides: Bool { keyboardViewController()?.currentShowHideSlide ?? true }
    private var fades: Bool { keyboardViewController()?.currentShowHideFade ?? true }
    private var animatesShowHide: Bool { slides || fades }

    /// The slide is motion, so Reduce Motion keeps only the fade.
    private func slideDistance(for panel: NSWindow) -> CGFloat {
        guard slides, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let screen = panel.screen ?? NSScreen.main else { return 0 }
        return max(0, screen.frame.height - panel.frame.height)
    }

    // MARK: - Back after a screenshot

    private static let captureUI = "com.apple.screencaptureui"
    private var screenshotWatch: Timer?

    /// Bring the keyboard back once the screenshot it stepped aside for is
    /// over — taken or cancelled. The system's capture screen (⌘⇧5) is its own
    /// process, which starts for each capture and quits after it (watched on
    /// the device 2026-11-09: up on each one, gone after both a shot and a
    /// cancel, a few seconds later when the corner thumbnail is on). So: wait
    /// for it to appear, then to go. If it never appears, nothing happens; if
    /// the user brought the keyboard back by hand meanwhile, nothing either.
    func restoreKeyboardAfterScreenshot() {
        screenshotWatch?.invalidate()
        let started = Date()
        var seen = false
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let running = NSWorkspace.shared.runningApplications
                .contains { $0.bundleIdentifier == Self.captureUI }
            let elapsed = Date().timeIntervalSince(started)
            if running { seen = true; return }
            // Not yet up: give it a few seconds to start; up and gone: done.
            guard seen || elapsed > 5 else { return }
            timer.invalidate()
            self.screenshotWatch = nil
            if seen, self.keyboardWanted == false { self.showKeyboard() }
        }
        RunLoop.main.add(timer, forMode: .common)
        screenshotWatch = timer
    }

    /// Any touch, click, key or scroll on our own windows — including a
    /// tablet touch, which never moves the mouse pointer — resets the idle
    /// fade and brings a faded keyboard back to full opacity.
    func noteUserActivity() {
        dimmer.noteUserActivity()
    }

    /// Show the keyboard and hide the floating launcher.
    func showKeyboard() {
        dimmer.noteUserActivity()
        launcher?.hide()
        guard let panel = keyboardPanel() else { return }
        panel.animationBehavior = .none   // ours only; the system's own nudges the frame
        showHideGeneration += 1
        keyboardWanted = true
        let origin = restingOrigin ?? panel.frame.origin
        guard animatesShowHide else {
            restingOrigin = nil
            panel.setFrameOrigin(origin)
            panel.alphaValue = keyboardAlpha
            panel.orderFront(nil)
            return
        }
        restingOrigin = origin
        if !fades { panel.alphaValue = keyboardAlpha }
        if !panel.isVisible {
            panel.alphaValue = fades ? 0 : keyboardAlpha
            panel.setFrameOrigin(NSPoint(x: origin.x, y: origin.y - slideDistance(for: panel)))
        }
        panel.orderFront(nil)
        let generation = showHideGeneration
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = Self.slideDuration
            ctx.timingFunction = Self.showCurve
            if fades { panel.animator().alphaValue = self.keyboardAlpha }
            panel.animator().setFrame(NSRect(origin: origin, size: panel.frame.size), display: true)
        }, completionHandler: { [weak self] in
            guard let self, self.showHideGeneration == generation else { return }
            self.restingOrigin = nil
            // The fade may have changed while the keyboard slid in, and
            // `applyDim` leaves a sliding keyboard alone: catch up now.
            if panel.alphaValue != self.keyboardAlpha { self.applyDim(self.dimmer.isDimmed) }
        })
    }

    /// Hide the keyboard and show the floating launcher in its place.
    func hideKeyboard(animated: Bool = true) {
        // An armed ⌘ would stay held in the system with nothing on screen to
        // show it or to let it go.
        autoShownByTextFocus = false
        keyboardViewController()?.disarmModifiers()
        // The 九宫格 moved the system to ABC so its candidates would land;
        // with the keyboard put away the user gets their own input source
        // back — the next app they click into is not ours to re-language.
        InputSourceSwitcher.restoreSwitchedInputSource()
        launcher?.show()
        guard let panel = keyboardPanel() else { return }
        panel.animationBehavior = .none
        showHideGeneration += 1
        keyboardWanted = false
        let origin = restingOrigin ?? panel.frame.origin
        guard animated, animatesShowHide, panel.isVisible else {
            panel.orderOut(nil)
            panel.setFrameOrigin(origin)
            panel.alphaValue = 1
            restingOrigin = nil
            return
        }
        restingOrigin = origin
        let generation = showHideGeneration
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = Self.slideDuration
            ctx.timingFunction = Self.hideCurve
            if fades { panel.animator().alphaValue = 0 }
            panel.animator().setFrame(NSRect(origin: NSPoint(x: origin.x, y: origin.y - slideDistance(for: panel)),
                                             size: panel.frame.size), display: true)
        }, completionHandler: { [weak self] in
            guard let self, self.showHideGeneration == generation else { return }
            // Out of sight, back to its place at full opacity, so the saved
            // frame and the next show both start from where the user left it.
            panel.orderOut(nil)
            panel.setFrameOrigin(origin)
            panel.alphaValue = 1
            self.restingOrigin = nil
        })
    }

    // MARK: - Show when a text field is focused

    /// Turn the tablet-style auto keyboard on or off (Settings → General).
    func updateAutoShowOnTextFocus(_ on: Bool) {
        setUpAutoShow(on)
    }

    private func setUpAutoShow(_ on: Bool) {
        autoShowEnabled = on
        if on {
            if focusWatcher == nil {
                let watcher = FocusWatcher()
                watcher.onFocusChange = { [weak self] info in self?.textFocusChanged(info) }
                focusWatcher = watcher
            }
            if workspaceObserver == nil {
                workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.didActivateApplicationNotification,
                    object: nil, queue: .main
                ) { [weak self] _ in
                    self?.attachFocusWatcher()
                }
            }
            attachFocusWatcher()
            if focusPollTimer == nil {
                let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                    self?.focusWatcher?.poll()
                }
                timer.tolerance = 0.15
                RunLoop.main.add(timer, forMode: .common)
                focusPollTimer = timer
            }
        } else {
            autoHideWorkItem?.cancel()
            autoHideWorkItem = nil
            focusPollTimer?.invalidate()
            focusPollTimer = nil
            focusWatcher?.detach()
            autoShownByTextFocus = false
            if let observer = workspaceObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(observer)
                workspaceObserver = nil
            }
        }
    }

    /// Point the observer at whichever app is in front now. Our own windows
    /// (Settings, the layout editor) are skipped: they are where the setting
    /// is turned on, not a text field to type into.
    private func attachFocusWatcher() {
        guard autoShowEnabled else { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            focusWatcher?.detach()
            return
        }
        focusWatcher?.attach(to: front)
    }

    private func textFocusChanged(_ info: FocusInfo) {
        guard autoShowEnabled else { return }
        if info.isTextInput {
            autoHideWorkItem?.cancel()
            autoHideWorkItem = nil
            if keyboardWanted != true {
                autoShownByTextFocus = true
                showKeyboard()
            }
        } else if autoShownByTextFocus {
            // Wait a beat before hiding: while a sheet opens or a dialog
            // swaps its content, macOS briefly reports a window or group as
            // focused. Hiding on that would take the keyboard away in the
            // middle of typing. A text field that comes back in time cancels
            // the hide.
            autoHideWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.autoShownByTextFocus else { return }
                self.autoShownByTextFocus = false
                self.hideKeyboard()
            }
            autoHideWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    @objc private func togglePanel() {
        if keyboardWanted ?? (keyboardPanel()?.isVisible == true) { hideKeyboard() } else { showKeyboard() }
    }

    /// Fade the keyboard, its word balloon and the launcher, or bring them back.
    /// A keyboard mid-way through showing or hiding is left to that animation;
    /// a show catches up when it ends.
    private func applyDim(_ dimmed: Bool) {
        let factor: CGFloat = dimmed ? AutoDimmer.fadedAlpha : 1
        launcher?.setDim(factor, duration: AutoDimmer.transition)
        keyboardViewController()?.setDim(factor, duration: AutoDimmer.transition)
        guard let panel = keyboardPanel(), panel.isVisible, restingOrigin == nil else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = AutoDimmer.transition
            panel.animator().alphaValue = factor
        }
    }

    /// Turn the full-screen video fade on or off live (called from Settings).
    func updateFadeDuringVideo(_ on: Bool) { dimmer.fadesDuringVideo = on }

    /// Turn the idle fade on or off live (called from Settings).
    func updateFadeWhenIdle(_ on: Bool) { dimmer.fadesWhenIdle = on }

    /// Apply a new inactivity delay live (called from Settings).
    func updateIdleFadeMinutes(_ minutes: Int) { dimmer.idleDelay = TimeInterval(minutes * 60) }

    /// Apply a new launcher width live (called from Settings).
    func updateLauncherWidth(_ width: Int) { launcher?.setWidth(CGFloat(width)) }

    /// Apply a new launcher opacity live (called from Settings).
    func updateLauncherOpacity(_ percent: Int) { launcher?.setOpacity(CGFloat(percent) / 100.0) }

    /// The context menu shown on right-click (keyboard body / drag bar), matching the menu bar.
    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "显示 / 隐藏键盘", action: #selector(togglePanel), keyEquivalent: "").target = self
        menu.addItem(layoutMenuItem())
        menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 PadKeyboard", action: #selector(quitApp), keyEquivalent: "").target = self
        return menu
    }

    // MARK: - Layout menu

    /// "Layout ▸", in every menu the app has: switching back to Standard must
    /// never depend on a key the current layout may not have.
    func layoutMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "布局", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        guard let vc = keyboardViewController() else { item.submenu = sub; return item }
        // 中文拼音键盘：九键拼音与 26 键拼音，和系统输入源/五笔等布局分开选。
        let chinese = NSMenuItem(title: "中文拼音键盘", action: nil, keyEquivalent: "")
        let chineseSub = NSMenu()
        for (id, title) in [(KeyboardLayout.nineKeyID, "9键拼音（九宫格）"),
                            (KeyboardLayout.pinyin26ID, "26键拼音")] {
            let entry = NSMenuItem(title: title, action: #selector(chooseChineseLayout(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = id
            entry.state = id == vc.currentChineseLayoutID ? .on : .off
            chineseSub.addItem(entry)
        }
        chinese.submenu = chineseSub
        sub.addItem(chinese)
        sub.addItem(.separator())
        for layout in vc.layoutStore.loadAll() {
            let entry = NSMenuItem(title: layout.name, action: #selector(chooseLayout(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = layout.id
            entry.state = layout.id == vc.activeLayoutID ? .on : .off
            sub.addItem(entry)
        }
        sub.addItem(.separator())
        sub.addItem(withTitle: "编辑布局…", action: #selector(openLayoutEditor), keyEquivalent: "").target = self
        sub.addItem(withTitle: "复制当前布局", action: #selector(duplicateLayout), keyEquivalent: "").target = self
        sub.addItem(.separator())
        sub.addItem(withTitle: "打开布局文件夹", action: #selector(openLayoutsFolder), keyEquivalent: "").target = self
        sub.addItem(withTitle: "重新载入布局", action: #selector(reloadLayouts), keyEquivalent: "").target = self
        if vc.activeLayoutIsEditedBuiltIn {
            sub.addItem(withTitle: "把「\(vc.activeLayoutName)」恢复为出厂布局", action: #selector(resetLayout),
                        keyEquivalent: "").target = self
        }
        item.submenu = sub
        return item
    }

    @objc private func chooseLayout(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { keyboardViewController()?.switchLayout(to: id) }
    }

    @objc private func chooseChineseLayout(_ item: NSMenuItem) {
        if let id = item.representedObject as? UUID { keyboardViewController()?.chooseChineseLayout(id) }
    }

    /// The layout editor, opened on the layout on screen. One window: asked
    /// again, it comes forward as it is.
    @objc func openLayoutEditor() {
        guard let vc = keyboardViewController() else { return }
        if let editor = layoutEditor, editor.window?.isVisible == true {
            editor.present()
            return
        }
        let editor = LayoutEditorWindowController(
            store: vc.layoutStore, open: vc.activeLayoutID,
            onSaved: { [weak vc] layout in vc?.layoutChanged(layout.id, deleted: false) },
            onDeleted: { [weak vc] id in vc?.layoutChanged(id, deleted: true) })
        layoutEditor = editor
        editor.present()
    }
    // Each changes the layouts behind the editor's back; it is told.
    @objc private func duplicateLayout() {
        keyboardViewController()?.duplicateCurrentLayout()
        layoutEditor?.layoutsChangedElsewhere()
    }
    @objc private func reloadLayouts() {
        // Files that cannot be read are set aside here and at launch only —
        // never by a save, while another file may be mid-edit by hand.
        keyboardViewController()?.layoutStore.setAsideUnreadable()
        keyboardViewController()?.reloadLayout()
        layoutEditor?.layoutsChangedElsewhere()
    }
    @objc private func resetLayout() {
        keyboardViewController()?.resetActiveLayoutToFactory()
        layoutEditor?.layoutsChangedElsewhere()
    }
    @objc private func openLayoutsFolder() {
        guard let dir = keyboardViewController()?.layoutStore.directory else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    @objc private func quitApp() { NSApp.terminate(nil) }

    /// Quitting skips the editor's own close prompt: asked here instead.
    /// Not while one of the app's dialogs is up — the keyboard works then, and
    /// its Quit would stack a second question on the first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if NSApp.modalWindow != nil { NSSound.beep(); return .terminateCancel }
        return layoutEditor?.shouldQuit() == false ? .terminateCancel : .terminateNow
    }

    // Never leave a modifier held in the system behind us, nor a word unsaved.
    func applicationWillTerminate(_ notification: Notification) {
        KeySender.holdShift(false)
        KeySender.holdModifiers([])
        settingsWindow?.applyLearnedWordsEdit()
        keyboardViewController()?.saveVocabularyNow()
    }

    // Left click on the Dock icon toggles the keyboard (show if hidden, hide if shown).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        togglePanel()
        return true
    }

    // Right click (or click-hold) on the Dock icon shows this menu.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "显示 / 隐藏键盘", action: #selector(togglePanel), keyEquivalent: "").target = self
        menu.addItem(layoutMenuItem())
        menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: "").target = self
        return menu
    }

    private func keyboardViewController() -> ViewController? {
        NSApp.windows.first(where: { $0 is KeyboardPanel })?.contentViewController as? ViewController
    }

    @objc func openSettings() {
        guard let vc = keyboardViewController() else { return }
        settingsWindow?.applyLearnedWordsEdit()   // a pending edit, before its window goes
        let win = SettingsWindowController(
            currentPercent: vc.currentSizePercent,
            currentShowSuggestions: vc.currentShowSuggestions,
            currentSavedPhrases: vc.currentSavedPhrases,
            currentLearnWords: vc.currentLearnWords,
            currentSpaceAfterSuggestion: vc.currentSpaceAfterSuggestion,
            currentLearnedWords: vc.currentLearnedWords,
            currentLauncherWidth: vc.currentLauncherWidth,
            currentLauncherOpacity: vc.currentLauncherOpacity,
            currentTopBarShow: vc.currentTopBarShow,
            currentTopBarHeight: vc.currentTopBarHeight,
            currentBottomBarShow: vc.currentBottomBarShow,
            currentBottomBarHeight: vc.currentBottomBarHeight,
            currentDragToMove: vc.currentDragToMove,
            currentDragCooldownMs: vc.currentDragCooldownMs,
            currentStartCollapsed: vc.currentStartCollapsed,
            currentAutoShowOnTextFocus: vc.currentAutoShowOnTextFocus,
            currentHideFromCapture: vc.currentHideFromCapture,
            currentFadeDuringVideo: vc.currentFadeDuringVideo,
            currentFadeWhenIdle: vc.currentFadeWhenIdle,
            currentIdleFadeMinutes: vc.currentIdleFadeMinutes,
            currentShowHideSlide: vc.currentShowHideSlide,
            currentShowHideFade: vc.currentShowHideFade,
            currentTheme: vc.currentTheme,
            currentAppPanelIcon: vc.currentAppPanelIconSize,
            currentAppPanelOpacity: vc.currentAppPanelOpacity,
            currentAppPanelHidden: vc.currentAppPanelHiddenApps,
            currentAppPanelAutoHide: vc.currentAppPanelAutoHide,
            currentAppPanelHoverZoom: vc.currentAppPanelHoverZoom,
            currentAppPanelOutlineWidth: vc.currentAppPanelOutlineWidth,
            currentAppPanelOutlineGap: vc.currentAppPanelOutlineGap,
            currentAppPanelIconSpacing: vc.currentAppPanelIconSpacing,
            currentAppPanelEdgeSpacing: vc.currentAppPanelEdgeSpacing,
            currentNineKeySymbols: vc.currentNineKeySymbols,
            currentNumberPageSymbols: vc.currentNumberPageSymbols,
            onPercentChange: { [weak vc] percent in vc?.applySizePercent(percent) },
            onShowSuggestionsChange: { [weak vc] on in vc?.applyShowSuggestions(on) },
            onSavedPhrasesChange: { [weak vc] phrases in vc?.applySavedPhrases(phrases) },
            onLearnWordsChange: { [weak vc] on in vc?.applyLearnWords(on) },
            onSpaceAfterSuggestionChange: { [weak vc] on in vc?.applySpaceAfterSuggestion(on) },
            onLearnedWordsChange: { [weak vc] added, removed in vc?.applyLearnedWordsEdit(added: added, removed: removed) },
            onLauncherWidthChange: { [weak vc] width in vc?.applyLauncherWidth(width) },
            onLauncherOpacityChange: { [weak vc] percent in vc?.applyLauncherOpacity(percent) },
            onTopBarHeightChange: { [weak vc] pt in vc?.applyTopBarHeight(pt) },
            onTopBarShowChange: { [weak vc] on in vc?.applyTopBarShow(on) },
            onBottomBarShowChange: { [weak vc] on in vc?.applyBottomBarShow(on) },
            onDragToMoveChange: { [weak vc] on in vc?.applyDragToMove(on) },
            onDragCooldownChange: { [weak vc] ms in vc?.applyDragCooldownMs(ms) },
            onBottomBarHeightChange: { [weak vc] pt in vc?.applyBottomBarHeight(pt) },
            onStartCollapsedChange: { [weak vc] on in vc?.applyStartCollapsed(on) },
            onAutoShowOnTextFocusChange: { [weak vc, weak self] on in
                vc?.applyAutoShowOnTextFocus(on)
                self?.updateAutoShowOnTextFocus(on)
            },
            onHideFromCaptureChange: { [weak vc] on in vc?.applyHideFromCapture(on) },
            onFadeDuringVideoChange: { [weak vc, weak self] on in
                vc?.applyFadeDuringVideo(on)
                self?.updateFadeDuringVideo(on)
            },
            onFadeWhenIdleChange: { [weak vc, weak self] on in
                vc?.applyFadeWhenIdle(on)
                self?.updateFadeWhenIdle(on)
            },
            onIdleFadeMinutesChange: { [weak vc, weak self] minutes in
                vc?.applyIdleFadeMinutes(minutes)
                self?.updateIdleFadeMinutes(minutes)
            },
            onShowHideSlideChange: { [weak vc] on in vc?.applyShowHideSlide(on) },
            onShowHideFadeChange: { [weak vc] on in vc?.applyShowHideFade(on) },
            onThemeChange: { [weak vc] raw in vc?.applyTheme(raw) },
            onAppPanelIconChange: { [weak vc] pt in vc?.applyAppPanelIconSize(pt) },
            onAppPanelOpacityChange: { [weak vc] percent in vc?.applyAppPanelOpacity(percent) },
            onAppPanelHiddenChange: { [weak vc] names in vc?.applyAppPanelHiddenApps(names) },
            onAppPanelAutoHideChange: { [weak vc] seconds in vc?.applyAppPanelAutoHide(seconds) },
            onAppPanelHoverZoomChange: { [weak vc] on in vc?.applyAppPanelHoverZoom(on) },
            onAppPanelOutlineWidthChange: { [weak vc] pt in vc?.applyAppPanelOutlineWidth(pt) },
            onAppPanelOutlineGapChange: { [weak vc] pt in vc?.applyAppPanelOutlineGap(pt) },
            onAppPanelIconSpacingChange: { [weak vc] pt in vc?.applyAppPanelIconSpacing(pt) },
            onAppPanelEdgeSpacingChange: { [weak vc] pt in vc?.applyAppPanelEdgeSpacing(pt) },
            onNineKeySymbolsChange: { [weak vc] symbols in vc?.applyNineKeySymbols(symbols) },
            onNumberPageSymbolsChange: { [weak vc] symbols in vc?.applyNumberPageSymbols(symbols) })
        settingsWindow = win
        win.present()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }
}


/// Menu-bar icon: left click toggles the keyboard, right/ctrl click opens the menu.
final class StatusBarController {
    private let item: NSStatusItem
    private let menu = NSMenu()
    private let onToggleKeyboard: () -> Void
    private let onOpenSettings: () -> Void
    /// Made afresh each time the menu opens: the layouts and the active one change.
    private let layoutMenuItem: () -> NSMenuItem?

    init(onToggleKeyboard: @escaping () -> Void, onOpenSettings: @escaping () -> Void,
         layoutMenuItem: @escaping () -> NSMenuItem?) {
        self.onToggleKeyboard = onToggleKeyboard
        self.onOpenSettings = onOpenSettings
        self.layoutMenuItem = layoutMenuItem
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = item.button {
            let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
            let img = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "PadKeyboard")?
                .withSymbolConfiguration(config)
            img?.isTemplate = true
            button.image = img
            // Left click toggles the keyboard; right/ctrl click opens the menu.
            button.target = self
            button.action = #selector(handleClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func handleClick() {
        let event = NSApp.currentEvent
        let rightClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if rightClick {
            menu.removeAllItems()
            menu.addItem(withTitle: "显示 / 隐藏键盘", action: #selector(toggle), keyEquivalent: "").target = self
            if let layouts = layoutMenuItem() { menu.addItem(layouts) }
            menu.addItem(withTitle: "设置…", action: #selector(openSettingsItem), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出 PadKeyboard", action: #selector(quit), keyEquivalent: "q").target = self
            item.menu = menu
            item.button?.performClick(nil)   // pops the menu at the item
            item.menu = nil                  // keep left click as an action, not a menu
        } else {
            onToggleKeyboard()
        }
    }

    @objc private func toggle() { onToggleKeyboard() }
    @objc private func openSettingsItem() { onOpenSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}
