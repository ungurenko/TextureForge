#!/bin/bash
# Keep all generated projects and screenshots outside the user's Unity project.
set -euo pipefail
cd "$(dirname "$0")/../.."
editor="${UNITY_EDITOR:-/Applications/Unity/Hub/Editor/6000.7.1f1/Unity.app/Contents/MacOS/Unity}"
[[ -x "$editor" ]] || { echo "Set UNITY_EDITOR to the Unity 6 editor executable." >&2; exit 1; }
[[ -x bin/textureforge ]] || { echo "Build TextureForge first with ./build.sh" >&2; exit 1; }
mkdir -p work
export TF_LAB
TF_LAB="$(mktemp -d "$(pwd -P)/work/shaders.XXXXXXXX")"
project="$TF_LAB/Unity"
kit="$project/Assets/TextureForge"
echo "Test output: $TF_LAB"
mkdir -p "$kit/Editor" "$project/Packages" "$project/ProjectSettings"
cp integrations/unity/TextureForgeImporter.cs integrations/unity/TextureForgeKits.cs tests/unity/ShaderChecks.cs "$kit/Editor/"
cp -R integrations/unity/Shaders "$kit/"
printf 'm_EditorVersion: %s\n' "${UNITY_VERSION:-6000.7.1f1}" > "$project/ProjectSettings/ProjectVersion.txt"
cat > "$project/Packages/manifest.json" <<JSON
{
  "dependencies": {
    "com.unity.render-pipelines.universal": "${URP_VERSION:-17.7.0}",
    "com.unity.modules.physics": "1.0.0",
    "com.unity.modules.imageconversion": "1.0.0",
    "com.unity.modules.animation": "1.0.0"
  }
}
JSON
bin/textureforge studio --kit studio/atelier.json --variant all --size 256 --out "$TF_LAB/outfit"
python3 tests/shaders.py --fixtures "$TF_LAB/fixtures"
# Use a graphics device. -nographics cannot validate Metal shader variants.
for entry in Prepare Run; do
    log="$TF_LAB/$entry.log"
    if ! "$editor" -batchmode -quit -projectPath "$project" -executeMethod "ShaderChecks.$entry" -logFile "$log"; then
        tail -n 50 "$log" >&2
        exit 1
    fi
done
grep '^TF_PASS' "$TF_LAB/Run.log"
echo "Compare $TF_LAB/renders/*-lit.png with *-High.png"
