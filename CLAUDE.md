# PadKeyboard — Claude Code 项目入口

> 完整的 AI 开发指南在 **[AGENTS.md](AGENTS.md)**，架构细节在 **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**，登录后键盘启用脚本在 **[scripts/osk-guard/README.md](scripts/osk-guard/README.md)**。改代码前请先读完这三份（至少先读 AGENTS.md）。

## 最短事实

- 仓库：`GJR787878/PadKeyboard`（独立项目，原 AllyKeyboard 中文改版）；当前版本 `v2.8`
- 技术栈：Swift + **AppKit（不是 SwiftUI）**；`PadKeyboardCore` 是与 AppKit 无关的 SwiftPM 包，Linux CI 可测
- 应用：`PadKeyboard.app`，Bundle ID `com.gjr787878.padkeyboard`，`LSUIElement` 菜单栏后台应用
- 默认内置布局：九宫格 T9、26键拼音、Standard、Standard Multilingual、Extended、Accessibility、符号、123
- 登录窗口不运行 PadKeyboard；登录页/锁屏用系统 Erhai 键盘，进入桌面后由 PadKeyboard 接管，`scripts/osk-guard` 的 LaunchAgent 只在 Aqua 登录会话里把 Erhai 的 AUTO 改回 MANUAL（不改 ALWAYS）

## 常用命令

```sh
# Core 单测（改 Core 必跑）
swift test --package-path PadKeyboardCore

# 应用编译
xcodebuild -project PadKeyboard/PadKeyboard.xcodeproj -scheme PadKeyboard \
  -configuration Release -derivedDataPath build build
```

## 发布流程

推送 `main` → 等 **Core tests**、**Build check** 均成功 → `git tag vX.Y && git push origin vX.Y` → 等 **Release** 成功产出 `PadKeyboard-X.Y.dmg`/`.zip` → 再交付。不要提前宣布发布成功。

## 改代码前必看的坑（详见 AGENTS.md §6）

- 新增/调整内置布局时必须同步更新 `KeyboardLayoutTests`、`AppleLayoutsTests`、`LayoutEditorTests` 的 `compact` 集、`LayoutStoreTests` 的内置名称/顺序断言
- AppKit 坐标 y 向上：`rowSpan > 1` 的跨行键必须把 `origin.y` 下移，否则覆盖上一行
- 候选条允许只有拼音 caption 没有候选（`showBalloon` / `SuggestionBarView.draw` 的 guard 不能改回只判断 items）
- 26 键拼音 `handlePinyinKey` 非字母按键默认要 `return false` 放行，不能误提交半截拼音
- `hideFromCapture` 默认 `true` 会让截屏/录屏看不到键盘层（设置 → 通用 → 「截图和录屏中隐藏」）
- 提交标题使用中文；词库 `t9_dictionary.txt` 是 GPL-3.0 数据，程序和其余代码是 MIT，保留 `THIRD-PARTY-NOTICES.md`
