// osk-guard — 只在登录后的桌面会话（Aqua）里压制 ErhaiTouchKeyboard 的自动弹出。
//
// 背景：OPPO Pad 4 Pro 等平板 macOS 移植版（erhai v1.1.0）自带一块白色屏幕键盘，
// 登录页/锁屏需要它输入开机密码；但进入桌面后，它会因为触摸或输入框聚焦反复自动
// 弹出（AUTO 模式），用户只是滑动聊天界面也会被挡住。
//
// 原理：系统用 notify(3) 状态 user.uid.<uid>.org.erhai.osk.mode 保存键盘模式，
// 低 2 位编码为：
//     0 = MANUAL  仅菜单栏图标，不自动弹出
//     1 = AUTO    无键盘时自动弹出
//     2 = ALWAYS  总是弹出（登录页/锁屏使用）
// 本进程以用户级 LaunchAgent 方式运行，LimitLoadToSessionType=Aqua，因此只在
// 用户登录后的图形会话里运行；它每 200ms 检查一次状态，只在看到 AUTO(1) 时把
// 低 2 位清零改回 MANUAL(0)，并通过 notify_post 通知系统。ALWAYS(2) 或其他 uid
// 的状态完全不动，所以登录页/锁屏仍然能正常弹出键盘输入密码。
//
// 回退：launchctl bootout gui/$(id -u)/local.ally.osk-mode-guard 并删除 plist。
#include <notify.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

int main(void) {
    char name[64];
    snprintf(name, sizeof name, "user.uid.%u.org.erhai.osk.mode", (unsigned)getuid());

    // 开机早期系统可能还没发布这个通知名，等它就绪；不要在 LaunchAgent 里
    // 因为一次失败就不断重启刷日志。
    int token = 0;
    while (notify_register_check(name, &token) != NOTIFY_STATUS_OK) {
        sleep(5);
    }

    for (;;) {
        uint64_t state = 0;
        if (notify_get_state(token, &state) == NOTIFY_STATUS_OK) {
            // v1.1.0 编码：低 2 位是模式，1 = AUTO（无键盘自动弹），0 = MANUAL（仅菜单栏图标）。
            if ((state & 3ULL) == 1ULL) {
                uint64_t manual = state & ~3ULL;
                if (notify_set_state(token, manual) == NOTIFY_STATUS_OK) notify_post(name);
            }
        }
        usleep(200000);
    }
}
