# PadKeyboard 架构说明（给 AI 与贡献者）

本文描述 `PadKeyboard` 在 `v2.8` 时的实际代码结构、输入链路和运行机制，供 AI 助手在修改代码前建立整体模型。项目总览见 [README.md](../README.md)，AI 开发约定与命令见 [AGENTS.md](../AGENTS.md)。

## 1. 分层总览

```
┌────────────────────────────────────────────────────────────────────────────┐
│ macOS 登录窗口 / 锁屏（loginwindow）                                       │
│   └─ 系统自带 ErhaiTouchKeyboard（ALWAYS 模式），负责输入登录/锁屏密码      │
│   └─ PadKeyboard 不运行、不参与；用户级应用/LaunchAgent 不在此会话          │
├────────────────────────────────────────────────────────────────────────────┤
│ 用户登录后的 Aqua 会话（gui/<uid>）                                        │
│                                                                            │
│  ┌──────────────────────────────┐   ┌───────────────────────────────────┐  │
│  │ PadKeyboard.app（LSUIElement）│   │ scripts/osk-guard 用户 LaunchAgent│  │
│  │ AppDelegate                  │   │ LimitLoadToSessionType=Aqua       │  │
│  │  ├─ StatusBarController       │   │ 监控 notify:                      │  │
│  │  ├─ KeyboardPanel + ViewController │ user.uid.<uid>.org.erhai.osk.mode│  │
│  │  │    ├─ 按键事件 → KeySender │   │ AUTO(1) → MANUAL(0)，ALWAYS(2) 不动 │  │
│  │  │    ├─ 九宫格 T9Session     │   └───────────────────────────────────┘  │
│  │  │    ├─ 26键 PinyinSession   │                                          │
│  │  │    └─ SuggestionBarView    │                                          │
│  │  ├─ FocusWatcher（AX + 轮询） │                                          │
│  │  ├─ LauncherWindowController  │                                          │
│  │  ├─ SettingsWindowController  │                                          │
│  │  └─ LayoutEditor / AppSwitcher / AutoDimmer ...                         │
│  └──────────────┬───────────────┘                                          │
│                 │ 调用                                                      │
│  ┌──────────────▼───────────────────────────────────────────────────────┐  │
│  │ PadKeyboardCore（SwiftPM，与 AppKit 无关，Linux 可测）               │  │
│  │  T9Engine / T9Session / PinyinSession / T9UserLexicon / T9Traditional│  │
│  │  KeyboardLayout / StandardLayout / LayoutStore / LayoutEditor        │  │
│  │  Settings / SettingsStore / SuggestionSession / TextTracker / ...    │  │
│  └──────────────┬───────────────────────────────────────────────────────┘  │
│                 │ 资源                                                      │
│  Resources/t9_dictionary.txt (GPL-3.0 数据) / t9_traditional.txt           │
└────────────────────────────────────────────────────────────────────────────┘
```

## 2. 代码目录与职责

### 2.1 `PadKeyboardCore`（平台无关逻辑）

| 文件 | 职责 |
|---|---|
| `T9Engine.swift` | 读入词库文本，按数字键建索引 `byDigits`；`ranked(...)` 排序（两阶段上界剪枝）；`candidates(for:)` 数字候选；`candidates(forPinyin:limit:boost:)` 26 键字母候选；`sentences(for:)` / `sentences(forPinyin:)` 整句 DP；`pinyin(forDigits:)` 任意数字串转可读拼音串（音节 DP + 单数字字母兜底）；`shared` 从 Bundle.module 懒加载内置词库 |
| `T9Session.swift` | 九宫格输入会话：`digits`、`handle(T9Key)`、`offer()`（候选+整句+拼音 caption+繁体转换）、`pick`、`lexicon` 学习、`options` 闭包实时读设置 |
| `PinyinSession.swift` | 26 键拼音会话：`letters`、`handle(PinyinKey)`、`offer()`（整句+字母过滤候选，永远返回原字母串）、`pick`、与九宫格共用 `T9UserLexicon` |
| `T9UserLexicon.swift` | 用户词频模型 `T9UserLexicon`（按词记录分数、30 天半衰、`boosts()` 按词返回加性 boost）与 JSON 存储 `T9UserLexiconStore` |
| `T9Traditional.swift` | OpenCC 简→繁表转换（候选输出繁体、词频仍按简体记） |
| `StandardLayout.swift` | 内置布局（`standard`、`standardMultilingual`、`extended`、`accessibilityKeyboard`、`nineKey`、`pinyin26`、`symbolKey`、`numberPage`）与固定 UUID；内置布局列表 `builtIns` |
| `KeyboardLayout.swift` | 布局模型 `KeyboardLayout`/`KeySpec`/`KeyAction`/`Geometry`/`RowAlignment`、行宽计算 `placements`、布局校验 `problems`、`next(after:in:)`、编解码 |
| `LayoutStore.swift` | 从磁盘加载/保存/复制/删除/重置布局；内置布局与用户布局合并排序；不可读文件处理 |
| `LayoutEditor.swift` | 点击式布局编辑器状态机（增删改键、拖动、撤销） |
| `LayoutTransfer.swift` | `.padkeyboard-layout` 导入/导出 |
| `AppleLayouts.swift` | Standard / Extended / Accessibility Keyboard 的按键定义 |
| `ActionCatalog.swift`, `ActionKind.swift`, `KeyInput.swift`, `ShortcutText.swift`, `FnLayer.swift` | 键动作枚举、键名目录、Fn 层 F1–F12、快捷键显示文本等 |
| `Settings.swift`, `SettingsStore.swift` | 设置模型（全部字段、默认值、`Codable` 兼容旧版本）与 `UserDefaults` JSON 持久化（key `PadKeyboard.settings`） |
| `SuggestionSession.swift`, `TextTracker.swift`, `NextWords.swift`, `UserVocabulary.swift`, `DictionaryPredictionEngine.swift`, `SpellCheckerPredictionEngine`（App 层） | 英文候选、文本跟踪、下一词预测、用户词表 |
| `TranslateLink.swift`, `ReplacementPlan.swift` | 翻译链接生成、文本替换计划 |
| `Resources/t9_dictionary.txt` | 约 90 万条词库（`digits\tword\tweight\tpinyin`），来自雾凇拼音 rime-ice（GPL-3.0）与 SUBTLEX-CH（CC BY 4.0），文件本身按 GPL-3.0 提供 |
| `Resources/t9_traditional.txt` | OpenCC 简→繁表（Apache-2.0 来源） |

### 2.2 `PadKeyboard`（AppKit 应用层）

| 文件 | 职责 |
|---|---|
| `AppDelegate.swift` | 应用生命周期；单实例；旧支持目录迁移；`NSApp.setActivationPolicy(.accessory)`；请求辅助功能；后台预热 `T9Engine.shared`；状态栏/悬浮球/键盘面板；`LoginItem.isEnabled || startCollapsed` 时启动隐藏；`setUpAutoShow`；菜单栏「布局 → 中文拼音键盘」 |
| `ViewController.swift` | 核心控制器：读取设置、构建按键视图（`buildKeyboard`，含 `rowSpan` y 坐标修正）、`keyPressed` 分发、`handleNineKey` / `handlePinyinKey`、`refreshNineKeyCandidates` / `refreshPinyinCandidates`、`showBalloon` / `SuggestionBarView` 对接、中英切换、布局记忆、状态栏 `CustomStatusBar`（含「9键/26键」按钮与辅助功能提示）、`applyHideFromCapture` 等所有设置 apply 方法 |
| `SuggestionBarView.swift` | 候选条视图：横向候选、滚动、点击/拖动/触摸、方向键选择；左侧绘制拼音 caption（只有 caption 也会画） |
| `FocusWatcher.swift` | Accessibility 焦点监听：AXObserver + 0.5s `poll()` 兜底；`describe()` 沿父链（最多 6 层）判定文本框/搜索框/密码框/contenteditable |
| `InputSourceSwitcher.swift` | 读取/切换系统输入源，判断组合式 IME，选择英文布局，恢复原输入源，读取旗帜区域码/语言缩写 |
| `KeySender.swift` | CGEvent 发送字符、特殊键、修饰键组合，辅助功能权限请求，卡住修饰键守卫，`isSecretInput()` |
| `LoginItem.swift` | `SMAppService.mainApp` 的查询/注册/注销 |
| `AppConfig.swift` | 主题色、窗口层级 `Levels`、`Capture.hidden` / `Capture.sharingType` / `applyToOpenWindows()`、布局/动画常量 |
| `SettingsWindowController.swift` | 全中文设置窗口（通用、九宫格、工具栏、联想、悬浮按钮、应用切换、动画、关于等）；「截图和录屏中隐藏」「中文键盘」下拉等控件 |
| `DirectTouch.swift` | NSTouch 直接触摸识别（按键按下/抬起、拖动区、候选条滑动） |
| `LauncherWindowController.swift` | 键盘收起后的悬浮球 |
| `AutoDimmer.swift`, `FullScreenVideo.swift` | 全屏视频/空闲时变淡检测 |
| `LayoutEditorWindowController.swift`, `LayoutPreviewView.swift` | 布局编辑器 UI 与预览绘制 |
| `KeyInspector.swift`, `AppSwitcherPanel.swift`, `SpellCheckerPredictionEngine.swift`, `StatusBar` 相关 | 继承自 AllyKeyboard 的辅助功能 |

## 3. 输入事件主链路（`ViewController.keyPressed`）

1. 冷却判断：距离上次窗口拖动 `< dragCooldownMs` 的尾随点击忽略。
2. 读取 `sender.identifier`（键 ID）、翻转按键视觉。
3. **九宫格**：`if isNineKeyLayout, handleNineKey(key) { return }`。
4. **26 键拼音**：`if isPinyin26Layout, handlePinyinKey(key) { return }`。
5. `pressFnVariant(of:)`：Fn 层组合键。
6. `handleSuggestionKey(key)`：候选条方向键选择、Return 上屏（英文预测/问候/中文候选）。
7. 自动空格/修饰键处理。
8. 若键带 `literalChar`（固定字面键）→ `KeySender.sendText`；否则 `performCommand(key, sender:)`（Shift、修饰键、LangSwitch、符号/123 翻页、设置命令、布局切换等）。
9. 普通键：`KeySender.send(key, shifted:modifiers:)` + `TextTracker` 更新 + `refreshSuggestions()`。

### 3.1 九宫格链路

```
数字键 2–9 → T9Session.handle(.digit) → digits 追加
          → T9Engine.candidates(for: digits)  +  sentences(for: digits)
          → T9Session.offer()（繁体转换、去重、截断 candidateLimit，pinyin = engine.pinyin(forDigits:)）
          → refreshNineKeyCandidates()
              caption = settings.t9ShowsPinyin ? offer.pinyin : ""
              guard !candidates.isEmpty || !caption.isEmpty（否则隐藏）
              t9CandidateMode = true
              showBalloon(candidates, caption: caption)
```

- 首次数字且系统当前输入源是组合式 IME → `InputSourceSwitcher.selectEnglishLayout()`（避免系统 IME 处理后续 Unicode 上屏文本）。
- `重输`（`Command.clearComposing`）→ `resetComposingInput()`，同时清空九宫格和 26 键两套会话及候选栏。
- 选候选：`balloonSelected` 检查 `t9CandidateMode` → `insertNineKeyText` → 重新从 `offer()` 找同文本候选并 `pick` → 隐藏候选栏。

### 3.2 26 键拼音链路

```
字母 A–Z（忽略大小写）→ PinyinKey.letter → PinyinSession.letters 追加
  → PinyinSession.offer():
      letters.count >= 3 且 offersSentences → engine.sentences(forPinyin: letters)
      engine.candidates(forPinyin: letters, limit:, boost:)
      繁体转换（如有）、按文本去重、截断
      pinyin = letters（原样，包括乱码）
  → refreshPinyinCandidates()
      caption = settings.t9ShowsPinyin ? offer.pinyin : ""
      guard !candidates.isEmpty || !caption.isEmpty
      pinyinCandidateMode = true
      showBalloon(candidates, caption: caption)
```

非字母键语义（`handlePinyinKey`）：

| 键 | `PinyinKey` | 说明 |
|---|---|---|
| `Space` | `.space` | 有字母时提交首选；无字母返回 `.nothingToCommit` → 让普通路径发空格 |
| `Backspace` | `.backspace` | 有字母删最后一个字母；无字母放行普通退格 |
| `Command.clearComposing` | `.clear` | 清空组合字母 |
| `Return` | `.commitAndPass` | 有字母先提交首选，然后放行普通回车；无字母直接放行 |
| `，。？.,?` | `.commitThen(key)` | 提交首选（若空则不提交）并发送标点 |
| 方向键 | `handleSuggestionKey` | 在候选条移动/选择 |
| 其它（`123`、符号、`中英`、`Shift` 等） | 无 | **直接 `return false` 放行，不提交半截拼音** |

### 3.3 布局切换与「中/英」

- 布局固定 UUID 见 `StandardLayout.swift`；`KeyboardLayout.builtIns` 顺序固定为 `Standard, Standard Multilingual, Extended, Accessibility Keyboard, 九宫格, 26键拼音, 符号, 123`。
- 中文侧 `isChineseSideLayout = isNineKeyLayout || isPinyin26Layout || isPageLayout`。
- `中/英` / `switchToNextLayout`：
  - 中文侧 → `standardMultilingual`（26 键英文，紧凑布局），`rebuildForLayout` 内会 `InputSourceSwitcher.selectEnglishLayout()`；
  - `standardMultilingual` → `currentChineseLayoutID`（默认 `nineKeyID`；用户在 9 键/26 键间选过则记录在 `UserDefaults` key `padKeyboardChineseLayoutID`）；
  - 页面（符号/123）的 `← 返回` 用 `pageReturnLayoutID` 返回打开它的布局。
-  状态栏「9键 / 26键」按钮、菜单栏「布局 → 中文拼音键盘」、设置「九宫格」页的「中文键盘」下拉都调用 `chooseChineseLayout(_:)`，立即持久化并切换。
- `refreshForCurrentLayout()` 在切换布局/输入源通知回来时刷新界面，但 `t9CandidateMode || pinyinCandidateMode` 为真时不清候选（候选属于已输入的数字/字母）；`relabelForCurrentLayout()`、`updateLangFlag()` 对九宫格和 26 键拼音直接跳过。

## 4. 登录后才启用键盘（osk-guard）与 PadKeyboard 的协作

- PadKeyboard 自身是 `LSUIElement` 的普通用户应用，Info.plist 由 Xcode 生成时设置 `INFOPLIST_KEY_LSUIElement = YES`；它只能在用户登录后的 Aqua 会话运行。
- 开机自动启动由 `LoginItem.swift` 使用 `SMAppService.mainApp` 注册；`AppDelegate` 检测到登录项已启用时启动后调用 `hideKeyboard(animated: false)`，随后由 `FocusWatcher` 在输入框聚焦时自动弹出。
- 登录窗口/锁屏由 macOS 的 `ErhaiTouchKeyboard`（平板移植版的白色系统键盘）负责，`ALWAYS` 模式，能正常输密码。
- `scripts/osk-guard/osk-guard.c` 编译出的二进制由 `local.ally.osk-mode-guard` LaunchAgent 运行：
  - `LimitLoadToSessionType = Aqua`（只在登录后的桌面会话加载）；
  - 轮询 `user.uid.<uid>.org.erhai.osk.mode` 的 `notify(3)` 状态；
  - v1.1.0 低 2 位：`0=MANUAL`（不自动弹）、`1=AUTO`（无键盘自动弹）、`2=ALWAYS`（总是弹，登录页/锁屏）；
  - 仅当低 2 位为 `1` 时清成 `0` 并 `notify_post`；`ALWAYS(2)` 和其他 uid 完全不动；
  - 安装：`bash scripts/osk-guard/install.sh`（编译到 `~/Library/Application Support/AllyOSKGuard/osk-guard`，生成 `~/Library/LaunchAgents/local.ally.osk-mode-guard.plist`，bootstrap 到 `gui/<uid>`）；
  - 卸载：`bash scripts/osk-guard/uninstall.sh`。
- 重要边界：登录窗口属于 `loginwindow`，用户级应用和 LaunchAgent 不能进入；不要试图在 PadKeyboard 里加登录页逻辑。系统/erhai 升级可能改变通知名或模式编码，需要核对 `osk-guard.c`。

## 5. 设置与数据持久化

- `Settings`：字段众多（布局/大小/主题/淡入淡出/自动弹出/联想/词频/九宫格/截屏隐藏等）。默认值示例：`autoShowOnTextFocus = true`、`hideFromCapture = true`、`activeLayoutID = standardMultilingualID`（旧版无 `activeLayoutID` 的设置迁移到 `extendedID`）。
- `SettingsStore`：`UserDefaults.standard` key `PadKeyboard.settings`，值为 JSON `Data`。
- 应用支持目录 `~/Library/Application Support/PadKeyboard/`：
  - `t9-lexicon.json`：九宫格与 26 键拼音共享的用户词频（`T9UserLexiconStore`）
  - `vocabulary.json`、`next-words.json`：英文用户词表、下一词
  - `Layouts/*.padkeyboard-layout`：用户布局
- 旧目录迁移：`AppDelegate.migrateLegacySupportFolderIfNeeded()` 在首次启动把 `AllyKeyboard` 目录移到 `PadKeyboard`（仅当新目录不存在且旧目录存在）。

## 6. 截屏/录屏不可见原因（排查必读）

`Settings.hideFromCapture` 默认 `true`。`AppConfig.Capture`：

```swift
static var hidden = true
static var sharingType: NSWindow.SharingType { hidden ? .none : .readOnly }
static func applyToOpenWindows() {
    for window in NSApp.windows where window is NSPanel {
        window.sharingType = sharingType
    }
}
```

- `AppDelegate.applicationDidFinishLaunching` 在创建悬浮球/键盘前读设置并赋给 `AppConfig.Capture.hidden`；`ViewController.applyHideFromCapture` 在设置切换时立即更新所有已打开 `NSPanel` 的 `sharingType`。
- `sharingType = .none` 时系统 `screencapture` / 录屏不会包含键盘、候选条、悬浮球，只截到下面的应用；设置 → 通用 → 「截图和录屏中隐藏」关闭即可（`hideFromCapture = false`）。这是给用户反馈问题截图时的常见困惑点。

## 7. 测试、CI 与发布

- **Core 单测**：`swift test --package-path PadKeyboardCore`（或 `cd PadKeyboardCore && swift test`）；Linux GitHub Actions 容器可跑。测试用 `T9Engine(dictionary: 样例)` 构造小词库；改 `T9Engine`/`T9Session`/`PinyinSession`/布局/设置必须补或改测试。
- **App 编译检查**：`.github/workflows/build-check.yml` 在 push main 时跑 Core tests + `xcodebuild`（`macos-26-intel`）+ bundle 检查。
- **Release**：`.github/workflows/release.yml` 在 push tag `v*` 时执行：
  1. 从 tag 推导 `MARKETING_VERSION`；
  2. Core tests；
  3. 若配置 `SIGNING_P12_BASE64`/`SIGNING_P12_PASSWORD` secrets，导入自签名证书 `PadKeyboard Self-Signed`；
  4. `xcodebuild -project PadKeyboard/PadKeyboard.xcodeproj -scheme PadKeyboard -configuration Release ... ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build`；
  5. 打 `PadKeyboard-<version>.dmg`（含 Applications 快捷方式）与 `.zip`；
  6. 创建 GitHub Release 并上传两个资产。
- 发布耗时约 10–20 分钟；给用户交付前必须确认 `gh run list -R GJR787878/PadKeyboard` 里 Release 成功、`gh release view vX.Y --json assets` 里资产存在。
- 修改内置布局时硬编码测试点见 [AGENTS.md §6](../AGENTS.md)。

## 8. 已知设计取舍/限制

- 候选条 caption 受 `t9ShowsPinyin` 开关控制（默认 true）；关闭后不显示拼音串。
- 26 键拼音候选只做字母精确/前缀过滤，不应用 `t9FuzzyPinyin` 的模糊音变换（模糊音开关目前只对九宫格数字层生效）；但设置对象共用。
- 26 键拼音没有单独的「重输」键；可用退格逐个删字母，或通过 `Command.clearComposing`（如果布局有该键）。
- 模糊音不包含单字母组 `n/l`、`f/h`（数字层单字母替换会把无关词一起拖入，见 `T9Engine.swift` 注释）。
- `osk-guard` 依赖 erhai v1.1.0 通知编码，只面向移植版 macOS，不是通用 macOS 功能。
- `hideFromCapture` 默认开启是为了在录屏/直播中隐藏键盘，但会妨碍用户截图反馈；可在设置中关闭。
