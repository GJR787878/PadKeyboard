<p align="center">
  <img src="docs/images/hero.png" alt="PadKeyboard：面向平板 macOS 的悬浮窗原生输入法 —— 九宫格 T9 逐级选拼音、26 键全键盘拼音、英文双击 Shift 大写、123 数字页跨两行大换行、整个悬浮窗等比例缩放" width="100%">
</p>

<h1 align="center">PadKeyboard</h1>

<p align="center">
  面向平板运行 macOS 的原生<b>悬浮窗输入法</b>：<b>九宫格 T9</b>、<b>26 键全键盘拼音</b>、<b>英文与数字键盘</b>，整个悬浮窗等比例缩放，为触屏和鼠标而设计。
</p>

<p align="center">
  <a href="https://github.com/GJR787878/PadKeyboard/releases/latest"><img src="https://img.shields.io/github/v/release/GJR787878/PadKeyboard?style=flat-square&label=release" alt="Latest Release"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2026%2B-lightgrey?style=flat-square" alt="Platform">
  <img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="License">
</p>

> **当前版本：v1.2.7** — 从 [Releases](https://github.com/GJR787878/PadKeyboard/releases/latest) 下载 `PadKeyboard-<版本>.dmg` 或 `.zip`。

> **English:** PadKeyboard is a native AppKit **floating-window** on-screen keyboard for tablets running macOS: a 9-key T9 Chinese IME with step-by-step syllable picking, a 26-key pinyin layout sharing the same lexicon, English and numeric keyboards, and a **whole-window proportional resize** — toolbar icons, gaps, corners, candidates and drag bar all scale together with the keys. Holding Backspace turns it red («上滑清空») and sliding up clears the focused text field in one go. Documentation is primarily in Chinese; AI coding agents should start with [AGENTS.md](AGENTS.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

本项目最初是 [AllyKeyboard](https://github.com/umkasanki/ally-keyboard)（MIT，© Oleg Tishkin）的中文改版，现已独立为 **PadKeyboard**，保留原项目版权、许可与致谢，见 [LICENSE](LICENSE) 与 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

> **给其他 AI / 新贡献者：** 只看这个 README 就能了解项目；要改代码请先读 [AGENTS.md](AGENTS.md)（面向 AI 的开发约定、命令、坑点）和 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)（模块与数据流详解）。

## 一块悬浮窗，可大可小

PadKeyboard 不是贴着屏幕底部的一条键盘，而是一个**独立的悬浮窗**：

- **永远浮在最上层，不抢焦点**：非激活面板（NSPanel）悬浮在所有窗口之上，全屏应用也不例外；点键不会把输入焦点从当前 App 抢走，原输入框里的光标照常闪烁。
- **整窗等比例缩放（50%–250%）**：拖住键盘四角外侧的热区就能缩放。缩的不只是下面的按键——**顶栏图标、图标间距、圆角、候选栏、底栏三点全部跟着键盘一起等比缩放**，调大调小都保持协调，不会出现「键盘小了、图标和间距还那么大」。也可以在「设置 → 通用 → 键盘大小」里按百分比精确调整。
- **随手拖动、一键收起**：按住顶栏空白处或底栏三点即可拖动整个悬浮窗；右上角 ⌄ 一键收起成一颗小悬浮球（launcher），点一下悬浮球原样恢复，位置不变。
- **点到输入框自动弹出**：基于 Accessibility API + 0.5 秒轮询兜底，点到输入框自动浮出，离开后延迟收起（可在设置里关闭）。
- **深色 / 浅色 / 跟随系统**：两套完整主题，深浅都好看。

<table align="center">
  <tr>
    <td align="center" width="100%">
      <img src="docs/images/feature-zoom.png" width="820" alt="整个悬浮窗等比例缩放：90% 与 160% 对比">
      <br><b>整个悬浮窗等比例缩放：90% ↔ 160%</b>
      <br><sub>顶栏图标、图标间距、圆角、底栏三点、候选字号全部跟着键盘一起缩放</sub>
    </td>
  </tr>
</table>

## 核心特色

- **九宫格 T9 · 逐级选拼音**：2–9 打拼音，候选栏实时给出词库里的真实词和短语；词库约 90 万条（雾凇拼音 rime-ice + SUBTLEX-CH 词频），支持用户词频学习、8 组模糊音、繁体输出和 6–48 个候选可调。正在输入时左侧一列给出**下一音节的读音候选**（如 `64` 给出 `ni` / `mi`），点一下「钉住」这个音节再继续打，候选只保留匹配的词；也可以按「分词」键手动切分音节——`64` → 分词 → `426`，候选栏显示 `ni'hao` 与「你好」。
- **两行候选栏**：拼音单独占顶栏左上角极小的一行，下面是整行候选词——候选行里不再混着拼音，横滑一屏看更多候选。
- **顶栏图标长按拖动排序**：长按顶栏任一工具图标约 0.55 秒，所有图标开始抖动，即可拖到想要的位置；点一下键盘输入区的按键即结束并保存排序。以后新增的工具同样自动加入这套排序。
- **长按删除键 · 上滑清空**：按住删除键约 0.45 秒，键变红提示「上滑清空」，此时向上滑（左右 45° 内都算）即可一键清空当前输入框的全部文字；按住不滑直接松手仍只是一次普通退格。
- **26 键全键盘拼音**：在 QWERTY 上直接打拼音字母，复用同一套约 90 万条词库与用户词频；顶栏键盘图标可在「九宫格拼音」与「全键盘拼音」之间随时切换，切换时窗口大小和位置不变。
- **英文键盘：默认小写 + 双击 Shift 大写锁定**：切到英文默认小写；双击 Shift 锁定大写，Shift 键变为**绿色常亮**；再双击或切到中文后再切回来，恢复默认小写。
- **手机式顶栏与候选栏**：设置、键盘切换、表情、应用切换、剪贴板、收起键盘全部图标化并统一圆角外框；开始打字时工具图标让位给候选栏，候选栏嵌入顶栏、圆角与主窗口对齐。
- **123 数字页**：取消表情键，把原来位置与换行键合并为**跨两行的大换行键**；数字、符号、空格和删除键更好按。表情入口仍在顶栏图标里。
- **工具面板**：顶栏的键盘、表情、剪贴板图标打开的面板占满整个键盘区域——键盘选择、表情点按上屏、剪贴板历史 + 常用语（单条删除与清空）。
- **为触屏与鼠标优化**：直接触摸（NSTouch）支持按键高亮、拖动键盘、滑动候选栏；鼠标点击、悬停、滚轮同样可用；四角外侧热区可等比缩放键盘（50%–250%）。
- **自动弹出与不抢焦点**：点到输入框自动弹出（Accessibility API + 0.5 秒轮询兜底），离开后延迟收起；作为 `LSUIElement` 悬浮应用，不打断当前 App 的输入焦点。
- **登录会话安全**：PadKeyboard 不进入登录窗口；登录页与锁屏用系统键盘输入密码，进入桌面后才启动。配套 `scripts/osk-guard` 可压制平板 macOS 移植版桌面上自动弹出的白色 Erhai 键盘。

## 界面预览

<table align="center">
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/feature-nine-pick.png" width="440" alt="九宫格逐级选拼音：输入 64 左列给出读音 ni / mi">
      <br><b>九宫格 T9 · 逐级选拼音</b>
      <br><sub>输入 64 左列给出读音 ni / mi；候选栏左上角极小的一行是拼音，下方整行给候选</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/feature-nine.png" width="440" alt="九宫格 T9 分词输入：ni'hao 你好">
      <br><b>九宫格 T9 · 分词输入</b>
      <br><sub>64 → 点「分词」→ 再打 426 → ni'hao / 你好</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/feature-pinyin26.png" width="440" alt="26 键全键盘拼音">
      <br><b>26 键全键盘拼音</b>
      <br><sub>与九宫格共用约 90 万条词库、模糊音、繁体与用户词频</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/feature-english.png" width="440" alt="英文键盘双击 Shift 大写锁定，Shift 绿色常亮">
      <br><b>英文键盘 · 双击 Shift 大写锁定</b>
      <br><sub>默认小写；双击 Shift 后全大写且 Shift 绿色常亮</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/feature-number.png" width="440" alt="123 数字页跨两行大换行键">
      <br><b>123 数字页 · 跨两行大换行</b>
      <br><sub>取消表情键，与换行键合并成更大的跨两行「换行」；表情入口仍在顶栏</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/feature-keyboard-panel.png" width="440" alt="键盘选择面板：九宫格拼音 / 全键盘拼音">
      <br><b>键盘选择面板</b>
      <br><sub>顶栏键盘图标切换「九宫格拼音 / 全键盘拼音」，切换时窗口大小和位置不变</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/feature-clipboard.png" width="440" alt="剪贴板面板">
      <br><b>剪贴板面板</b>
      <br><sub>剪贴板历史 + 常用语，单条删除与清空</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/feature-emoji.png" width="440" alt="表情面板">
      <br><b>表情面板</b>
      <br><sub>点按直接上屏；顶栏笑脸图标打开</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/feature-light-nine.png" width="440" alt="浅色主题九宫格">
      <br><b>浅色主题</b>
      <br><sub>深色 / 浅色 / 跟随系统，整套界面完整适配</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/settings-general.png" width="440" alt="设置 · 通用">
      <br><b>设置 · 通用</b>
      <br><sub>键盘大小（整窗缩放百分比）、主题、自动弹出、闲置淡出等</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/feature-clear-dark.png" width="440" alt="深色主题：长按删除键变红显示「上滑清空」">
      <br><b>长按删除键 · 上滑清空（深色）</b>
      <br><sub>按住删除键约 0.45 秒变红提示「上滑清空」，向上滑一下清空输入框</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/feature-clear-light.png" width="440" alt="浅色主题：长按删除键变红显示「上滑清空」">
      <br><b>长按删除键 · 上滑清空（浅色）</b>
      <br><sub>深色 / 浅色主题同一手势，左右 45° 内的上滑都能触发</sub>
    </td>
  </tr>
</table>

## 主要功能

### 悬浮窗与缩放

- **悬浮窗**：键盘本体是一个不抢焦点的悬浮窗（非激活面板），浮在所有窗口之上；四角外侧热区拖动等比缩放（50%–250%），按住顶栏空白或底栏三点拖动位置；收起后是一颗小悬浮球，点一下回来。
- **整窗等比例缩放**：顶栏高度、顶栏图标（尺寸、间距、圆角）、候选栏字号、底栏三点、按键与圆角全部按缩放比例一起变化（`设置 → 通用 → 键盘大小`，50%–250%，100% 基准）。
- **顶栏高度 / 底栏高度可调**：设置 → 工具栏 里可以调顶栏高度（20–60 点）与底栏高度（20–40 点），默认 44 / 28。
- **顶栏工具图标排序**：长按任一图标 0.55 秒进入抖动模式，拖动调整顺序；点键盘输入区的按键退出并保存（`toolOrder` 存进设置，新工具自动补齐）。

### 中文输入

- **九宫格拼音（T9）**：2–9 打拼音，候选栏实时给出词库里的真实单字、整词和短语（按词频排序）；空格上屏首选、点候选上屏；`重输` 清空当前拼音与候选；「中/英」切换英文后再切回来会回到上次选中的中文键盘。
- **逐级选拼音**：正在输入时，左侧一列给出下一音节的读音候选（按常用度排序，如 `64` → `ni` / `mi`），点选即钉住该音节，候选只保留读音前缀匹配的词；全部音节都定下来后左列自动恢复成符号。
- **分词键**：九宫格输入后左上角变为「分词」，点按切分当前拼音音节，再继续输入下一个音节；分词后的拼音串显示在候选栏左上角的小字里。
- **26 键拼音**：直接打字母，候选按实际字母过滤；空格上屏首选、点候选上屏、退格删字母；123/符号/中英键不会误把半截拼音上屏。
- **拼音串始终显示**：九宫格对任意 2–9 数字串做音节切分，切不出的数字用字母兜底；26 键拼音显示原始字母串；即使没有候选也保留拼音串。
- **两行候选栏**：左上角极小的一行放拼音，整行下面放候选词，互不混排；横向滑动/触摸滑动/滚轮横滚，方向键 ← → 选择候选、回车上屏。
- **切换中文键盘**：顶栏键盘图标（选择「九宫格拼音」或「全键盘拼音」）、菜单栏「布局 → 中文拼音键盘」、设置「拼音输入」页的「中文键盘」下拉框均可切换；顶栏图标也实时显示当前布局。
- **词库与选项**：约 90 万条词库、用户词频学习、8 组模糊音、繁体输出、6–48 个候选可调；模糊音等拼音选项修改后即时刷新。

### 英文与数字键盘

- **英文 QWERTY**：默认小写；单击 Shift 临时切换大小写，**双击 Shift 锁定大写**，Shift 键绿色常亮；切换布局、在中英文之间往返后自动恢复默认小写。
- **123 数字页**：左侧 `@ % -` 快捷符号，3×3 数字键，右侧删除/空格/按钮，底部符号/返回/0/`.`；跨两行的**大换行键**取代原表情键。表情面板仍可通过顶栏笑脸图标打开。
- **符号页**：包含全部符号与中文标点；九宫格与数字页左侧符号列可分别自定义顺序，并支持上下滑动/悬停滚动选择。

### 外观与交互

- **全图标顶栏**：设置、键盘、表情、应用切换、剪贴板、隐藏键盘；统一圆角方框与尺寸，工具面板占满键盘区域，按在顶栏空白处也能拖动键盘。
- **键盘选择 / 表情 / 剪贴板面板**：剪贴板含历史、常用语、单条删除和清空；表情面板点按直接上屏；应用切换面板可快速切换到其他 App。
- **长按删除键上滑清空**：按住删除键约 0.45 秒（键变红、显示「上滑清空」），向上滑（左右 45° 内均可）即清空当前输入框的全部内容，键面显示「已清空」；按住不滑松手则是一次普通退格。删除键只做清空手势，不负责拖动窗口；九宫格、26 键、英文、数字页一致。
- **四角缩放**：键盘四角外侧热区可拖动等比缩放（50%–250%），固定对角、松手保存；拖动过程中候选栏与顶栏图标逐帧跟随缩放、字号同步；窗口大小与位置在中英文和数字页之间保持稳定。
- **主题与闲置淡出**：支持浅色、深色、跟随系统主题；闲置后键盘半透明淡出，触摸、点击或滚轮立即唤醒。
- **触屏与鼠标**：直接触摸（NSTouch）支持按键高亮、拖动键盘、滑动候选栏；鼠标点击、悬停、拖拽和滚轮同样可用。
- **自动弹出**：设置 → 通用 →「点到输入框时自动弹出」默认开启，基于 Accessibility API + 0.5 秒轮询兜底，覆盖普通输入框、网页 contenteditable、系统打开/保存面板和密码框；离开输入框延迟 0.35 秒收起。
- **从 AllyKeyboard 继承的能力**：不抢焦点、粘滞修饰键、英文单词预测、布局编辑器、应用切换器、截图、媒体键、开机自动启动、全中文界面。

## 安装与启动

1. 从 [Releases](https://github.com/GJR787878/PadKeyboard/releases/latest) 下载 `PadKeyboard-<版本>.dmg`（或 `.zip`），把 `PadKeyboard.app` 拖进「应用程序」。
2. 构建包是 GitHub Actions 的自签名产物，首次打开会被 Gatekeeper 拦截：到 **系统设置 → 隐私与安全性** 底部点 **仍要打开**；或执行：
   ```sh
   sudo xattr -dr com.apple.quarantine /Applications/PadKeyboard.app
   open /Applications/PadKeyboard.app
   ```
3. 在 **系统设置 → 隐私与安全性 → 辅助功能** 勾选 **PadKeyboard**，然后重启 App（macOS 27.3+ 的开关在「系统与 App 保护覆盖」里）。
4. 菜单栏出现键盘图标：左键显示/隐藏键盘，右键打开菜单（设置、布局切换等）。
5. 需要登录后自动启动：设置 → 通用 → 勾选 **开机自动启动（启动时隐藏键盘）**（通过 `SMAppService.mainApp` 注册登录项）。

### 登录窗口与「进入系统后才启用」机制

这套机制由 **两层** 组成，代码都在本仓库：

| 阶段 | 键盘 | 行为 |
|---|---|---|
| 登录窗口 / 锁屏 | 系统自带 `ErhaiTouchKeyboard` | 保持 `ALWAYS` 模式，正常弹出输入开机/锁屏密码；PadKeyboard 不参与 |
| 进入桌面后 | **PadKeyboard** | 用户级应用，登录会话中启动并默认隐藏，点输入框自动弹出 |
| 进入桌面后（自带白键盘） | `scripts/osk-guard` | 用户级 LaunchAgent（`LimitLoadToSessionType=Aqua`），只在登录后运行，把 Erhai 键盘的 `AUTO(1)` 固定改回 `MANUAL(0)`，白键盘不再自动弹；`ALWAYS(2)` 不受影响 |

- PadKeyboard 本身不需要登录窗口权限，也**不要**为登录页去改它：用户级应用和 LaunchAgent 进不了 `loginwindow`。
- 在 OPPO Pad 4 Pro 等 `erhai v1.1.0` 的平板 macOS 移植版上，如需压制桌面会话里自带的白色 Erhai 键盘：
  ```sh
  cd scripts/osk-guard
  bash install.sh      # 编译并安装 LaunchAgent 到当前用户
  ```
  完整原理、通知状态编码、验证与回退见 [scripts/osk-guard/README.md](scripts/osk-guard/README.md)。

## 使用速查

- **九宫格**：2–9 输入拼音；输入后左上角变为「分词」，点一下切分音节再继续输入；左列给出读音候选，点一下钉住该音节；候选栏点候选或按空格上屏首选；`重输` 清空当前拼音/候选，不把首选词上屏；`中/英` 切到 26 键英文，再按回到上次的中文键盘。
- **切换 26 键拼音**：顶栏键盘图标 → 选「全键盘拼音」；也可用菜单栏「布局 → 中文拼音键盘 → 26键拼音」或设置「拼音输入」页。直接打字母，空格上屏首选、点候选上屏、退格删字母。
- **英文大写**：英文键盘默认小写；双击 Shift 锁定大写（Shift 绿色常亮），再双击解除或切到中文后再切回恢复小写。
- **123 页**：右侧跨两行的大「换行」键，不再有表情键；表情请点顶栏笑脸图标。
- **缩放悬浮窗**：拖键盘四角外侧热区（50%–250%），或在 设置 → 通用 → 键盘大小 里按下百分比调整；整个悬浮窗（顶栏图标、间距、候选、底栏）一起等比缩放。
- **重排顶栏图标**：长按顶栏任一工具图标约 0.55 秒 → 所有图标抖动 → 拖到目标位置 → 点一下键盘输入区任意按键结束并保存。
- **清空输入框**：按住删除键约 0.45 秒 → 键变红显示「上滑清空」→ 向上滑（左右 45° 内均可）→ 清空当前输入框；按住不滑松手＝普通退格一次。
- **候选栏**：横向滚动/触摸滑动/方向键选择；拼音串始终显示（设置 → 拼音输入 → 候选栏显示拼音串可关）。
- **截图反馈问题**：设置里「截图和录屏中隐藏」默认开启（`hideFromCapture = true`），开启时系统截屏/录屏不会包含键盘窗口。需要截图反馈时到 **设置 → 通用** 取消勾选「截图和录屏中隐藏」。
- 更多安装/升级说明见 [docs/INSTALL.md](docs/INSTALL.md)，逐版本改动记录见 [README.zh-CN.md](README.zh-CN.md)。

## 开发与构建

需要 macOS 26+ 与 Xcode（GitHub Actions 使用 `macos-26-intel` 也能构建）：

```sh
# 核心逻辑单测（SwiftPM，Linux/macOS 都能跑）
swift test --package-path PadKeyboardCore

# 构建 macOS 应用
xcodebuild -project PadKeyboard/PadKeyboard.xcodeproj -scheme PadKeyboard \
  -configuration Release -derivedDataPath build build
```

- `PadKeyboardCore/` 是与 AppKit 无关的核心逻辑与词库资源（`T9Engine`、`T9Session`、`PinyinSession`、布局、设置、联想等），有完整 XCTest 测试，Linux CI 也会跑。
- `PadKeyboard/` 是 macOS 应用层（AppKit，非 SwiftUI），负责窗口、触屏手势、按键发送、焦点监听、候选条视图、设置窗口等。
- 推送到 `main` 会触发 `.github/workflows/` 的 **Core tests** 与 **Build check**；打 `v*` 标签会触发 **Release**，构建通用二进制（arm64 + x86_64）并发布 `PadKeyboard-<version>.dmg` / `.zip` 到本仓库 Releases。

### 目录结构

```
PadKeyboard/                 macOS 应用（Swift / AppKit，LSUIElement 后台菜单栏应用）
PadKeyboardCore/             跨平台核心逻辑 + XCTest + 资源（t9_dictionary.txt、t9_traditional.txt）
scripts/osk-guard/           登录桌面会话压制 Erhai 自带键盘的 LaunchAgent 源码与安装/卸载脚本
tools/                       图标生成、T9 词库构建、签名与本地构建脚本
docs/                        安装、布局、架构文档（ARCHITECTURE.md、INSTALL.md、LAYOUTS.md 等）与界面截图
icons/                       App 图标预览
.github/workflows/           Core tests、Build check、Release 工作流
```

## 给 AI 助手的阅读顺序

1. [AGENTS.md](AGENTS.md) — 项目当前事实、目录地图、构建/测试/发布命令、修改代码时的硬约束与常见坑。
2. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Core 模块与 App 层职责、九宫格/26 键拼音输入链路、布局与设置存储、登录会话与 `osk-guard` 协作。
3. [scripts/osk-guard/README.md](scripts/osk-guard/README.md) — 登录后键盘启用的系统级脚本说明。
4. [CLAUDE.md](CLAUDE.md) — Claude Code 等工具的入口，指向以上文档并列出最短检查清单。

## 许可与致谢

- 代码以 [MIT License](LICENSE) 发布，原始版权归 [AllyKeyboard](https://github.com/umkasanki/ally-keyboard)（© Oleg Tishkin）及其贡献者所有。
- 九宫格词库数据文件（`t9_dictionary.txt`）由雾凇拼音 rime-ice（GPL-3.0）与 SUBTLEX-CH（CC BY 4.0）生成，按 **GPL-3.0** 提供；繁简表（`t9_traditional.txt`）由 OpenCC（Apache-2.0）生成。逐项声明见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。
