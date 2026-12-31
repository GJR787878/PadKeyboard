#!/bin/bash
# 卸载登录后的 Erhai 键盘模式守卫，并清理 LaunchAgent 与程序文件。
set -euo pipefail

LABEL="local.ally.osk-mode-guard"
UID_NUM="$(id -u)"
DOMAIN="gui/${UID_NUM}"
PLIST="$HOME/Library/LaunchAgents/${LABEL}.plist"
INSTALL_DIR="$HOME/Library/Application Support/AllyOSKGuard"

launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || true
launchctl disable "${DOMAIN}/${LABEL}" 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$INSTALL_DIR"

echo "已卸载 ${LABEL}；重新登录后 Erhai 键盘恢复默认的 AUTO 行为。"
