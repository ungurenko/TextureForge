#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
OUT="${1:?Usage: capture.sh OUTPUT_DIRECTORY}"
mkdir -p "$HERE/.build" "$OUT"
sources=()
for file in "$HERE"/Sources/*.swift; do
  sources+=("$file")
done
swiftc -j 4 -D CAPTURE -swift-version 5 -O -parse-as-library "${sources[@]}" "$HERE/Tests/Capture.swift" -o "$HERE/.build/capture" -framework SwiftUI -framework AppKit -framework SceneKit
TEXTUREFORGE_CAPTURE_ROOT="$ROOT" "$HERE/.build/capture" --capture "$(cd "$OUT" && pwd)"
