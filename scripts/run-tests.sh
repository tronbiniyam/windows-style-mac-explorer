#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
TMP_BIN="$(mktemp -t FileExplorerFeatureTests)"
TMP_MAIN="$(mktemp -t FileExplorerNoMain).swift"
trap 'rm -f "$TMP_BIN" "$TMP_MAIN"' EXIT

grep -v "@main" "$ROOT/Sources/FileExplorer/FileExplorer.swift" > "$TMP_MAIN"

OTHER_SOURCES=()
for f in "$ROOT"/Sources/FileExplorer/*.swift; do
    if [[ "$(basename "$f")" != "FileExplorer.swift" ]]; then
        OTHER_SOURCES+=("$f")
    fi
done

swiftc -parse-as-library -target "${ARCH}-apple-macosx13.0" -sdk "$SDK_PATH" \
    "${OTHER_SOURCES[@]}" \
    "$TMP_MAIN" \
    "$ROOT/Tests/run_feature_tests.swift" \
    -o "$TMP_BIN"

"$TMP_BIN"
