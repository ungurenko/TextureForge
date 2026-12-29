#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$HERE/.build"
BINARY="$HERE/.build/tf-vfx-preview-$$"
trap 'rm -f "$BINARY"' EXIT
swiftc -j 4 -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -parse-as-library -O \
  "$HERE"/Sources/VFX{Recipe,Renderer}.swift "$HERE/VFXPreview.swift" \
  -framework AppKit -framework Metal -o "$BINARY"
mv "$BINARY" "$HERE/.build/tf-vfx-preview"
echo "$HERE/.build/tf-vfx-preview"
