#!/bin/sh
set -eu
root=$(cd "$(dirname "$(realpath "$0")")/.." && pwd)
export TEXTUREFORGE_ROOT="$root"
if [ "${1:-}" = combat ]; then
    shift
    exec python3 -B "$root/integrations/mcp/textureforge_combat.py" "$@"
fi
if [ "${1:-}" = vfx ] && [ "${2:-}" = preview ]; then
    shift 2
    if [ ! -x "$root/bin/tf-vfx-preview" ]; then
        printf '%s\n' '{"error":"Frame rendering requires the macOS Metal preview helper. VFX export is available without Metal."}' >&2
        exit 2
    fi
    exec "$root/bin/tf-vfx-preview" "$@"
fi
if [ -z "${TEXTUREFORGE_BLENDER:-}" ] && command -v blender >/dev/null 2>&1; then
    export TEXTUREFORGE_BLENDER="$(command -v blender)"
fi
for arg in "$@"; do
    if [ "$arg" = "--serial" ]; then export BLOOD_THREADS=1; fi
done
exec "$root/bin/forge" "$@"
