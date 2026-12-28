#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
mkdir -p "$HERE/.build"
swiftc -D CAPTURE -swift-version 5 -O -parse-as-library "$HERE"/Sources/*.swift "$HERE/Tests/Checks.swift" -o "$HERE/.build/checks" -framework SwiftUI -framework AppKit -framework SceneKit
TEXTUREFORGE_CAPTURE_ROOT="$ROOT" "$HERE/.build/checks"
