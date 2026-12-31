#!/bin/bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行卸载脚本：sudo \"$0\""
    exit 1
fi

APP="/Applications/shuweiban.app"
CONSOLE_UID=$(stat -f '%u' /dev/console)
if [[ "$CONSOLE_UID" =~ ^[0-9]+$ ]] && [ "$CONSOLE_UID" -ge 501 ]; then
    launchctl bootout "gui/$CONSOLE_UID/com.tablet.driver" 2>/dev/null || true
fi
rm -f "/Library/LaunchAgents/com.tablet.driver.plist"
pattern='^/Applications/(shuweiban|数位板驱动)\.app/Contents/MacOS/(shuweiban|TabletDriver)([[:space:]]|$)'
pkill -f "$pattern" 2>/dev/null || true
for ((i=0; i<20; i++)); do
    pgrep -f "$pattern" >/dev/null || break
    sleep 0.25
done
if pgrep -f "$pattern" >/dev/null; then
    echo "驱动仍在运行，请先退出驱动再卸载。" >&2
    exit 1
fi

if [[ "$CONSOLE_UID" =~ ^[0-9]+$ ]] && [ "$CONSOLE_UID" -ge 501 ]; then
    as_user=(launchctl asuser "$CONSOLE_UID" /usr/bin/sudo -n -H -u "#$CONSOLE_UID")
    if ! "${as_user[@]}" "$APP/Contents/MacOS/shuweiban" --unregister-login-item; then
        echo "请在系统设置中检查 shuweiban 登录项。" >&2
    fi
    "${as_user[@]}" /usr/bin/defaults delete com.tablet.driver 2>/dev/null || true
    "${as_user[@]}" /bin/sh -c 'rm -f "$HOME/Library/Caches/com.tablet.driver.lock" "$HOME/Library/Caches/com.tablet.driver.first_install"'
fi

for bundle in "$APP" "/Applications/数位板驱动.app"; do
    [ -d "$bundle" ] || continue
    if [ ! -L "$bundle" ] &&
       [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$bundle/Contents/Info.plist" 2>/dev/null)" = com.tablet.driver ]; then
        rm -rf "$bundle"
    else
        echo "无法确认应用身份，已保留 $bundle" >&2
    fi
done
pkgutil --forget com.tablet.driver 2>/dev/null || true
echo "shuweiban 已卸载。"
