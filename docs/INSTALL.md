# 安装 PadKeyboard

PadKeyboard 通过 GitHub Actions 自动构建，发布在本仓库的 Releases 页面，提供 `.dmg` 和 `.zip` 两种包。

## 方法一：dmg（推荐）

1. 从 [Releases](../../releases/latest) 下载 `PadKeyboard-<版本>.dmg`。
2. 打开 dmg，把 `PadKeyboard.app` 拖进「应用程序」。
3. 首次打开会被 Gatekeeper 拦住（构建包没有 Apple 公证）：到
   **系统设置 → 隐私与安全性** 底部点 **仍要打开**；如果仍打不开，在终端执行：

   ```sh
   sudo xattr -dr com.apple.quarantine /Applications/PadKeyboard.app
   open /Applications/PadKeyboard.app
   ```

4. 打开 **系统设置 → 隐私与安全性 → 辅助功能**，勾选 **PadKeyboard**，然后重启 App
   （辅助功能权限只在启动时读取；macOS 27.3+ 的开关在「系统与 App 保护覆盖」里）。
5. 菜单栏出现键盘图标：左键显示/隐藏键盘，右键打开菜单（设置、布局切换等）。

## 方法二：zip

下载 `PadKeyboard-<版本>.zip`，解压后得到 `PadKeyboard.app`，拖进「应用程序」，其余步骤同上。
如果 macOS 提示「无法验证开发者」，右键 App → 打开，或到「隐私与安全性」点「仍要打开」。

## 从旧版 AllyKeyboard 升级

Bundle ID 保持不变（`com.gjr787878.padkeyboard`），直接把新版拖进「应用程序」覆盖即可。
首次启动会自动把 `~/Library/Application Support/AllyKeyboard` 里的自定义布局、词频与短语
迁移到 `~/Library/Application Support/PadKeyboard`。

## 常用操作

- **九宫格输入**：默认布局即九宫格，2–9 打拼音，点候选栏或空格上屏；地球键切 26 键英文。
- **自动弹出**：设置 → 通用 → 「点到输入框时自动弹出」默认开启，需要辅助功能权限。
- **登录窗口**：PadKeyboard 只在登录后的用户会话里运行，登录窗口请使用 macOS 自带的辅助功能键盘。

更多说明见 [README.zh-CN.md](../README.zh-CN.md)。
