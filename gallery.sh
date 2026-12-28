#!/bin/bash
set -euo pipefail
dest="${1:-Library}"
cd "$(dirname "$0")"
mkdir "$dest"
swiftc -O ContactSheet.swift -o bin/sheet
node gallery.mjs "$dest"
for section in materials pattern noise; do bin/sheet "$dest" "$section"; done
