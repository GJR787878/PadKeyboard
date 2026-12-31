# 登录后才生效的 Erhai 键盘模式守卫（osk-guard）

这套脚本解决的是 **「登录页/锁屏正常弹系统键盘输密码，进入桌面后不让自带的白色 Erhai 键盘再自动弹」** 的问题，是 PadKeyboard 在平板 macOS（OPPO Pad 4 Pro / `onepluspad-2pro-macos` 类移植系统）上整套「进入系统才启用键盘」方案的一部分。

## 它在整套方案里的位置

| 阶段 | 谁在提供键盘 | 说明 |
|---|---|---|
| 开机登录窗口 / 锁屏 | macOS 自带的 `ErhaiTouchKeyboard` | 系统键盘处于 `ALWAYS` 模式，正常弹出，用来输入开机/锁屏密码 |
| 进入桌面后 | **PadKeyboard** | PadKeyboard 是 `LSUIElement` 用户应用，不会出现在登录窗口；勾选「设置 → 通用 → 开机自动启动」后由 `SMAppService.mainApp` 在登录会话中启动，启动时默认隐藏，检测到输入框聚焦时自动弹出 |
| 进入桌面后（自带白键盘） | `osk-guard` 压制 | 用户级 LaunchAgent 只在 `Aqua` 登录会话里运行，把 Erhai 键盘的 `AUTO(1)` 固定改回 `MANUAL(0)`，白键盘不再因触摸/输入框自动弹出 |

`PadKeyboard` 本身不需要改登录窗口的任何东西；登录窗口归属 `loginwindow`，用户级应用和 LaunchAgent 都进不去，也不应该去改。因此：

- **登录/锁屏**：交给 `ErhaiTouchKeyboard` 的 `ALWAYS` 模式；
- **进入桌面后**：PadKeyboard 接管中文输入，`osk-guard` 负责让自带白键盘闭嘴。

## 原理

系统通过 `notify(3)` 状态通知 `user.uid.<uid>.org.erhai.osk.mode` 保存 Erhai 屏幕键盘的显示模式。在 erhai **v1.1.0** 里，状态值的**低 2 位**是模式：

| 值 | 模式 | 行为 |
|---|---|---|
| `0` | `MANUAL` | 仅在菜单栏提供图标，不自动弹出 |
| `1` | `AUTO` | 无外接键盘时自动弹出 |
| `2` | `ALWAYS` | 总是弹出（登录页/锁屏使用） |

`osk-guard`：

1. 以当前用户身份注册 `notify_register_check("user.uid.<uid>.org.erhai.osk.mode", &token)`；
2. 每 200ms 读取一次状态；
3. **只在 `(state & 3) == 1`（AUTO）时**把低 2 位清零写回 `MANUAL`，并 `notify_post` 通知系统刷新；
4. 不看 `ALWAYS(2)`，也不碰其他 uid 的状态，所以登录窗口/锁屏的键盘行为不受影响。

因为 LaunchAgent plist 里写了 `LimitLoadToSessionType = Aqua`，它只会在用户登录后的图形桌面会话（`gui/<uid>`）里加载；登录窗口阶段根本不会启动。

> 兼容性说明：这个方案依赖 erhai v1.1.0 的通知名与模式编码。系统升级或 erhai 更新后编码可能改变，需要重新核对 `osk-guard.c` 里的常量（`0/1/2` 和 `notify` 名称）。文件名里的 `AllyOSKGuard`、标签 `local.ally.osk-mode-guard` 是历史命名（原 AllyKeyboard 项目时期），为了和已安装的平板保持兼容而保留。

## 文件

- `osk-guard.c` — 守卫源码（纯 C，只依赖 `notify.h`）
- `local.ally.osk-mode-guard.plist.in` — LaunchAgent 模板，`__HOME__` 由安装脚本替换
- `install.sh` — 编译 + 写 plist 到 `~/Library/LaunchAgents/` + `launchctl bootstrap gui/<uid>` 启动
- `uninstall.sh` — `bootout` + 删除 plist 和程序目录

安装后的实际路径（与当前已部署的平板完全一致）：

- 程序：`~/Library/Application Support/AllyOSKGuard/osk-guard`
- 源码副本/说明：`~/Library/Application Support/AllyOSKGuard/`
- LaunchAgent：`~/Library/LaunchAgents/local.ally.osk-mode-guard.plist`
- 运行域：`gui/$(id -u)/local.ally.osk-mode-guard`

## 安装

要求：macOS 上有 `clang`（安装 Xcode 或 Xcode Command Line Tools 即可），系统是 OPPO Pad 4 Pro 等 erhai v1.1.0 平板 macOS 移植版。

```sh
cd scripts/osk-guard
bash install.sh
```

安装脚本做的事：

1. `clang -O2 -Wall -Wextra -o "$HOME/Library/Application Support/AllyOSKGuard/osk-guard" osk-guard.c`
2. 用当前 `$HOME` 生成 `~/Library/LaunchAgents/local.ally.osk-mode-guard.plist`
3. `launchctl bootout gui/<uid>/local.ally.osk-mode-guard`（如已存在）→ `launchctl bootstrap gui/<uid> <plist>`
4. 打印 `launchctl print` 的 `state = running` 等状态

## 验证

```sh
launchctl print gui/$(id -u)/local.ally.osk-mode-guard | grep -E 'state =|program =|path ='
```

应该看到 `state = running` 以及程序路径。进入桌面后滑动界面或点输入框，自带的白色 Erhai 键盘不应再自动弹出；锁屏/重启到登录页时仍能正常弹出输入密码。

查看当前通知状态（可选，`notifyutil` 随 macOS 提供）：

```sh
notifyutil -g "user.uid.$(id -u).org.erhai.osk.mode"
```

在桌面会话中正常应停在 `0`（`MANUAL`）附近；登录/锁屏是另一套会话，不应拿桌面会话的状态去推断登录页。

## 卸载 / 回退

```sh
cd scripts/osk-guard
bash uninstall.sh
```

等价的手动回退：

```sh
launchctl bootout "gui/$(id -u)/local.ally.osk-mode-guard" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/local.ally.osk-mode-guard.plist"
rm -rf "$HOME/Library/Application Support/AllyOSKGuard"
```

卸载后重新登录，Erhai 键盘恢复默认的 `AUTO` 自动弹出行为。注意：**不要**通过给 PadKeyboard 加登录页代码的方式解决登录页键盘问题——PadKeyboard 是用户级应用，设计上只在登录后的桌面会话运行。
