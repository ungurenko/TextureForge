#!/bin/bash
# Keep isolated editor imports, render evidence and logs outside any game project.
set -euo pipefail
cd "$(dirname "$0")/../.."
editor="${UNITY_EDITOR:-/Applications/Unity/Hub/Editor/6000.7.1f1/Unity.app/Contents/MacOS/Unity}"
[[ -x "$editor" ]] || { echo "Set UNITY_EDITOR to the Unity 6 editor executable." >&2; exit 1; }
[[ -x bin/textureforge ]] || { echo "Build TextureForge first with ./build.sh" >&2; exit 1; }
mkdir -p work
export TF_LAB
TF_LAB="$(mktemp -d "$(pwd -P)/work/vfx-unity.XXXXXXXX")"
project="$TF_LAB/Unity"
printf 'Test output %s\n' "$TF_LAB"
mkdir -p "$project/Assets/TextureForge" "$project/Assets/Editor" "$project/Packages" "$project/ProjectSettings"
cp -R integrations/unity/VFX "$project/Assets/TextureForge/"
cp tests/unity-vfx/VfxChecks.cs tests/unity-vfx/VfxPlayChecks.cs "$project/Assets/Editor/"
printf 'm_EditorVersion: %s\n' "${UNITY_VERSION:-6000.7.1f1}" > "$project/ProjectSettings/ProjectVersion.txt"
cat > "$project/Packages/manifest.json" <<JSON
{
  "dependencies": {
    "com.unity.render-pipelines.universal": "${URP_VERSION:-17.7.0}",
    "com.unity.modules.imageconversion": "1.0.0",
    "com.unity.modules.jsonserialize": "1.0.0"
  }
}
JSON

mkdir -p "$project/Assets/Exports"
for preset in vfx/presets/*.json; do
    id="$(basename "$preset" .json)"
    bin/textureforge vfx export --preset "$id" --out "$project/Assets/Exports/$id"
done > "$TF_LAB/exports.log"
for tier in mobile low medium cinematic; do
    bin/textureforge vfx export --preset ice_orb --quality "$tier" --out "$project/Assets/Exports/ice_orb-$tier"
done >> "$TF_LAB/exports.log"

mkdir -p "$project/Assets/Compositions"
if [[ "${TF_CHECK_IMPACT:-0}" == 1 ]]; then
    bin/textureforge combat bake --recipe combat/impact.json > "$project/Assets/Impact.json"
fi
bin/textureforge combat bake --recipe combat/director.json > "$project/Assets/Director.json"
bin/textureforge combat bake --recipe combat/tempest.json > "$project/Assets/Tempest.json"
bin/textureforge combat bake --recipe combat/storm.json > "$project/Assets/Storm.json"
for recipe in compositions/*.json; do
    bin/textureforge compose export --recipe "$recipe" --out "$project/Assets/Compositions/$(basename "$recipe" .json)"
done >> "$TF_LAB/exports.log"

function run_unity_check() {
    local method="$1" log="$TF_LAB/$1.log"
    shift
    if ! "$editor" -batchmode "$@" -projectPath "$project" -executeMethod "$method" -logFile "$log"; then
        tail -n 50 "$log" >&2
        exit 1
    fi
    if grep -Eq '(^Shader error|error CS[0-9]+|^[A-Za-z.]+Exception:)' "$log"; then
        grep -E '(^Shader error|error CS[0-9]+|^[A-Za-z.]+Exception:)' "$log" >&2
        exit 1
    fi
    if [[ "$method" != VfxChecks.Prepare ]]; then
        grep '^TF_PASS' "$log" >/dev/null || { tail -n 50 "$log" >&2; exit 1; }
        grep -E '^TF_(PASS|COST|COLOR|COMPILED)' "$log"
    fi
}

# Render using the graphics device and run Play mode with a fixed time step.
run_unity_check VfxChecks.Prepare -quit
run_unity_check VfxChecks.Composer -quit
run_unity_check VfxChecks.Run -quit
run_unity_check VfxChecks.Orb -quit
if [[ "${TF_CHECK_COMPILERS:-0}" == 1 ]]; then
    run_unity_check VfxChecks.Compile -quit
fi
run_unity_check VfxPlayChecks.Run

# Only this script's newly created, successful test project is disposable.
# Keep the fixture metadata, editor logs and all rendered PNGs.
if [[ "${TF_KEEP_PROJECT:-0}" != 1 ]]; then
    rm -rf "$project"
fi
printf 'Inspect %s/renders/\n' "$TF_LAB"
