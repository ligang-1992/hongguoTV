#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TESTDIR=$(mktemp -d)
trap 'rm -rf "$TESTDIR"' EXIT
swiftc -disable-sandbox -parse-as-library "$ROOT/desktop-mac/Sources/Models.swift" "$ROOT/desktop-mac/Sources/LocalLibrary.swift" "$ROOT/desktop-mac/tests/LibraryTests.swift" -o "$TESTDIR/library"
"$TESTDIR/library"
swiftc -disable-sandbox -parse-as-library "$ROOT/desktop-mac/Sources/MacUpdates.swift" "$ROOT/desktop-mac/Sources/UpdateInstaller.swift" "$ROOT/desktop-mac/Sources/Diagnostics.swift" "$ROOT/desktop-mac/tests/MacUpdateTests.swift" -o "$TESTDIR/updates"
"$TESTDIR/updates"
SOURCES=()
for source in "$ROOT/desktop-mac/Sources/"*.swift; do
    if [ "$(basename "$source")" != App.swift ]; then SOURCES+=("$source"); fi
done
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/CloudHistoryTests.swift" -o "$TESTDIR/cloud"
"$TESTDIR/cloud"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/PlayerControlsTests.swift" -o "$TESTDIR/controls"
"$TESTDIR/controls"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/AppearanceTests.swift" -o "$TESTDIR/appearance"
"$TESTDIR/appearance"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/VideoLayoutTests.swift" -o "$TESTDIR/video-layout"
"$TESTDIR/video-layout"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/EpisodeRangeTests.swift" -o "$TESTDIR/episode-range"
"$TESTDIR/episode-range"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/HomeFeedTests.swift" -o "$TESTDIR/feed"
"$TESTDIR/feed"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/CommentsTests.swift" -o "$TESTDIR/comments"
"$TESTDIR/comments"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/DanmakuTests.swift" -o "$TESTDIR/danmaku"
"$TESTDIR/danmaku"
swiftc -disable-sandbox -parse-as-library "$ROOT/desktop-mac/Sources/Diagnostics.swift" "$ROOT/desktop-mac/tests/DiagnosticsTests.swift" -o "$TESTDIR/diagnostics"
"$TESTDIR/diagnostics"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/PlaybackRetryTests.swift" -o "$TESTDIR/retry"
"$TESTDIR/retry"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/ImageCacheTests.swift" -o "$TESTDIR/images"
"$TESTDIR/images"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/PlaybackSystemTests.swift" -o "$TESTDIR/playback-system"
"$TESTDIR/playback-system"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/FollowTests.swift" -o "$TESTDIR/follow"
"$TESTDIR/follow"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/UpdateInstallerTests.swift" -o "$TESTDIR/update-installer"
"$TESTDIR/update-installer"
swiftc -disable-sandbox -parse-as-library "$ROOT/desktop-mac/Sources/SearchHistory.swift" "$ROOT/desktop-mac/tests/SearchHistoryTests.swift" -o "$TESTDIR/search-history"
"$TESTDIR/search-history"
swiftc -disable-sandbox -parse-as-library "$ROOT/desktop-mac/Sources/DanmakuSettings.swift" "$ROOT/desktop-mac/tests/DanmakuSettingsTests.swift" -o "$TESTDIR/danmaku-settings"
"$TESTDIR/danmaku-settings"
swiftc -disable-sandbox -parse-as-library "${SOURCES[@]}" "$ROOT/desktop-mac/tests/CommentThreadTests.swift" -o "$TESTDIR/comment-thread"
"$TESTDIR/comment-thread"
