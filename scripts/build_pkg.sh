#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_PKG="${1:-$ROOT_DIR/build/shuweiban.pkg}"
APP="$ROOT_DIR/pkg/payload/Applications/shuweiban.app"

VERSION="$(sed -n 's/^#define APP_VERSION "\([^"]*\)".*/\1/p' "$ROOT_DIR/src/AppMain.m" | head -1)"
if [ -z "$VERSION" ]; then
  echo "Error: failed to read APP_VERSION from src/AppMain.m" >&2
  exit 1
fi
PLIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/pkg/Info.plist")"
DIST_VERSION="$(sed -n 's/.*pkg-ref id="com.tablet.driver" version="\([^"]*\)".*/\1/p' "$ROOT_DIR/pkg/Distribution.xml" | head -1)"
if [ "$VERSION" != "$PLIST_VERSION" ] || [ "$VERSION" != "$DIST_VERSION" ]; then
  echo "Error: version mismatch: AppMain=$VERSION Info.plist=$PLIST_VERSION Distribution.xml=$DIST_VERSION" >&2
  exit 1
fi
echo "=== Version: $VERSION ==="

mkdir -p "$ROOT_DIR/build" "$ROOT_DIR/pkg/payload/Applications"

bash "$ROOT_DIR/tests/check_installer.sh"
echo "=== Generating AppIcon.icns ==="
swift "$ROOT_DIR/scripts/make_icon.swift" "$ROOT_DIR/build/AppIcon.icns"

echo "=== Building & Running Unit Tests ==="
clang -O2 -Wall -Wextra -Werror -I"$ROOT_DIR/src" \
  "$ROOT_DIR/src/TabletModels.c" \
  "$ROOT_DIR/src/TabletMapper.c" \
  "$ROOT_DIR/tests/run_tests.c" \
  -lm -o "$ROOT_DIR/build/run_tests"
"$ROOT_DIR/build/run_tests"

echo "=== Testing Quartz Events (offline) ==="
clang -O2 -Wall -Wextra -Werror -fobjc-arc -I"$ROOT_DIR/src" \
  -DCGEventPost=captureTabletEvent \
  "$ROOT_DIR/src/EventPoster.m" "$ROOT_DIR/tests/event_tests.m" \
  -framework Cocoa -framework IOKit -framework ApplicationServices \
  -o "$ROOT_DIR/build/event_tests"
"$ROOT_DIR/build/event_tests"

echo "=== Testing Permission Transitions (offline) ==="
clang -O2 -Wall -Wextra -Werror -fobjc-arc -I"$ROOT_DIR/src" \
  "$ROOT_DIR/src/TabletModels.c" "$ROOT_DIR/src/TabletMapper.c" \
  "$ROOT_DIR/src/EventPoster.m" "$ROOT_DIR/src/HIDManager.m" "$ROOT_DIR/tests/permission_tests.m" \
  -framework Cocoa -framework IOKit -framework ApplicationServices -framework ServiceManagement \
  -o "$ROOT_DIR/build/permission_tests"
"$ROOT_DIR/build/permission_tests"

echo "=== Compiling Universal Binary (arm64 + x86_64) ==="
clang -arch arm64 -arch x86_64 -O2 -Wall -Wextra -Werror -fobjc-arc -mmacosx-version-min=13.0 \
  -I"$ROOT_DIR/src" \
  "$ROOT_DIR/src/TabletModels.c" \
  "$ROOT_DIR/src/TabletMapper.c" \
  "$ROOT_DIR/src/EventPoster.m" \
  "$ROOT_DIR/src/HIDManager.m" \
  "$ROOT_DIR/src/AppMain.m" \
  -framework Cocoa -framework IOKit -framework CoreGraphics -framework ApplicationServices -framework ServiceManagement \
  -o "$ROOT_DIR/build/shuweiban"

echo "=== Assembling & Signing App Bundle ==="
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT_DIR/build/shuweiban" "$APP/Contents/MacOS/shuweiban"
cp "$ROOT_DIR/pkg/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT_DIR/build/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/scripts/uninstall.sh" "$APP/Contents/Resources/uninstall.sh"
chmod 755 "$APP/Contents/MacOS/shuweiban" "$APP/Contents/Resources/uninstall.sh"
chmod 644 "$APP/Contents/Info.plist" "$APP/Contents/Resources/AppIcon.icns"
chmod 755 "$ROOT_DIR/pkg/scripts/preinstall" "$ROOT_DIR/pkg/scripts/postinstall"

# Ad-hoc signing normally yields a cdhash-based designated requirement, so every
# rebuild changes the App's identity and macOS silently invalidates the existing
# TCC grants (Input Monitoring / System & App Protection Override) after an
# upgrade. Pin the designated requirement to the bundle identifier instead so
# TCC records stay valid across future rebuilds and reinstalls.
codesign --force --deep --sign - --identifier "com.tablet.driver" \
  -r='designated => identifier "com.tablet.driver"' "$APP"
xattr -cr "$ROOT_DIR/pkg/payload" "$ROOT_DIR/pkg/scripts" "$ROOT_DIR/pkg/resources"

echo "=== Building Installer Package ==="
rm -f "$ROOT_DIR/build/component.pkg" "$OUT_PKG"
COPYFILE_DISABLE=1 pkgbuild \
  --root "$ROOT_DIR/pkg/payload" \
  --component-plist "$ROOT_DIR/pkg/component.plist" \
  --scripts "$ROOT_DIR/pkg/scripts" \
  --identifier "com.tablet.driver" \
  --version "$VERSION" \
  --install-location "/" \
  --ownership recommended \
  "$ROOT_DIR/build/component.pkg"

COPYFILE_DISABLE=1 productbuild \
  --distribution "$ROOT_DIR/pkg/Distribution.xml" \
  --resources "$ROOT_DIR/pkg/resources" \
  --package-path "$ROOT_DIR/build" \
  "$OUT_PKG"

echo "=== Attaching Tablet Icon to Installer Package ==="
# Finder/Installer show a generic package icon for xar archives; attach the
# tablet .icns as a custom icon resource so the .pkg itself carries the icon.
ICNS_SRC="$ROOT_DIR/build/AppIcon.icns"
ICNS_TMP="$ROOT_DIR/build/pkgicon.icns"
RSRC_TMP="$ROOT_DIR/build/pkgicon.rsrc"
cp "$ICNS_SRC" "$ICNS_TMP"
sips -i "$ICNS_TMP" >/dev/null 2>&1 || true
if DeRez -only icns "$ICNS_TMP" > "$RSRC_TMP" 2>/dev/null && [ -s "$RSRC_TMP" ]; then
  Rez -append "$RSRC_TMP" -o "$OUT_PKG" 2>/dev/null || true
  SetFile -a C "$OUT_PKG" 2>/dev/null || true
fi
rm -f "$ICNS_TMP" "$RSRC_TMP"

echo "Built: $OUT_PKG"
shasum -a 256 "$OUT_PKG"
