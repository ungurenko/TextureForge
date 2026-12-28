#!/bin/sh
set -eu
root=$(cd "$(dirname "$(realpath "$0")")/.." && pwd)
export TEXTUREFORGE_ROOT="$root"
if [ -z "${TEXTUREFORGE_BLENDER:-}" ] && command -v blender >/dev/null 2>&1; then
    export TEXTUREFORGE_BLENDER="$(command -v blender)"
fi
for arg in "$@"; do
    if [ "$arg" = "--serial" ]; then export BLOOD_THREADS=1; fi
done
exec "$root/bin/forge" "$@"
