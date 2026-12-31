#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
TMP_BIN="$(mktemp -t FileExplorerFeatureTests)"
TMP_MAIN="$(mktemp -t FileExplorerNoMain).swift"
trap 'rm -f "$TMP_BIN" "$TMP_MAIN"' EXIT

grep -v "@main" "$ROOT/Sources/FileExplorer/FileExplorer.swift" > "$TMP_MAIN"

swiftc -parse-as-library -target "${ARCH}-apple-macosx13.0" -sdk "$SDK_PATH" \
    "$ROOT/Sources/FileExplorer/Models.swift" \
    "$ROOT/Sources/FileExplorer/DirectoryWatcher.swift" \
    "$ROOT/Sources/FileExplorer/ExplorerState.swift" \
    "$ROOT/Sources/FileExplorer/FolderTree.swift" \
    "$ROOT/Sources/FileExplorer/NativeMenus.swift" \
    "$ROOT/Sources/FileExplorer/RibbonAndBars.swift" \
    "$ROOT/Sources/FileExplorer/ContentViews.swift" \
    "$ROOT/Sources/FileExplorer/Dialogs.swift" \
    "$TMP_MAIN" \
    "$ROOT/Tests/run_feature_tests.swift" \
    -o "$TMP_BIN"

"$TMP_BIN"

