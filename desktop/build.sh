#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BUILD="$HERE/.build"
APP="$BUILD/TextureForge.app"
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD/TextureForge.iconset"
swiftc -j 4 -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -O -parse-as-library "$HERE"/Sources/*.swift -o "$APP/Contents/MacOS/TextureForge" -framework SwiftUI -framework AppKit -framework SceneKit -framework MetalKit
ENGINE="$APP/Contents/Resources/Engine"
mkdir -p "$ENGINE/bin"
"$HERE/preview.sh" >/dev/null
cp "$BUILD/tf-vfx-preview" "$HERE/Resources/VFX.metal" "$ENGINE/bin/"
# Render catalogue previews from the same recipe bundles and Metal shader.
# All paths below are local build products, never user export directories.
rm -rf "$BUILD/VFXSwatches" "$ENGINE/VFXSwatches" "$ENGINE/vfx/presets"
"$BUILD/tf-vfx-preview" --catalog "$ROOT" --out "$BUILD/VFXSwatches"
cp -R "$BUILD/VFXSwatches" "$ENGINE/"
rm -rf "$ENGINE/compositions"
mkdir -p "$ENGINE/vfx/presets" "$ENGINE/compositions"
mkdir -p "$ENGINE/combat"
motion_root="${TF_MOTIONFORGE_ROOT:-$ROOT/../MotionForge}"
if [[ -x "$motion_root/bin/motionforge" && -f "$motion_root/LICENSE" ]]; then
    cp "$motion_root/bin/motionforge" "$ENGINE/bin/"
    cp "$motion_root/LICENSE" "$ENGINE/LICENSE-MotionForge.txt"
elif [[ -e "$ENGINE/bin/motionforge" ]]; then
    # Do not silently ship a cached build of an optional tool.
    rm -f "$ENGINE/bin/motionforge" "$ENGINE/LICENSE-MotionForge.txt"
fi
cp "$ROOT"/combat/*.json "$ENGINE/combat/"
cp "$ROOT"/compositions/*.json "$ENGINE/compositions/"
cp "$ROOT"/vfx/presets/*.json "$ENGINE/vfx/presets/"
cp "$ROOT/LICENSE" "$ROOT/LICENSE-Blood.txt" "$APP/Contents/Resources/Engine/"
cp -R "$HERE"/Resources/*.lproj "$APP/Contents/Resources/"
cp -R "$ROOT/locales" "$APP/Contents/Resources/Engine/"
cp -R "$HERE/Resources/Swatches" "$APP/Contents/Resources/Engine/"
cp -R "$ROOT/families" "$APP/Contents/Resources/Engine/"
BLENDER="$APP/Contents/Resources/Engine/integrations/blender"
mkdir -p "$APP/Contents/Resources/Engine/studio" "$BLENDER/textureforge_blender"
cp "$ROOT/studio/atelier.json" "$ROOT/studio/atelier.obj" "$APP/Contents/Resources/Engine/studio/"
cp "$ROOT"/integrations/blender/*.py "$BLENDER/"
cp "$ROOT"/integrations/blender/textureforge_blender/{*.py,COPYING,blender_manifest.toml} "$BLENDER/textureforge_blender/"
KIT="$APP/Contents/Resources/Engine/integrations/unity"
mkdir -p "$KIT/Editor" "$KIT/Shaders" "$APP/Contents/Resources/Engine/integrations/mcp"
cp "$ROOT"/integrations/mcp/textureforge*.py "$APP/Contents/Resources/Engine/integrations/mcp/"
cp "$ROOT/integrations/unity/TextureForgeImporter.cs" "$KIT/Editor/"
if [ -f "$ROOT/integrations/unity/TextureForgeKits.cs" ]; then
  cp "$ROOT/integrations/unity/TextureForgeKits.cs" "$KIT/Editor/"
fi
cp "$ROOT/LICENSE" "$KIT/Shaders/TextureForgeLicense.txt"
rm -rf "$KIT/VFX"
cp -R "$ROOT/integrations/unity/VFX" "$KIT/"
cp "$ROOT/LICENSE" "$KIT/VFX/TextureForgeLicense.txt"
cp "$ROOT"/integrations/unity/Shaders/*.{json,shader,hlsl} "$KIT/Shaders/"
for file in forge textureforge tf-metal; do
  cp "$ROOT/bin/$file" "$APP/Contents/Resources/Engine/bin/$file"
done
mkdir -p "$APP/Contents/Resources/Engine/presets"
cp "$ROOT"/presets/*.json "$APP/Contents/Resources/Engine/presets/"
swift "$HERE/Icon.swift" "$BUILD/icon.png"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$BUILD/icon.png" --out "$BUILD/TextureForge.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$BUILD/icon.png" --out "$BUILD/TextureForge.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$BUILD/TextureForge.iconset" -o "$APP/Contents/Resources/TextureForge.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleExecutable</key><string>TextureForge</string>
<key>CFBundleIdentifier</key><string>ru.ungurenko.textureforge</string>
<key>CFBundleName</key><string>TextureForge</string>
<key>CFBundleDisplayName</key><string>TextureForge</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.0</string>
<key>CFBundleVersion</key><string>11</string>
<key>CFBundleIconFile</key><string>TextureForge</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>TextureForge Project</string>
<key>CFBundleTypeRole</key><string>Editor</string>
<key>LSItemContentTypes</key><array><string>ru.ungurenko.textureforge.project</string></array>
</dict></array>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>ru.ungurenko.textureforge.project</string>
<key>UTTypeDescription</key><string>TextureForge Project</string>
<key>UTTypeConformsTo</key><array><string>public.json</string></array>
<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>textureforge</string></array></dict>
</dict></array>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null
echo "$APP"
