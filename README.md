<div align="center">

# TextureForge

**Design a surface once. Export a matching set of game textures from one editable recipe.**

![Version](https://img.shields.io/badge/version-0.1.0-146b62)
![Blood](https://img.shields.io/badge/Blood-0.0.25-9a3647)
![Platform](https://img.shields.io/badge/macOS-Apple_Silicon-303943)
![Presets](https://img.shields.io/badge/presets-52-b57c2c)

[Download](https://github.com/ungurenko/TextureForge/releases/tag/v0.1.0) · [Material gallery](docs/catalog.png) · [First recipe](#first-recipe) · [Agent guide](#agent-guide)

<img src="docs/scales.png" width="24%" alt="Overlapping teal dragon scales"><img src="docs/enchanted_steel.png" width="24%" alt="Blue engraving on polished steel"><img src="docs/marble.png" width="24%" alt="White marble with gray veins"><img src="docs/walnut.png" width="24%" alt="Warm walnut grain">

*Dragon scales, enchanted steel, marble and walnut. Rendered in Blender under the same studio light.*

</div>

## 🎯 What is TextureForge?

Imagine a polished breastplate with a line cut through the finish. You want the groove to catch the light, expose a different color and feel rougher than the surrounding metal. Painting those changes on separate images makes it easy for the details to drift apart.

TextureForge builds the surface in layers and derives maps for physically based rendering (PBR) from that shared description. Change the engraving once and regenerate the set. Keep the recipe and seed to revisit the same design later.

![TextureForge on macOS with the material library, a gold engraving on a sphere and the surface inspector](docs/editor.png)

The **macOS editor and preset names are in Russian** in this release. The command line uses English identifiers. Generation runs locally without a model, account or API key.

## 🚀 Get started

### Download the Mac app

1. Download [TextureForge 0.1.0 for Apple Silicon](https://github.com/ungurenko/TextureForge/releases/download/v0.1.0/TextureForge-0.1.0-macOS-arm64.zip), unzip it and move **TextureForge.app** to Applications.
2. Choose a preset in **Библиотека** (Library). Adjust **Шероховатость** (Roughness), rotate the preview and click **Экспорт** (Export) to write the maps to a new folder.

The build targets macOS 15 or later on Apple Silicon. It is locally signed and has not been notarized by Apple. macOS may block the downloaded app. You can also build from source. [SHA-256 checksums](https://github.com/ungurenko/TextureForge/releases/download/v0.1.0/SHA256SUMS) are available for both ZIP files.

### Build the CLI

Install [anomalyco/blood 0.0.25](https://github.com/anomalyco/blood/tree/v0.0.25) and the Xcode Command Line Tools. Make sure `blood version` reports `0.0.25`. The first build may fetch the pinned image and noise packages.

```sh
git clone --branch v0.1.0 https://github.com/ungurenko/TextureForge.git && cd TextureForge
./build.sh && ./bin/textureforge doctor
```

Generate your first material, then open the preview.

```sh
./bin/textureforge generate --material dragon_scales --seed 42 --size 512 --out work/dragon
open work/dragon/preview.png
```

<details>
<summary>🛠 Build and run the native editor</summary>

Run these commands from the repository root after building the CLI.

```sh
./desktop/build.sh
open desktop/.build/TextureForge.app
```

The build bundles the engine and preset library. Run the desktop build again after changing either one. These instructions were tested on Apple Silicon. Other platforms are unverified.

</details>

## ✨ What you can make

| Feature | What you get |
|---|---|
| 🎨 [52 presets](presets) | Start with metal, leather, fabric, stone, wood, terrain, scales, skin, eyes or hair. |
| 🧩 [Layers and masks](graph.blood) | Confine patina to pits, add scratches or place a glow inside a motif. |
| 🎲 [Material families](families) | Generate related surfaces together, or make variations using consecutive seeds. |
| 🗺️ [Map export](render.blood) | Export 16-bit height, OpenGL or DirectX normals, packed metallic and smoothness, and more. |
| 🪡 [Image processing](processing.blood) | Adjust a source image, blend opposite edges, inspect seams or build a padded atlas. |
| 🔍 [Quality reports](quality.blood) | Check for clipping, invalid values and suspicious repetition before reviewing a real render. |

<a id="first-recipe"></a>
## 🧪 Your first recipe

Save this as `bronze.json`. It inherits the [bronze preset](presets/bronze.json) and replaces its layers with a seeded scratch pass.

```json
{
  "version": 1,
  "extends": "bronze",
  "name": "Workshop bronze",
  "seed": 48291,
  "roughness": 0.38,
  "layers": [
    { "id": "wear", "type": "scratches", "color": "#c18a57", "opacity": 0.24, "seed": 132 }
  ]
}
```

```sh
./bin/textureforge render --recipe bronze.json --size 512 --out work/bronze
./bin/textureforge variations --recipe bronze.json --count 4 --out work/variants
```

Try changing only `opacity` and rendering to a fresh directory. Compare the base color, roughness and normal maps. The layer seed keeps the scratches in place.

For a more involved example, [imperial.json](recipes/imperial.json) multiplies two noise fields into a patina mask. Inspect that mask with `--cache work/cache --node patina` on a render. Look for `node.png` in the output.

## 📦 Use the maps

A full export writes **16 maps and a preview**, plus the resolved `recipe.json` and `quality.json`. Treat color and emission as sRGB. Treat normals, height, roughness and other data maps as linear. Thickness, cavity and occlusion derived from a height field are approximations. Inspect the material on your own geometry.

- **Blender 5.3+** · Install the [Blender extension ZIP](https://github.com/ungurenko/TextureForge/releases/download/v0.1.0/TextureForge-Blender-0.1.0.zip) from disk. Select a UV-mapped mesh, open the TextureForge sidebar and choose the export folder. You can restore the original assignments or bake [geometry masks](integrations/blender/textureforge_blender/masks.py).
- **Unity URP 17.x** · Copy [TextureForgeImporter.cs](integrations/unity/TextureForgeImporter.cs) into an Editor folder. Choose **Tools → TextureForge → Import** and a quality profile. Keep the default OpenGL normals. Give each material a separate destination under Assets. Reimporting updates files in place.

## ⌨️ CLI cookbook

Run commands from the repository root. Each export needs a new or empty destination.

| Goal | Command |
|---|---|
| Discover preset IDs | `./bin/textureforge list` |
| List procedural patterns | `./bin/textureforge patterns` |
| Preview a sphere in Blender | `./bin/textureforge preview --material marble --mesh sphere --light studio --size 512 --seed 42 --out work/marble` |
| Export a Unity set | `./bin/textureforge export --recipe recipes/imperial.json --target unity --out work/armor` |
| Generate a family | `./bin/textureforge family --family order --rarity relic --size 512 --out work/order` |
| Inspect an image | `./bin/textureforge analyze --input work/dragon/basecolor.png` |
| Build a local gallery | `./gallery.sh` (requires Node.js and Swift) |

<a id="agent-guide"></a>
## 🤖 For developers and AI agents

```mermaid
flowchart LR
  A[SwiftUI editor] --> B[Blood CLI]
  C[Scripts or MCP host] --> B
  B --> D[Recipe and preset resolution]
  D --> E[Noise, patterns and layer graph]
  E --> F[Surface samples]
  F --> G[Map export]
  F --> H[Optional Metal normals]
  H --> G
  G --> I[Blender or Unity]
```

| Entry point | Responsibility |
|---|---|
| [main.blood](main.blood) · [recipe.blood](recipe.blood) | CLI, validation, batch control and recipe schema |
| [surface.blood](surface.blood) · [graph.blood](graph.blood) · [cache.blood](cache.blood) | Surface generation, ordered mask dependencies and cached node results |
| [gpu/Normals.swift](gpu/Normals.swift) | Experimental Metal normal calculation with `--backend metal`. Other passes run on the CPU. |
| [desktop](desktop) | SwiftUI and SceneKit editor, project files and export jobs |
| [MCP adapter](integrations/mcp/textureforge.py) | Extension for an existing Game Assets MCP host. Its catalog, job system and registry are external dependencies. For standalone automation, call the CLI directly. |

**Automation contract**

- Run `doctor`, then `list`. Use the wrapper in `bin/textureforge` so the engine can locate its resources.
- Pass arguments as an array. Read JSON from stdout and progress from stderr. Check the exit code before reading results. Treat interrupted exports as incomplete.
- Start at 256 or 512 pixels. Supported square sizes range from 32 to 8192. Large jobs can require several gigabytes of memory.
- Keep the recipe, seed, source files, command flags, backend and version together. Input paths can appear in `sources.json`. Review that file before sharing an export.

<details>
<summary>🧰 Run the checks</summary>

```sh
blood --frozen test
./desktop/check.sh
python3 -m venv .venv
.venv/bin/python -m pip install numpy pillow
.venv/bin/python tests/check.py --metal
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P integrations/blender/tests/check.py
```

The Python checks read the exported files independently. They verify map dimensions, normal conventions, 16-bit height, packed channels, recipe replay and CPU/Metal agreement. Omit `--metal` for CPU-only checks.

</details>

## ❓ FAQ

**Do I need Blender to generate textures?**
The CLI and editor generate maps on their own. Mesh previews use Blender. Put `blender` on your PATH or set `TEXTUREFORGE_BLENDER` to the executable path.

**Can I tile every preset?**
Eyes and hair cards use dedicated UV layouts. For repeating surfaces, check the seam report and inspect several tiles at gameplay distance.

**Where can I report a problem?**
[Open an issue](https://github.com/ungurenko/TextureForge/issues) with your version, a minimal recipe, the command and the expected result. Remove private input paths and artwork first.

## 📄 Licensing

The [Blood MIT notice](LICENSE-Blood.txt) covers Blood. The [Blender extension](integrations/blender/textureforge_blender/blender_manifest.toml) uses [GPL-3.0-or-later](integrations/blender/textureforge_blender/COPYING). No general open-source license has been granted for the remaining TextureForge code.
