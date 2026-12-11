#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GRADLE8=$(ls -d ~/.gradle/wrapper/dists/gradle-8.14.3-bin/*/gradle-8.14.3/bin/gradle 2>/dev/null | head -1)
if [ -n "$GRADLE8" ]; then
    JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 17)}" "$GRADLE8" -p "$ROOT/kotlin-tv" :shared:linkDebugFrameworkMacosArm64 --console=plain >/dev/null
fi
SHARED_FRAMEWORK="$ROOT/kotlin-tv/shared/build/bin/macosArm64/debugFramework"
SWIFTC=(swiftc -disable-sandbox -F "$SHARED_FRAMEWORK" -framework PlaybackShared)
TESTDIR=$(mktemp -d)
trap 'rm -rf "$TESTDIR"' EXIT
"${SWIFTC[@]}" -parse-as-library "$ROOT/desktop-mac/Sources/Models.swift" "$ROOT/desktop-mac/Sources/LocalLibrary.swift" "$ROOT/desktop-mac/tests/LibraryTests.swift" -o "$TESTDIR/library"
"$TESTDIR/library"
"${SWIFTC[@]}" -parse-as-library "$ROOT/desktop-mac/Sources/MacUpdates.swift" "$ROOT/desktop-mac/Sources/UpdateInstaller.swift" "$ROOT/desktop-mac/Sources/Diagnostics.swift" "$ROOT/desktop-mac/tests/MacUpdateTests.swift" -o "$TESTDIR/updates"
"$TESTDIR/updates"
SOURCES=()
for source in "$ROOT/desktop-mac/Sources/"*.swift; do
    if [ "$(basename "$source")" != App.swift ]; then SOURCES+=("$source"); fi
done
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/CloudHistoryTests.swift" -o "$TESTDIR/cloud"
"$TESTDIR/cloud"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/PlayerControlsTests.swift" -o "$TESTDIR/controls"
"$TESTDIR/controls"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/AppearanceTests.swift" -o "$TESTDIR/appearance"
"$TESTDIR/appearance"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/VideoLayoutTests.swift" -o "$TESTDIR/video-layout"
"$TESTDIR/video-layout"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/EpisodeRangeTests.swift" -o "$TESTDIR/episode-range"
"$TESTDIR/episode-range"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/HomeFeedTests.swift" -o "$TESTDIR/feed"
"$TESTDIR/feed"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/CommentsTests.swift" -o "$TESTDIR/comments"
"$TESTDIR/comments"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/DanmakuTests.swift" -o "$TESTDIR/danmaku"
"$TESTDIR/danmaku"
"${SWIFTC[@]}" -parse-as-library "$ROOT/desktop-mac/Sources/Diagnostics.swift" "$ROOT/desktop-mac/tests/DiagnosticsTests.swift" -o "$TESTDIR/diagnostics"
"$TESTDIR/diagnostics"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/PlaybackRetryTests.swift" -o "$TESTDIR/retry"
"$TESTDIR/retry"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/ImageCacheTests.swift" -o "$TESTDIR/images"
"$TESTDIR/images"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/PlaybackSystemTests.swift" -o "$TESTDIR/playback-system"
"$TESTDIR/playback-system"
"${SWIFTC[@]}" -parse-as-library "$ROOT/desktop-mac/tests/PlaybackPolicyTests.swift" -o "$TESTDIR/playback-policy"
"$TESTDIR/playback-policy"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/FollowTests.swift" -o "$TESTDIR/follow"
"$TESTDIR/follow"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/UpdateInstallerTests.swift" -o "$TESTDIR/update-installer"
"$TESTDIR/update-installer"
"${SWIFTC[@]}" -parse-as-library "$ROOT/desktop-mac/Sources/SearchHistory.swift" "$ROOT/desktop-mac/tests/SearchHistoryTests.swift" -o "$TESTDIR/search-history"
"$TESTDIR/search-history"
"${SWIFTC[@]}" -parse-as-library "$ROOT/desktop-mac/Sources/DanmakuSettings.swift" "$ROOT/desktop-mac/tests/DanmakuSettingsTests.swift" -o "$TESTDIR/danmaku-settings"
"$TESTDIR/danmaku-settings"
"${SWIFTC[@]}" -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/CommentThreadTests.swift" -o "$TESTDIR/comment-thread"
"$TESTDIR/comment-thread"
