#!/bin/bash
set -euo pipefail
dest="${1:-Library}"
language="${2:-${TEXTUREFORGE_LANGUAGE:-en}}"
case "$language" in en|ru) ;; *) echo "Use en or ru" >&2; exit 2 ;; esac
cd "$(dirname "$0")"
mkdir "$dest"
swiftc -O ContactSheet.swift -o bin/sheet
node gallery.mjs "$dest" "$language"
for section in materials pattern noise; do bin/sheet "$dest" "$section" "$language"; done
