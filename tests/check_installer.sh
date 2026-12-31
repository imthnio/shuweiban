#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
for script in pkg/scripts/{pre,post}install scripts/uninstall.sh; do
    bash -n "$script"
done
if grep -En 'launchctl disable|PrivilegedHelperTools|LEGACY_PREFIX|MARKER=|pkill .*\.Tablet/' pkg/scripts/* scripts/uninstall.sh; then
    echo 'Unexpected third-party service change or privileged marker write' >&2
    exit 1
fi
grep -q -- '--post-install' pkg/scripts/postinstall
grep -q -- '--unregister-login-item' scripts/uninstall.sh
grep -q '/usr/bin/sudo .* -u ' pkg/scripts/postinstall
echo 'Installer script checks passed.'
