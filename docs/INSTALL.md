# 安装 PadKeyboard

PadKeyboard 通过 GitHub Actions 自动构建，发布在本仓库的 Releases 页面，提供 `.dmg` 和 `.zip` 两种包。

## 方法一：dmg（推荐）

1. 从 [Releases](https://github.com/GJR787878/PadKeyboard/releases/latest) 下载 `PadKeyboard-<版本>.dmg`。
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

- **九宫格输入**：首次启动会自动切到九宫格布局，2–9 打拼音，点候选栏或空格上屏；`中/英` 切到 26 键英文。
- **26 键拼音**：键盘顶栏「9键 / 26键」、菜单栏「布局 → 中文拼音键盘」或设置「九宫格」页的「中文键盘」下拉切换。
- **自动弹出**：设置 → 通用 → 「点到输入框时自动弹出」默认开启，需要辅助功能权限。
- **开机自动启动**：设置 → 通用 → 勾选「开机自动启动（启动时隐藏键盘）」，登录后由 `SMAppService` 启动并默认隐藏。
- **截图反馈**：设置 → 通用 → 取消勾选「截图和录屏中隐藏」（默认开启；开启时系统截屏/录屏看不到键盘层）。

## 登录窗口与「进入系统后才启用键盘」

PadKeyboard 是用户级 `LSUIElement` 应用，**只在登录后的用户会话里运行**，不参与登录窗口/锁屏；登录窗口和锁屏由 macOS 自带的键盘负责输入密码。

在 OPPO Pad 4 Pro 等 erhai v1.1.0 平板 macOS 移植版上，系统自带的白色 `ErhaiTouchKeyboard` 在进入桌面后会自动弹出、遮挡聊天界面。仓库的 `scripts/osk-guard/` 提供一个用户级 LaunchAgent：

- 只在登录后的 `Aqua` 会话运行（`LimitLoadToSessionType=Aqua`）；
- 把 Erhai 键盘的 `AUTO(1)` 固定改回 `MANUAL(0)`，白键盘不再自动弹；
- 不动 `ALWAYS(2)`，所以登录页/锁屏正常弹出键盘输入密码；
- 安装：`bash scripts/osk-guard/install.sh`；卸载：`bash scripts/osk-guard/uninstall.sh`。

原理、通知状态编码与回退详见 [scripts/osk-guard/README.md](../scripts/osk-guard/README.md)。

更多说明见 [README.md](../README.md) 与 [AGENTS.md](../AGENTS.md)。
