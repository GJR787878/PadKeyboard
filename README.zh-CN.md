# PadKeyboard（AllyKeyboard 中文改版）

基于开源项目 [AllyKeyboard](https://github.com/umkasanki/ally-keyboard)（MIT，© Oleg Tishkin）修改，
为在平板上运行 macOS 的场景（如 `yzddmr6/onepluspad-2pro-macos`）做了中文输入法适配和几处调整。

## 相比原版的改动

1. **中文 / 日韩输入法适配**
   - 当前输入源是拼音、五笔、日文、韩文这类「组合式输入法」时，停用 AllyKeyboard 自带的英文单词预测、
     拼写建议和自动空格，避免把拼音字母当成英文单词、或在候选状态下乱插空格。
   - 字母、空格、回车、退格仍然以真实键码发送，由系统输入法弹出候选条：打字、选候选、回删都走
     系统输入法的正常流程。
2. **默认布局改为 Standard Multilingual**
   - 自带「语言切换」键（显示当前输入法国旗，如中国国旗/美国国旗），点一下即可在
     简体拼音 ↔ ABC 之间切换。聊天输入框里也可以只在菜单栏的输入法菜单里切换。
3. **新增「文本框聚焦时自动显示」开关（Settings → General → "Show when a text field is focused"）**
   - 通过辅助功能 API（AXObserver）监听最前方应用的焦点元素，焦点进入文本框时自动弹出悬浮键盘，
     焦点离开时自动收起——类似平板上的悬浮输入法。
   - **默认关闭**：平板项目自带的 `ErhaiTouchKeyboard` 在手指点进文本框时也会自动升起，两个键盘
     会同时出现，因此想让它自动弹出时再在设置里打开。
   - 需要「辅助功能」权限；打开后切到别的应用再切回来即可生效。
4. **独立 Bundle ID / 关于页**
   - Bundle ID 改为 `com.gjr787878.padkeyboard`，可以和原版 AllyKeyboard 同时安装、互不覆盖。
5. **九宫格 T9 中文输入（v2.1）**
   - 新增内置「九宫格」布局（2–9 带字母、空格、退格、回车、逗号/句号、换键盘与地球键）。
   - 2–9 输入拼音字母序列，键盘上方实时给出候选词（内置 4.5 万条词库，来自 jieba 词频 + pypinyin 全读音），
     点候选气泡或按空格上屏首选；「1」/逗号键上屏「，」、句号键上屏「。」。
   - 首次升级后默认布局会自动切到九宫格，可在设置或菜单栏「布局」里切回标准布局。
6. **触屏点按与拖动（v2.1）**
   - 用直接触摸手势识别（NSTouch direct）给按键、顶栏/底栏拖动区、悬浮按钮加上手指支持：
     手指按下键高亮、抬手触发；按住拖动区可拖动键盘。
   - 鼠标点击按键会亮但不打字，通常是未授予「辅助功能」权限：顶栏会出现红色「⚠ 需开启辅助功能」提示，
     点击直接跳到 系统设置 → 隐私与安全性 → 辅助功能；授权后重启 App 即可。
7. **全中文界面（v2.1）**
   - 设置窗口所有页面（通用/工具栏/联想/悬浮按钮/应用切换/动画/关于）、菜单栏与右键菜单、主题名均已汉化。

其余功能（拖动、缩放、语言键、顶部收起键、悬浮球 launcher、多布局、置顶不抢焦点等）全部保留原样。

## 安装（从 Release 下载 dmg / zip）

1. 下载 `PadKeyboard-*.dmg`（或 `.zip`），拖进「应用程序」。
2. 这是 GitHub Actions 构建的 ad-hoc 签名包，第一次打开会被 Gatekeeper 拦住：
   到「系统设置 → 隐私与安全性」底部点「仍要打开」；如果打不开，在终端执行：
   ```sh
   sudo xattr -dr com.apple.quarantine /Applications/AllyKeyboard.app
   open /Applications/AllyKeyboard.app
   ```
3. 「系统设置 → 隐私与安全性 → 辅助功能」里打开 **AllyKeyboard**，然后重启 App
   （权限是启动时读取的）。
4. 菜单栏会出现键盘图标：左键显示/隐藏键盘，右键是菜单（Settings…、布局切换等）。
   键盘可以从任意空白处或按键上拖走；右上角黄色按钮收起为悬浮球。

## 中文输入怎么用

- 看键盘上的国旗键：显示 🇺🇸 是 ABC，点一下切到简体拼音（显示 🇨🇳）。或者用系统菜单栏的
  输入法菜单切换。
- 切到简体拼音后，打字母会出现系统自带的候选条；空格选第一个候选，数字键选其他候选，
  回车确认原始拼音，Esc 取消组合。此时不会再弹 AllyKeyboard 的英文候选栏。
- 在「系统设置 → 键盘 → 输入法」里确认已添加「简体拼音」。

## 构建

需要 macOS 26+ 和 Xcode（GitHub Actions 上 `macos-latest` 即可）：

```sh
xcodebuild -project AllyKeyboard/AllyKeyboard.xcodeproj -scheme AllyKeyboard \
  -configuration Release -derivedDataPath build build
```

打 `v*` 标签会自动触发 `.github/workflows/release.yml` 构建 dmg + zip 并发布 Release；
推送到 `main` 会跑 `.github/workflows/build-check.yml` 做编译和核心测试检查。

## 许可

MIT，见 [LICENSE](LICENSE)。原始版权归 Oleg Tishkin / AllyKeyboard 贡献者所有；
本仓库的改动同样以 MIT 发布。
