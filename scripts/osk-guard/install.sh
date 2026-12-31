#!/bin/bash
# 安装登录后的 Erhai 键盘模式守卫：
#   1. 编译 osk-guard 到 ~/Library/Application Support/AllyOSKGuard/osk-guard
#   2. 按当前用户的 $HOME 生成 LaunchAgent 到 ~/Library/LaunchAgents/
#   3. 只在当前用户的图形登录会话 (gui/<uid>) 里 bootstrap 并启动
#
# 只影响登录后的桌面：把 ErhaiTouchKeyboard 的 AUTO(1) 固定改回 MANUAL(0)，
# 锁屏/登录页的 ALWAYS(2) 不受影响。适用于 OPPO Pad 4 Pro 等 erhai v1.1.0 移植版。
set -euo pipefail

LABEL="local.ally.osk-mode-guard"
UID_NUM="$(id -u)"
DOMAIN="gui/${UID_NUM}"
SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
INSTALL_DIR="$HOME/Library/Application Support/AllyOSKGuard"
AGENT_DIR="$HOME/Library/LaunchAgents"
PLIST="$AGENT_DIR/${LABEL}.plist"

CC_BIN="$(command -v clang || command -v cc || true)"
if [ -z "$CC_BIN" ]; then
  echo "找不到 clang/cc：请先安装 Xcode Command Line Tools（xcode-select --install）。" >&2
  exit 1
fi

mkdir -p "$INSTALL_DIR" "$AGENT_DIR"
"$CC_BIN" -O2 -Wall -Wextra -o "$INSTALL_DIR/osk-guard" "$SRC_DIR/osk-guard.c"
chmod 755 "$INSTALL_DIR/osk-guard"
cp "$SRC_DIR/osk-guard.c" "$INSTALL_DIR/osk-guard.c"
cp "$SRC_DIR/README.md" "$INSTALL_DIR/README.md"

# 用 | 作分隔符；$HOME 里若含特殊字符做最小转义。
ESCAPED_HOME="$(printf '%s' "$HOME" | sed -e 's/[&|\\]/\\&/g')"
sed "s|__HOME__|${ESCAPED_HOME}|g" "$SRC_DIR/local.ally.osk-mode-guard.plist.in" > "$PLIST"
chmod 644 "$PLIST"

# 旧的 job 先卸掉再装（未加载时 bootout 会报错，忽略即可）。
launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
launchctl enable "${DOMAIN}/${LABEL}" 2>/dev/null || true

echo "已安装并启动 ${LABEL}："
launchctl print "${DOMAIN}/${LABEL}" | grep -E 'state =|program =|path =' || true
echo "回退：bash \"$SRC_DIR/uninstall.sh\""
