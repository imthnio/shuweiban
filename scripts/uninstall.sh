#!/bin/bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行卸载脚本：sudo \"$0\""
    exit 1
fi

CONSOLE_USER=$(stat -f '%Su' /dev/console 2>/dev/null || true)
if [ -n "$CONSOLE_USER" ] && [ "$CONSOLE_USER" != "root" ] && [ "$CONSOLE_USER" != "loginwindow" ]; then
    CONSOLE_UID=$(id -u "$CONSOLE_USER" 2>/dev/null || true)
    if [ -n "$CONSOLE_UID" ]; then
        launchctl bootout "gui/$CONSOLE_UID/com.tablet.driver" 2>/dev/null || true
        launchctl disable "gui/$CONSOLE_UID/com.tablet.driver" 2>/dev/null || true
    fi
fi

pkill -f '^/Applications/(shuweiban|数位板驱动)\.app/Contents/MacOS/(shuweiban|TabletDriver)' 2>/dev/null || true
rm -f "/Library/LaunchAgents/com.tablet.driver.plist"
rm -rf "/Applications/shuweiban.app"
rm -rf "/Applications/数位板驱动.app"
if [ -n "${CONSOLE_USER:-}" ] && [ "$CONSOLE_USER" != "root" ] && [ "$CONSOLE_USER" != "loginwindow" ]; then
    USER_HOME=$(dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory 2>/dev/null | sed 's/^NFSHomeDirectory: //')
    if [ -n "$USER_HOME" ] && [ -d "$USER_HOME" ]; then
        rm -f "$USER_HOME/Library/Caches/com.tablet.driver.lock"
        rm -f "$USER_HOME/Library/Caches/com.tablet.driver.first_install"
        rm -f "$USER_HOME/Library/Preferences/com.tablet.driver.plist"
    fi
fi
pkgutil --forget com.tablet.driver 2>/dev/null || true

echo "shuweiban 已卸载。"
