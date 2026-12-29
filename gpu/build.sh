#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
{
    echo 'let shaderSource = #"""'
    for name in Types Noise Surface LibraryLoom LibraryWild LibraryMineral Raster Maps Filter; do
        cat "gpu/$name.metal"
        echo
    done
    echo '"""#'
} > "$temp/Shaders.swift"
mkdir -p bin
swiftc -target "$(uname -m)-apple-macosx15.0" -O gpu/*.swift "$temp/Shaders.swift" -lz -o "$temp/tf-metal"
"$temp/tf-metal" check
mv "$temp/tf-metal" bin/tf-metal
