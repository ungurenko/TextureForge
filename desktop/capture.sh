#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
OUT="${1:?Usage: capture.sh OUTPUT_DIRECTORY}"
mkdir -p "$HERE/.build" "$OUT"
if [ "${TF_CAPTURE_VFX:-0}" = "1" ] && [ ! -f "$HERE/.build/VFXSwatches/ice_orb.png" ]; then
  "$HERE/preview.sh" >/dev/null
  "$HERE/.build/tf-vfx-preview" --catalog "$ROOT" --out "$HERE/.build/VFXSwatches"
fi
sources=()
for file in "$HERE"/Sources/*.swift; do
  sources+=("$file")
done
swiftc -j 4 -D CAPTURE -swift-version 5 -O -parse-as-library "${sources[@]}" "$HERE/Tests/Capture.swift" -o "$HERE/.build/capture" -framework SwiftUI -framework AppKit -framework SceneKit
TEXTUREFORGE_CAPTURE_ROOT="$ROOT" "$HERE/.build/capture" --capture "$(cd "$OUT" && pwd)"
