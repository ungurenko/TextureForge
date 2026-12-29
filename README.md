<div align="center">

# TextureForge

**Design a surface once. Export a matching set of game textures from one editable recipe.**

[![License: MIT](https://img.shields.io/badge/license-MIT-146b62)](LICENSE)
![Version](https://img.shields.io/badge/version-0.1.0-146b62)
![Blood](https://img.shields.io/badge/Blood-0.0.25-9a3647)
![Platform](https://img.shields.io/badge/macOS-Apple_Silicon-303943)
![Presets](https://img.shields.io/badge/presets-52-b57c2c)

[Install with an agent](#agent-install) · [Build the bilingual app](#build-the-cli-and-editor) · [Original release](https://github.com/ungurenko/TextureForge/releases/tag/v0.1.0) · [Material gallery](docs/catalog.png) · [First recipe](#first-recipe) · [Agent guide](#agent-guide)

<img src="docs/scales.png" width="24%" alt="Overlapping teal dragon scales"><img src="docs/enchanted_steel.png" width="24%" alt="Blue engraving on polished steel"><img src="docs/marble.png" width="24%" alt="White marble with gray veins"><img src="docs/walnut.png" width="24%" alt="Warm walnut grain">

*Dragon scales, enchanted steel, marble and walnut. Rendered in Blender under the same studio light.*

</div>

<a id="agent-install"></a>
## 🤖 Install with your AI agent

Copy this entire prompt into a coding agent with terminal access on your Mac. It will install the editor and CLI, make a sample material and check the exported maps. Replace “teal dragon scales” with your own idea if you like.

```text
Install the bilingual version of TextureForge on my Mac and create a material for me.
My first material is teal dragon scales with a subtle metallic finish.

1. Check for Apple Silicon and macOS 15 or newer. If unsupported, explain the
   limitation and stop. Check Git, Swift and the Xcode Command Line Tools.
   Ask me only when a system dialog or administrator approval is required.
2. Build from the main branch of https://github.com/ungurenko/TextureForge.
   Use a new user-owned folder or a verified clean checkout. Read README.md
   and package.blood. Check for locales/en.json and record the commit ID.
   Preserve existing installs and projects.
3. Use anomalyco/blood 0.0.25. If missing, get the macOS ARM64 archive from
   https://github.com/anomalyco/blood/releases/tag/v0.0.25 and verify it against
   SHA256SUMS.txt. Install it locally without replacing other compiler versions.
4. From the repository root, run ./build.sh, blood --frozen test and
   ./desktop/build.sh. Install the built app from desktop/.build/TextureForge.app
   in ~/Applications. Link the absolute path of bin/textureforge into ~/.local/bin
   if available. Keep the checkout in place. Run ./bin/textureforge doctor and
   ./bin/textureforge list. Resolve build errors before continuing.
5. Choose the closest preset and create three 512 px variations in a fresh folder.
   For the default request, run this from the repository root with a new OUT path:
   ./bin/textureforge variations --material dragon_scales --language en --seed 42 --size 512 --count 3 --out "$OUT"
   Inspect each preview.png and quality.json. If you can view images, tell me
   which variant fits best and why. Otherwise show me the three files to choose.
6. Render the selected recipe.json at 2048 px to a new folder using
   ./bin/textureforge render --recipe "$RECIPE" --size 2048 --out "$FINAL"
   Verify the base color, normal, roughness, metallic and height PNGs. Show me
   the final preview and give me the app, CLI, recipe and export paths, plus
   one exact command to reproduce the result. Use this local CLI for future
   material requests in this project. Keep the files local.
7. If Blender or Unity is present, explain which integration is available.
   Ask before changing an existing scene, game project or editor installation.
```

## 🎯 What is TextureForge?

Imagine a polished breastplate with a line cut through the finish. You want the groove to catch the light, expose a different color and feel rougher than the surrounding metal. Painting those changes on separate images makes it easy for the details to drift apart.

TextureForge builds the surface in layers and derives maps for physically based rendering (PBR) from that shared description. Change the engraving once and regenerate the set. Keep the recipe and seed to revisit the same design later.

![TextureForge on macOS with the material library, a gold engraving on a sphere and the surface inspector](docs/editor.png)

The editor supports **English and Russian**. Generation runs locally without a model, account or API key.

### Choose a language

Build from [the current source](#build-the-cli-and-editor) for the bilingual editor. Click the **globe** at the bottom right or open **TextureForge → Language**. Choose **English**, **Русский** or **System Default**. The editor switches immediately and remembers your choice. System Default uses Russian if it is your primary language and English otherwise. macOS controls in system dialogs may follow the system language.

Search the library in either language, even after switching. All 52 presets have English names and descriptions. Changing the language keeps your own material names, favorites, edits and undo history intact.

## 🚀 Get started

### Download the original Mac app

The **v0.1.0 ZIP** contains the original Russian interface. For English, [build the editor from source](#build-the-cli-and-editor) or use the [agent prompt](#agent-install).

1. Download [TextureForge 0.1.0 for Apple Silicon](https://github.com/ungurenko/TextureForge/releases/download/v0.1.0/TextureForge-0.1.0-macOS-arm64.zip), unzip it and move **TextureForge.app** to Applications.
2. Choose a preset in **Библиотека** (Library). Adjust **Шероховатость** (Roughness), rotate the preview and click **Экспорт** (Export) to write the maps to a new folder.

The build targets macOS 15 or later on Apple Silicon. It is locally signed and has not been notarized by Apple. macOS may block the downloaded app. You can also build from source. [SHA-256 checksums](https://github.com/ungurenko/TextureForge/releases/download/v0.1.0/SHA256SUMS) are available for both ZIP files.

### Build the CLI and editor

Install [anomalyco/blood 0.0.25](https://github.com/anomalyco/blood/tree/v0.0.25) and the Xcode Command Line Tools. Make sure `blood version` reports `0.0.25`. The first build may fetch the pinned image and noise packages.

```sh
git clone --branch main https://github.com/ungurenko/TextureForge.git && cd TextureForge
./build.sh && ./bin/textureforge doctor
```

Generate your first material, then open the preview.

```sh
./bin/textureforge generate --material dragon_scales --language en --seed 42 --size 512 --out work/dragon
open work/dragon/preview.png
```

To open the bilingual editor, run these commands from the repository root after building the CLI.

```sh
./desktop/build.sh
open desktop/.build/TextureForge.app
```

The build bundles the engine and preset library. Run the desktop build again after changing either one. These instructions were tested on Apple Silicon. Other platforms are unverified.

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

Use `--language en` or `--language ru` for built-in preset names, descriptions and material family text. Set `TEXTUREFORGE_LANGUAGE=en` to make English the CLI default. A command-line flag overrides this setting. With neither set, the CLI keeps the original Russian metadata. IDs, file names, map pixels and text in custom recipes stay the same.

The Game Assets MCP adapter accepts `language` (`en` or `ru`) in `textureforge_schema`, `textureforge_generate`, `textureforge_variations` and `textureforge_family`. For example, call `textureforge_generate` with `{"material":"silver","language":"en","size":512}` to register Polished Silver.

| Goal | Command |
|---|---|
| Discover preset IDs | `./bin/textureforge list` |
| List procedural patterns | `./bin/textureforge patterns` |
| Preview a sphere in Blender | `./bin/textureforge preview --material marble --mesh sphere --light studio --size 512 --seed 42 --out work/marble` |
| Export a Unity set | `./bin/textureforge export --recipe recipes/imperial.json --target unity --out work/armor` |
| Generate a family | `./bin/textureforge family --family order --rarity relic --size 512 --out work/order` |
| Inspect an image | `./bin/textureforge analyze --input work/dragon/basecolor.png` |
| Build a local gallery | `./gallery.sh Library en` or `./gallery.sh Library-ru ru` (requires Node.js and Swift) |

<a id="agent-guide"></a>
## Metal acceleration in the source build

Build the current source to use this feature. The original 0.1.0 release archive only accelerates normal maps. Run `bin/textureforge doctor` to check the GPU. Use the editor menu or pass `--backend auto`, `--backend cpu` or `--backend metal` to the CLI. An explicit Metal request fails if the adapter cannot run.

```sh
bin/textureforge benchmark --material silver --size 4096 --backend metal --out ./silver-gpu
```

Auto selects Metal for single materials starting at 1024 px, batches of four starting at 512 px and batches of sixteen starting at 256 px. Small single previews use Blood on CPU. Metal computes the procedural surface, layer graph and masks, then writes map channels in 512-row strips with overlapping borders. It also handles color adjustment, seamless blending, morphology, edge detection, distance fields and blur. Blood handles I/O, explicit node caches, atlas layout, UV padding, lighting removal and quality reports. The adapter compresses maps concurrently on CPU. PNG file sizes and rounding can differ between backends. Pin a backend for reproducible runs.

Read `metal.json` for actual device timings and `filter-metal.json` for separate image operations. Compare end-to-end times with `python3 benchmarks/metal.py results.jsonl` using a fresh filename. GPU timings exclude setup, compression and disk I/O. The Swift build embeds shader source, so no standalone Metal compiler is needed.

## 🤖 For developers and AI agents

```mermaid
flowchart LR
  A[SwiftUI editor] --> B[Blood CLI]
  C[Scripts or MCP host] --> B
  B --> D[Recipe and preset resolution]
  D --> E[Noise, patterns and layer graph]
  E --> F[Surface samples]
  F --> G[Map export]
  D --> H[Metal surfaces, masks and maps]
  H --> G
  G --> I[Blender or Unity]
```

| Entry point | Responsibility |
|---|---|
| [main.blood](main.blood) · [recipe.blood](recipe.blood) | CLI, validation, batch control and recipe schema |
| [surface.blood](surface.blood) · [graph.blood](graph.blood) · [cache.blood](cache.blood) | Surface generation, ordered mask dependencies and cached node results |
| [metal.blood](metal.blood) · [GPU kernels](gpu) | Blood validates and packs the recipe. Swift runs Metal compute and parallel PNG compression. |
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
python3 tests/languages.py
python3 -m venv .venv
.venv/bin/python -m pip install numpy pillow
.venv/bin/python tests/check.py --metal
.venv/bin/python tests/metal.py
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P integrations/blender/tests/check.py
```

The language checks compare all 52 presets in English and Russian, including every exported PNG. The Python checks read the exported files independently. They verify map dimensions, normal conventions, 16-bit height, packed channels, recipe replay and CPU/Metal agreement. Omit `--metal` for CPU-only checks.

</details>

## ❓ FAQ

**Do I need Blender to generate textures?**
The CLI and editor generate maps on their own. Mesh previews use Blender. Put `blender` on your PATH or set `TEXTUREFORGE_BLENDER` to the executable path.

**Can I tile every preset?**
Eyes and hair cards use dedicated UV layouts. For repeating surfaces, check the seam report and inspect several tiles at gameplay distance.

**Where can I report a problem?**
[Open an issue](https://github.com/ungurenko/TextureForge/issues) with your version, a minimal recipe, the command and the expected result. Remove private input paths and artwork first.

## 📄 Licensing

TextureForge, including version 0.1.0, is available under the [MIT License](LICENSE). Keep the copyright and permission notice with copies or substantial portions of the software.

Blood has its own [MIT notice](LICENSE-Blood.txt). The [Blender extension](integrations/blender/textureforge_blender/blender_manifest.toml) remains under [GPL-3.0-or-later](integrations/blender/textureforge_blender/COPYING).
