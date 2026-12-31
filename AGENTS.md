# AGENTS.md — PadKeyboard 的 AI 开发指南

本文件面向所有 AI 编码助手（Claude Code、Codex、Cursor、Gemini CLI 等）。读完它再改代码；更细的模块说明见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)，登录后键盘启用脚本见 [scripts/osk-guard/README.md](scripts/osk-guard/README.md)。

## 1. 项目事实（先看这些）

- **仓库**：`https://github.com/GJR787878/PadKeyboard`（独立仓库，不再是 AllyKeyboard 的 fork）
- **当前版本**：`v2.8`（tag `v2.8`，main HEAD 以 `git log` 为准）
- **App**：`PadKeyboard.app`，Bundle ID `com.gjr787878.padkeyboard`，`LSUIElement=YES`（菜单栏后台应用，无 Dock 图标，不抢焦点）
- **平台**：macOS 26+ 构建 App；`PadKeyboardCore` SwiftPM 包声明 macOS 13+，CI 在 Linux 上也能跑 Core 测试
- **技术栈**：Swift、AppKit（**不要用 SwiftUI**）、CoreGraphics/Accessibility `AXUIElement`、`NSEvent`/`CGEvent`、`NSWindow`、`ServiceManagement.SMAppService`、`notify(3)`（仅 osk-guard）
- **签名/发布**：GitHub Actions，`macos-26-intel`，通用二进制 `ARCHS="arm64 x86_64"`；有 secrets 时用自签名证书 `PadKeyboard Self-Signed`，否则 ad-hoc。`MARKETING_VERSION` 由 tag 注入，`project.pbxproj` 里不是发布版本号
- **源起**：AllyKeyboard（MIT，© Oleg Tishkin）的中文改版；代码 MIT，`t9_dictionary.txt` 数据按 GPL-3.0，`t9_traditional.txt` 来自 OpenCC Apache-2.0
- **主要用户场景**：OPPO Pad 4 Pro 等刷了 macOS 的平板（`onepluspad-2pro-macos` 类环境），触屏输入中文；用户是中文用户，提交标题通常用中文

## 2. 目录地图

```
PadKeyboard/                      macOS 应用（Xcode 工程 + AppKit 源码）
  PadKeyboard/AppDelegate.swift       生命周期、单实例、登录项启动隐藏、状态栏/悬浮球、自动弹出调度
  PadKeyboard/ViewController.swift    核心 UI 控制器：布局构建、按键分发、九宫格/26键拼音/英文候选、设置应用
  PadKeyboard/SettingsWindowController.swift 全中文设置窗口（通用/九宫格/工具栏/联想/...）
  PadKeyboard/SuggestionBarView.swift 键盘上方的横向候选条（候选 + 拼音 caption，无候选也会绘制 caption）
  PadKeyboard/FocusWatcher.swift      AX 焦点监听 + 轮询兜底（自动弹出/收起）
  PadKeyboard/InputSourceSwitcher.swift 系统输入源切换（组合式 IME 时切 ABC、隐藏时还原）
  PadKeyboard/KeySender.swift         CGEvent 发键/发文本/修饰键守卫
  PadKeyboard/LoginItem.swift         SMAppService.mainApp 开机自启动
  PadKeyboard/AppConfig.swift         窗口层级、Capture.hidden/sharingType 等全局配置
  PadKeyboard/DirectTouch.swift       NSTouch 直接触摸（按键高亮、拖动、滑动）
  PadKeyboard/LauncherWindowController.swift 收起后的悬浮球
  PadKeyboard/AutoDimmer.swift / FullScreenVideo.swift 视频/空闲变淡
  PadKeyboard/LayoutEditorWindowController.swift / LayoutPreviewView.swift 布局编辑器
  PadKeyboard/KeyInspector.swift / AppSwitcherPanel.swift / SpellCheckerPredictionEngine.swift 等原 AllyKeyboard 能力
PadKeyboardCore/
  Sources/PadKeyboardCore/        与 AppKit 无关的核心逻辑（Linux CI 可测）
    T9Engine.swift                数字/字母→中文候选、pinyin(forDigits:) 音节切分、sentences、候选排序
    T9Session.swift               九宫格会话（数字串、候选、整句、模糊音、繁体、学习）
    PinyinSession.swift           26 键拼音会话（字母串、候选、整句、上屏、学习、标点）
    T9UserLexicon.swift           用户词频（t9-lexicon.json，按词 boost）
    T9Traditional.swift           简→繁转换
    StandardLayout.swift          内置布局定义与固定 UUID（含 nineKey、pinyin26、symbolKey、numberPage）
    KeyboardLayout.swift / LayoutStore.swift / LayoutEditor.swift / LayoutTransfer.swift 布局模型/存取/编辑/导入导出
    AppleLayouts.swift            Standard/Extended/Accessibility 等基础布局
    Settings.swift / SettingsStore.swift 设置模型与 UserDefaults JSON 持久化
    SuggestionSession.swift / TextTracker.swift / NextWords.swift / UserVocabulary.swift / DictionaryPredictionEngine.swift 英文联想与词频
    ActionCatalog.swift / ActionKind.swift / KeyInput.swift / ShortcutText.swift / FnLayer.swift / TranslateLink.swift / ReplacementPlan.swift 其它核心
  Sources/PadKeyboardCore/Resources/t9_dictionary.txt  约 90 万条词库（38.9MB，GPL-3.0）
  Sources/PadKeyboardCore/Resources/t9_traditional.txt 简繁表
  Tests/PadKeyboardCoreTests/      XCTest（新增/改 Core 逻辑必须补或更新测试）
scripts/osk-guard/               登录后才生效的 Erhai 键盘模式守卫（C 源码 + plist 模板 + install/uninstall.sh + README）
tools/                           build_t9_dictionary.py、make-icon.py、AppIcon.svg、build-install.sh、setup-signing.sh、key-monitor.swift
docs/                            INSTALL.md、ARCHITECTURE.md、LAYOUTS.md、layouts-plan.md、images/
.github/workflows/               core-tests.yml、build-check.yml、release.yml
README.md                        当前项目主页（中文，v2.8）
README.zh-CN.md                  逐版本改动历史存档
CLAUDE.md                        Claude 入口（指向本文件）
```

## 3. 构建、测试、发布命令

```sh
# Core 单测（仓库根目录；macOS 有 swift 或 CI 容器都可以）
swift test --package-path PadKeyboardCore
# 等价于 CI 里的：cd PadKeyboardCore && swift test

# 应用编译（需要 Xcode；CI 用 macos-26-intel）
xcodebuild -project PadKeyboard/PadKeyboard.xcodeproj -scheme PadKeyboard \
  -configuration Release -derivedDataPath build build

# 本地带签名脚本（视需要）：PadKeyboard/build-signed.sh、tools/build-install.sh
```

**发布流程（必须遵守）：**

1. 改动先在 `main` 推送，等 **Core tests** 和 **Build check** 两个 workflow 都成功（`gh run list -R GJR787878/PadKeyboard`、`gh run watch <id> -R GJR787878/PadKeyboard --exit-status`）。
2. 打 tag：`git tag vX.Y && git push origin vX.Y`，触发 **Release**，一般 10–20 分钟。
3. 等 Release workflow 成功（`gh release view vX.Y -R GJR787878/PadKeyboard --json assets` 确认 `PadKeyboard-X.Y.dmg` 和 `.zip` 存在）。
4. 再给用户交付/安装，不要提前说已发布。

Workflow 细节：
- `.github/workflows/core-tests.yml`：push/PR 跑 `swift test`（Linux 容器）。
- `.github/workflows/build-check.yml`：push `main` 跑 Core tests + `xcodebuild` 编译 + bundle 检查。
- `.github/workflows/release.yml`：tag `v*` 时推导版本 → 测试 → 导入自签名证书（如配置）→ xcodebuild 通用二进制 → 打 dmg/zip → 创建 GitHub Release。
- 不要手改 `project.pbxproj` 的 `MARKETING_VERSION` 当作发布版本；本地 `Info.plist` 由 `GENERATE_INFOPLIST_FILE=YES` 生成。

## 4. 关键架构与输入链路

### 4.1 App 启动与窗口

- `AppDelegate.applicationWillFinishLaunching` 写 `NSAppSleepDisabled` 并用 `beginActivity` 防 App Nap。
- `applicationDidFinishLaunching`：单实例 → 迁移旧 `AllyKeyboard` 应用支持目录到 `PadKeyboard` → `NSApp.setActivationPolicy(.accessory)` → 请求辅助功能 → 后台预热 `T9Engine.shared` → 创建状态栏/悬浮球 → 读 `SettingsStore().load()` → 若 `LoginItem.isEnabled || startCollapsed` 则启动后隐藏 → `setUpAutoShow`。
- 窗口层级在 `AppConfig.Levels`（键盘是 assistiveTechHighWindow）；`AppConfig.Capture.hidden` 控制 `NSWindow.sharingType`：`true → .none`（截屏看不到），`false → .readOnly`。
- `SettingsStore` 把 JSON 存在 `UserDefaults.standard` 的 key **`PadKeyboard.settings`**（bundle id `com.gjr787878.padkeyboard`）。

### 4.2 布局系统

- 内置布局固定 UUID（`StandardLayout.swift`）：
  - `standardID`、`extendedID`、`standardMultilingualID`、`accessibilityKeyboardID`
  - `nineKeyID = 00000000-0000-0000-0000-000000009A9E`（九宫格，5 列：左标点列 + 中间 2–9 三列 + 右列 ⌫/重输/跨两行「搜索」+ 底行 符号/123/空格/中英）
  - `pinyin26ID = 00000000-0000-0000-0000-000000026026`（26键拼音，紧凑 QWERTY，与 standardMultilingual 同尺寸）
  - `symbolKeyID`、`numberPageID`
- `KeyboardLayout.builtIns` 顺序：`standard, standardMultilingual, extended, accessibilityKeyboard, nineKey, pinyin26, symbolKey, numberPage`。**新增/删除内置布局要同步改测试里的硬编码列表**（见 §6）。
- 自定义布局存 `~/Library/Application Support/PadKeyboard/Layouts/*.padkeyboard-layout`；`LayoutStore` 加载时 built-ins 在前，用户布局按名称排序；无键/缺键布局会被拒绝或 fallback。
- 坐标坑（曾导致「重输」消失）：AppKit 坐标 y 向上，`key.rowSpan > 1` 时不仅加高度，还要 `origin.y -= extra`，否则跨行键会向上覆盖上一行（commit `1cf4a42`）。

### 4.3 九宫格（T9）输入

- `ViewController.keyPressed` 先处理 `if isNineKeyLayout, handleNineKey(key)`。
- `handleNineKey`：数字键→`T9Session.handle(.digit)`；空格/标点/退格/清空等由 `T9Key` 处理；首次输入数字且系统当前是组合式 IME 时 `InputSourceSwitcher.selectEnglishLayout()`（防止系统 IME 吞掉后续上屏文本）。
- `T9Session.options` 每次读取 `Settings`：`t9CandidateLimit`、`t9OffersSentences`、`t9FuzzyPinyin`、`t9Traditional`、`t9LearnsWords && learnWords`。
- 候选：`T9Engine` 用数字键索引 `byDigits`；排序用两阶段上界剪枝（`keyExpansionLimit`/`perKeyLimit`），整句由 `sentences(for:)` DP 切分，尾词可前缀匹配。
- **拼音串 caption**：`T9Engine.pinyin(forDigits:)` 对任意非空 2–9 数字串：整词命中直接返回其拼音；否则用单字音节表做 DP（长音节优先、权重打破同码拼写平局），切不出的数字用 `2→a 3→d 4→g 5→j 6→m 7→p 8→t 9→w` 兜底；非法字符返回 `nil`。
- 候选栏显示条件：`!offer.candidates.isEmpty || !caption.isEmpty`；`showBalloon` 与 `SuggestionBarView.draw` 都允许「只有 caption、没有候选」。
- 模糊音只有多字母组（`T9FuzzyPinyin.standard` 8 组），故意不含 `n/l`、`f/h`（单字母组会在数字层误伤太多词）。
- 用户词频存 `~/Library/Application Support/PadKeyboard/t9-lexicon.json`，`T9UserLexicon.boosts()` 按词给加性 boost（半衰 30 天）。

### 4.4 26 键拼音输入（v2.8）

- 内置布局 `pinyin26` 键面是字母 `Q..M`，底行 `123, ，, ., ,, ?, 空格, 中英, 搜索`（与 `standardMultilingual` 同结构，由 `compactQwerty(id:name:)` 共用生成）。
- `ViewController.keyPressed`：`if isPinyin26Layout, handlePinyinKey(key) { return }`（在 `performCommand`/英文联想之前）。
- `handlePinyinKey`：
  - 单字母（忽略大小写）→ `PinyinKey.letter`；
  - `Space`→`.space`；`Backspace`→`.backspace`；`Command.clearComposing`→`.clear`；`Return`→`.commitAndPass`；`，。？.,?`→`.commitThen(key)`；
  - 其他键（`123`/符号/`中英`/`Shift` 等）若正在组合先试 `handleSuggestionKey(key)`（方向键），否则**直接返回 false 放行，绝不误提交半截拼音**。
- `PinyinSession`：
  - `offer()`：`letters` 非空时，若 `offersSentences && letters.count >= 3` 先取 `engine.sentences(forPinyin:letters)`，再取 `engine.candidates(forPinyin:letters)`；`pinyin`/`letters` 永远返回原始字母串（乱打也显示）；繁体转换用 `T9Traditional`。
  - `T9Engine.candidates(forPinyin:)`：先把字母转九宫格数字 `digits(forPinyin:)` 取宽候选（`keyExpansion:128, perKeyEntries:24`），再按词条拼音去空格后与输入做**精确匹配在前、前缀匹配在后**过滤。
  - 空格/Return 提交首选；无候选时空格清空字母；标点提交首选后发送标点；`pick` 与九宫格共用同一个 `t9-lexicon.json` 学习。
- 中文侧与英文侧切换：`isChineseSideLayout = isNineKeyLayout || isPinyin26Layout || isPageLayout`。`中/英` 在中文侧 → `standardMultilingual` 并 `selectEnglishLayout()`；在英文侧 → 回到 `currentChineseLayoutID`（`UserDefaults` key `padKeyboardChineseLayoutID`，只接受 `nineKeyID`/`pinyin26ID`）。
- 状态栏 `CustomStatusBar` 有「9键 / 26键」按钮；菜单栏 `AppDelegate.layoutMenuItem()` 有「布局 → 中文拼音键盘」子菜单；设置窗口「九宫格」页有「中文键盘」下拉框（`chooseChineseLayout(_:)`）。
- `refreshSuggestions`/`relabelForCurrentLayout`/`updateLangFlag` 都要跳过 26 键拼音与九宫格；`refreshForCurrentLayout` 在 `t9CandidateMode || pinyinCandidateMode` 时不能清候选。

### 4.5 登录会话与「进入系统才启用键盘」

- PadKeyboard 是 `LSUIElement` 用户会话应用，**不会也不能**在登录窗口/锁屏运行；`LoginItem.swift` 用 `SMAppService.mainApp` 注册登录项，启动时若登录项启用或 `startCollapsed` 则隐藏。
- 平板 macOS 移植版（erhai v1.1.0）自带白色 `ErhaiTouchKeyboard` 在登录页/锁屏靠 `ALWAYS` 模式工作；进入桌面后它会因 `AUTO` 模式自动弹出。`scripts/osk-guard/` 提供用户级 LaunchAgent：
  - Label `local.ally.osk-mode-guard`，安装路径 `~/Library/LaunchAgents/`，程序 `~/Library/Application Support/AllyOSKGuard/osk-guard`（历史目录名保留）；
  - plist `LimitLoadToSessionType=Aqua`，只在登录后的图形会话运行；
  - 监控 notify 状态 `user.uid.<uid>.org.erhai.osk.mode`，v1.1.0 低 2 位：`0=MANUAL,1=AUTO,2=ALWAYS`；只在 `(state & 3)==1` 时改为 `0` 并 `notify_post`，**不动 ALWAYS(2)**；
  - 安装 `bash scripts/osk-guard/install.sh`，卸载 `bash scripts/osk-guard/uninstall.sh`；细节见 `scripts/osk-guard/README.md`。
- 不要为了「登录页能不能弹键盘」去改 PadKeyboard 的启动/窗口逻辑；登录窗口归系统 `loginwindow`，由系统键盘负责。

### 4.6 自动弹出、输入源、截屏隐藏

- **自动弹出**：`FocusWatcher` 用 `AXObserver` 监听前台 App 的聚焦元素变化（通知 `kAXFocusedUIElementChanged` 等 + 0.18s 复查），并每 0.5s `poll()` 兜底；`describe` 沿父链最多 6 层识别 `AXTextField`/`AXTextArea`/`AXComboBox`/`AXSearchField`/`AXSecureTextField`/可写且有选区的 contenteditable；离开焦点延迟 0.35s 收起。需要辅助功能权限（`AXIsProcessTrusted`）。
- **输入源**：`InputSourceSwitcher` 在组合式 IME（拼音/五笔/日文/韩文）激活时停用英文单词预测/自动空格；九宫格首个数字切 ABC；键盘隐藏时 `restoreSwitchedInputSource()` 还原用户原输入源。
- **截屏隐藏**：`Settings.hideFromCapture` 默认 `true`。值为 true 时 `AppConfig.Capture.hidden = true`，所有 `NSPanel` 的 `sharingType = .none`，macOS `screencapture`/录屏看不到键盘、候选条、悬浮球；设置 → 通用 → 「截图和录屏中隐藏」可关（`applyHideFromCapture` 即时生效并持久化）。排查视觉 Bug 时先确认这个开关，不要误以为是渲染问题。
- **启动迁移**：`AppDelegate.migrateLegacySupportFolderIfNeeded()` 首次启动把 `~/Library/Application Support/AllyKeyboard` 迁到 `~/Library/Application Support/PadKeyboard`。

## 5. 数据与持久化路径

| 内容 | 位置 |
|---|---|
| 应用设置 JSON | `UserDefaults` key `PadKeyboard.settings`（bundle `com.gjr787878.padkeyboard`）；可用 `defaults export com.gjr787878.padkeyboard -` + `plistlib` 解码查看 |
| 当前选中的中文键盘 | `UserDefaults` key `padKeyboardChineseLayoutID`（UUID 字符串） |
| 九宫格/26 键拼音共享用户词频 | `~/Library/Application Support/PadKeyboard/t9-lexicon.json` |
| 英文用户词表 / 下一词 | `~/Library/Application Support/PadKeyboard/vocabulary.json`、`next-words.json` |
| 自定义布局 | `~/Library/Application Support/PadKeyboard/Layouts/*.padkeyboard-layout` |
| T9 主词库（GPL-3.0 数据） | `PadKeyboardCore/Sources/PadKeyboardCore/Resources/t9_dictionary.txt`（~90 万条 / 38.9MB） |
| T9 简繁表 | `.../Resources/t9_traditional.txt` |
| osk-guard 程序/plist | `~/Library/Application Support/AllyOSKGuard/osk-guard`、`~/Library/LaunchAgents/local.ally.osk-mode-guard.plist` |

## 6. 修改代码时的硬约束与常见坑

1. **测试里的内置布局列表是硬编码的**：`KeyboardLayout.builtIns` 加/删/改顺序时，同步更新：
   - `PadKeyboardCore/Tests/PadKeyboardCoreTests/AppleLayoutsTests.swift`（名称数组）
   - `KeyboardLayoutTests.swift`（ID 数组、名称数组、`Set(...).count`）
   - `LayoutEditorTests.swift` 的 `compact` 集合（如果新布局是紧凑 geometry）
   - `LayoutStoreTests.swift` 的名称数组与 `testNextLayoutWrapsRound`
   - 跑完整 `swift test --package-path PadKeyboardCore` 再推。
2. **Core 里不要 import AppKit**：`PadKeyboardCore` 必须能在 Linux SwiftPM 跑；AppKit 只放 `PadKeyboard/PadKeyboard/`。
3. **新文件加入 App target 需要改 `PadKeyboard/PadKeyboard.xcodeproj/project.pbxproj`**（Core 走 SwiftPM 自动发现）。优先改现有文件或只新增 Core 文件，减少 pbxproj 手工合并风险。
4. **AppKit 坐标**：跨行键 (`rowSpan > 1`) 记得同时下移 `origin.y`（见 `ViewController.buildKeyboard()` / commit `1cf4a42`）。
5. **候选条只有 caption 时**：修改 `showBalloon`/`SuggestionBarView` 时保持 `guard (!items.isEmpty || !caption.isEmpty)` 和 `draw` 的 `guard !titles.isEmpty || !caption.isEmpty`，否则乱码拼音串又会不显示。
6. **26 键拼音的非字母键**：`handlePinyinKey` 默认分支必须 `return false` 放行，不要落成 `.commitAndPass`，否则点 123/符号/中英/Shift 会把半截拼音提交上屏。
7. **输入源通知**：`refreshForCurrentLayout()` 里 `if !t9CandidateMode && !pinyinCandidateMode { hideSuggestions() }`；`relabelForCurrentLayout`/`updateLangFlag` 跳过九宫格/26 键拼音/页面布局。
8. **截屏隐藏排查**：如果 `screencapture` 截不到键盘层，先查 `PadKeyboard.settings` 的 `hideFromCapture` 是否为 `true`（默认就是 true）；实测时临时改 false 并重启 App，测完按原值恢复。
9. **osk-guard 不要动 `ALWAYS(2)`**，也不要把它做成 LaunchDaemon 或放到登录前；它必须是用户级 `Aqua` LaunchAgent。系统升级/erhai 版本变化可能改通知编码，需重新核对。
10. **词库许可**：`t9_dictionary.txt` 是 GPL-3.0 数据，不要 relocate/合并进 MIT 代码文件头；`THIRD-PARTY-NOTICES.md` 必须保留并随发布包分发；改词库用 `tools/build_t9_dictionary.py`。
11. **提交与交流**：提交标题用中文（历史如此），改动说明写清原因/影响；不要提交 `.build/`、`build/`、用户数据文件或未验证的 Release 声明。
12. **发布前必须双 CI 绿**：main 的 Core tests + Build check 成功后，再打 tag 等 Release 成功。写 Core 测试时注意测试样例词典无某个单字词时，整句 DP 不一定能切出前缀路径（写测试前先理解 `T9Engine.sentences` 的整词/单字约束）。

## 7. 常见任务清单

- **改九宫格/26 键候选行为**：改 `T9Engine.swift` / `T9Session.swift` / `PinyinSession.swift` 与对应 `*Tests.swift` → `swift test` → 推 main 等 CI。
- **加/改内置布局**：改 `StandardLayout.swift` → 更新 §6.1 所有测试 → 视情况补 `LayoutPreview`/文档。
- **改设置项**：`Settings.swift`（属性、默认值、Codable `decodeIfPresent` 兼容旧设置）→ `SettingsStore` 无需改（JSON blob）→ `SettingsWindowController` 增加控件与回调 → `ViewController.apply…` 持久化 + 即时应用。
- **改登录后启用机制**：先读 `scripts/osk-guard/README.md` 与 `docs/ARCHITECTURE.md` 的登录章节；只改 `scripts/osk-guard/`，不要改 PadKeyboard 登录窗口逻辑。
- **改主页/文档**：主页是 `README.md`；本文件 `AGENTS.md`；架构细节 `docs/ARCHITECTURE.md`；逐版本历史 `README.zh-CN.md`；安装步骤 `docs/INSTALL.md`。
