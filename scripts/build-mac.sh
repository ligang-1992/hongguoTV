#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
if [ "$(uname -m)" != "arm64" ]; then echo "当前 Mac 试验版仅支持 Apple Silicon" >&2; exit 1; fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
JDK="${JAVA_HOME:-$(/usr/libexec/java_home -v 17)}"
export JAVA_HOME="$JDK"
GRADLE="${HONGGUOTV_GRADLE:-gradle}"
DEST="$ROOT/outputs/mac"
APP="$DEST/果映TV.app"
SHARED_FRAMEWORK="$ROOT/kotlin-tv/shared/build/bin/macosArm64/debugFramework"
"$GRADLE" -p "$ROOT/kotlin-tv" :shared:linkDebugFrameworkMacosArm64 --console=plain
"$GRADLE" -p "$ROOT/desktop-mac" :desktop:installDist --console=plain
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/lib"
find "$APP/Contents/Resources/lib" -maxdepth 1 -name '*.jar' -delete
cp "$ROOT/desktop-mac/backend/build/install/desktop/lib/"*.jar "$APP/Contents/Resources/lib/"
# 模块列表由 jdeps 分析 lib/*.jar 得出，并补充 TLS（jdk.crypto.ec）、字符集和 Unsupported。
# 重新生成前请先跑：
#   jdeps --multi-release 17 --ignore-missing-deps --print-module-deps -cp "$(ls lib/*.jar | paste -sd: -)" lib/desktop.jar lib/core.jar
MODULES="java.base,java.logging,java.naming,java.net.http,java.sql,jdk.charsets,jdk.crypto.ec,jdk.httpserver,jdk.unsupported"
SIGNATURE="$MODULES|raw"
STAMP="$APP/Contents/Resources/runtime/.modules"
if [ ! -x "$APP/Contents/Resources/runtime/bin/java" ] || [ "$(cat "$STAMP" 2>/dev/null)" != "$SIGNATURE" ]; then
    rm -rf "$APP/Contents/Resources/runtime"
    "$JDK/bin/jlink" --add-modules "$MODULES" --strip-debug --no-header-files --no-man-pages --output "$APP/Contents/Resources/runtime"
    printf '%s' "$SIGNATURE" > "$STAMP"
fi
swiftc -disable-sandbox -parse-as-library -O -target "$(uname -m)-apple-macosx13.0" \
    -F "$SHARED_FRAMEWORK" -framework PlaybackShared \
    "$ROOT/desktop-mac/Sources/"*.swift -o "$APP/Contents/MacOS/hongguoMac"
cp "$ROOT/desktop-mac/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/desktop-mac/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/desktop-mac/THIRD_PARTY.md" "$APP/Contents/Resources/THIRD_PARTY.md"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"
cp "$ROOT/kotlin-tv/NOTICE.md" "$APP/Contents/Resources/NOTICE.md"
codesign --force --deep --sign - "$APP"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Contents/Info.plist")
ARCHIVE="$DEST/果映TV-$(uname -m)-$VERSION-build$BUILD-test.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ARCHIVE"
python3 "$ROOT/scripts/prepare-mac-release.py" --app "$APP" --zip "$ARCHIVE"
echo "$APP"
echo "$ARCHIVE"
