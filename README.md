<div align="center">

# TextureForge

**Create game materials and hair cards on your Mac. Export matching textures, meshes and Unity shader settings from one editable recipe.**

[![License: MIT](https://img.shields.io/badge/license-MIT-146b62)](LICENSE)
![Version](https://img.shields.io/badge/version-0.3.0-146b62)
![Blood](https://img.shields.io/badge/Blood-0.0.25-9a3647)
![Platform](https://img.shields.io/badge/macOS-Apple_Silicon-303943)
![Presets](https://img.shields.io/badge/presets-57-b57c2c)

**[Download TextureForge 0.3.0 for Mac](https://github.com/ungurenko/TextureForge/releases/download/v0.3.0/TextureForge-0.3.0-macOS-arm64.zip)** · [Release notes](https://github.com/ungurenko/TextureForge/releases/tag/v0.3.0) · [Checksums](https://github.com/ungurenko/TextureForge/releases/download/v0.3.0/SHA256SUMS)

Apple Silicon · macOS 15+ · English and Russian · Metal GPU acceleration

**New in 0.3.0** · [Hair Studio](#hair-studio) · [17 Unity URP shader profiles](#unity-shaders) · [Download the Unity kit](https://github.com/ungurenko/TextureForge/releases/download/v0.3.0/TextureForge-0.3.0-Unity-URP.zip)

[Install with an agent](#agent-install) · [Material gallery](docs/catalog.png) · [Hair Studio](docs/HairStudio.md) · [Unity shaders](integrations/unity/README.md) · [First recipe](#first-recipe) · [Metal benchmarks](#metal) · [Build from source](#build-the-cli-and-editor) · [Agent guide](#agent-guide)

<img src="docs/scales.png" width="24%" alt="Overlapping teal dragon scales"><img src="docs/enchanted_steel.png" width="24%" alt="Blue engraving on polished steel"><img src="docs/marble.png" width="24%" alt="White marble with gray veins"><img src="docs/walnut.png" width="24%" alt="Warm walnut grain">

*Dragon scales, enchanted steel, marble and walnut. Rendered in Blender under the same studio light.*

</div>

## 🚀 Get started on Mac

1. [Download the Mac app](https://github.com/ungurenko/TextureForge/releases/download/v0.3.0/TextureForge-0.3.0-macOS-arm64.zip), unzip it and move **TextureForge.app** to Applications. The app includes the engine, command-line tools, 57 presets, Hair Studio and the Unity shader kit.
2. Open **TextureForge**. Use the globe at the bottom right to choose **English** or **Русский**. Leave the toolbar on **Auto** to let TextureForge choose between CPU and Metal.
3. Pick **Polished Silver** in the Library. Drag to rotate the sphere and adjust **Roughness** to see how the highlights change. Click **Export** and choose a folder for the maps and recipe.

The app targets Apple Silicon Macs running macOS 15 or later. It is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. You can also [build from source](#build-the-cli-and-editor). The prebuilt app needs no compiler, cloud account or API key.

<details>
<summary>Use the command line included in the Mac app</summary>

After installing in Applications, run these commands in Terminal. Choose a new output folder for each export.

```sh
TF="/Applications/TextureForge.app/Contents/Resources/Engine/bin/textureforge"
"$TF" doctor
"$TF" generate --material silver --language en --seed 42 --size 2048 --backend auto --out "$HOME/TextureForge-Silver"
open "$HOME/TextureForge-Silver/preview.png"
```

The `doctor` command reports the engine version and whether Metal is available. The generation result reports which backend actually ran.

</details>

<a id="agent-install"></a>
## 🤖 Install with your AI agent

Copy this prompt into a coding agent with terminal access on your Mac. Replace the first material with your own idea if you like.

```text
Install TextureForge 0.3.0 on my Mac and use it to create a material for me.
My first material is teal dragon scales with a subtle metallic finish.

1. Check for Apple Silicon and macOS 15 or newer. Preserve existing installs,
   projects and exports. If the Mac is unsupported, explain why and stop.
2. Get TextureForge-0.3.0-macOS-arm64.zip and SHA256SUMS from
   https://github.com/ungurenko/TextureForge/releases/tag/v0.3.0
   Verify the Mac ZIP against its SHA-256 entry before extracting it.
   Stop on a mismatch. The app is ad hoc signed and has no Apple notarization.
   Respect macOS protections. Ask me if a system dialog requires my input.
3. Install TextureForge.app in ~/Applications or reuse a verified 0.3.0 copy.
   Set TF to the absolute path of Contents/Resources/Engine/bin/textureforge
   inside that app. Run "$TF" doctor and "$TF" list. Confirm version 0.3.0
   and report Metal availability. The app includes the CLI and presets.
4. Choose the closest preset and create three variations in a fresh OUT folder.
   For the default request, run
   "$TF" variations --material dragon_scales --language en --seed 42 --size 512 --count 3 --out "$OUT"
   Inspect each preview.png and quality.json. If you can view images, tell me
   which variant fits best and why. Otherwise show me the three files to choose.
5. Set RECIPE to the selected recipe.json and FINAL to a fresh output folder.
   "$TF" render --recipe "$RECIPE" --size 2048 --backend auto --out "$FINAL"
   Verify the base color, normal, roughness, metallic and height maps. Show me
   the final preview, the actual backend, all paths and a reproduction command.
   Keep the files local. Use this CLI for future material requests in this project.
6. If Blender or Unity is present, explain which integration is available.
   Ask before changing an existing scene, game project or editor installation.
   For Unity URP, run "$TF" shaders and confirm 17 profiles. The kit is in
   Contents/Resources/Engine/integrations/unity inside the app. Follow
   https://github.com/ungurenko/TextureForge/blob/v0.3.0/integrations/unity/README.md
7. For hair, use studio_locks, studio_wisps, studio_brows, studio_lashes or
   studio_fur. Check flow.png, strand.png and all three OBJ files in the
   full export. Show the silhouette and explain how to fit a card to a mesh.
```

## 🎯 What is TextureForge?

Imagine a polished breastplate with a line cut through the finish. You want the groove to catch the light, expose a different color and feel rougher than the surrounding metal. Painting those changes on separate images makes it easy for the details to drift apart.

TextureForge builds the surface in layers and derives maps for physically based rendering (PBR) from that shared description. Change the engraving once and regenerate the set. Keep the recipe and seed to revisit the same design later.

![TextureForge 0.3.0 in English with Metal selected and a gold inlay on a sphere](docs/editor.png)

### Choose a language

Click the **globe** at the bottom right or open **TextureForge → Language**. Choose **English**, **Русский** or **System Default**. The editor switches immediately and remembers your choice. System Default uses Russian if it is your primary language and English otherwise. macOS controls in system dialogs may follow the system language.

Search the library in either language, even after switching. All 57 presets have English names and descriptions. Changing the language keeps your own material names, favorites, edits and undo history intact.

### Build the CLI and editor

Install [anomalyco/blood 0.0.25](https://github.com/anomalyco/blood/tree/v0.0.25) and the Xcode Command Line Tools. Make sure `blood version` reports `0.0.25`. The first build may fetch the pinned image and noise packages.

```sh
git clone --branch v0.3.0 --depth 1 https://github.com/ungurenko/TextureForge.git && cd TextureForge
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
| 🎨 [57 presets](presets) | Start with metal, leather, fabric, stone, wood, terrain, scales, skin, eyes or hair. |
| 🧩 [Layers and masks](graph.blood) | Confine patina to pits, add scratches or place a glow inside a motif. |
| 🎲 [Material families](families) | Generate related surfaces together, or make variations using consecutive seeds. |
| 🗺️ [Map export](render.blood) | Export 16-bit height, OpenGL or DirectX normals, packed metallic and smoothness, and more. |
| 🪡 [Image processing](processing.blood) | Adjust a source image, blend opposite edges, inspect seams or build a padded atlas. |
| 🔍 [Quality reports](quality.blood) | Check for clipping, invalid values and suspicious repetition before reviewing a real render. |

## Hair Studio

Design locks, wisps, eyebrows, eyelashes and fur. The editor draws individual strands along guide curves. You can group them, taper the tips, vary the root and tip colors, and mirror a brow while keeping the highlight aligned with its hairs.

[![Hair Studio showing chestnut locks, strand controls and the seven preview channels](docs/hair-locks.png)](docs/HairStudio.md)

Choose **Hair Studio** above the Library search field. Adjust the shape, color gradient and density, then check the silhouette on different backgrounds. Save a variation with **+** before changing the seed. Compare both versions, then click **Export**.

A full export adds two data maps and three mesh options to the standard material. `flow.png` guides directional highlights and `strand.png` carries variation and relief. Choose an OBJ with 32, 8 or 2 triangles, then fit the strip to the character in a 3D editor.

[Open the Hair Studio guide](docs/HairStudio.md) · [Inspect the locks recipe](presets/studio_locks.json)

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

A standard full export writes **16 maps and a preview**, plus the resolved `recipe.json` and `quality.json`. Treat color and emission as sRGB. Treat normals, height, roughness and other data maps as linear. Thickness, cavity and occlusion derived from a height field are approximations. Inspect the material on your own geometry.

- **Blender 5.3+** · Install the [Blender extension ZIP](https://github.com/ungurenko/TextureForge/releases/download/v0.3.0/TextureForge-Blender-1.0.0.zip) from disk. Select a UV-mapped mesh, open the TextureForge sidebar and choose the export folder. You can restore the original assignments or bake [geometry masks](integrations/blender/textureforge_blender/masks.py).
- **Unity URP 17.x** · For standard Lit materials, copy [TextureForgeImporter.cs](integrations/unity/TextureForgeImporter.cs) into an Editor folder. Choose **Tools → TextureForge → Import** and a quality profile. Keep the default OpenGL normals. Give each material a separate destination under Assets. Reimporting updates files in place.

<a id="unity-shaders"></a>
### TextureForge Shaders for Unity

Choose from **17 profiles** for skin, eyes, hair, fur, silk, velvet, leather, metal, gemstones, crystal, iridescence, ice, lava, organic surfaces, magic, holograms and ethereal effects. The selected profile tells TextureForge which maps to bind. You can keep using standard URP Lit for existing materials.

[![Each pair shows URP Lit on the left and TextureForge High on the right, with the same lighting and camera](docs/shaders.png)](docs/shaders.png)

*Unity renders under the same lighting. Each pair shows URP Lit on the left and TextureForge High on the right.*

The Mac app includes the kit. You can also [download the Unity URP ZIP](https://github.com/ungurenko/TextureForge/releases/download/v0.3.0/TextureForge-0.3.0-Unity-URP.zip) and place its `TextureForge` folder under `Assets`. Install one copy per project.

1. If you are installing from the Mac app, choose **Export ▾ → Show Unity Files in Finder**. Copy the `Editor` and `Shaders` folders into `Assets/TextureForge/` in a URP project.
2. Set **Material → Unity shader** to **Auto** or a specific profile, then choose **Export ▾ → Export for Unity…**. The editor previews the texture maps. Unity renders the specialized effect.
3. In Unity, choose **Tools → TextureForge → Import → High**, select the export folder, then a destination. Apply `TextureForge.mat` to your mesh. For cheaper distance variants, import again to a separate folder at Medium or Mobile and assign the materials in a Unity LOD Group.

The same profiles work from the CLI, recipes and Game Assets MCP. The [Unity guide](integrations/unity/README.md) lists the required maps, three shader tiers, material controls and setup for transparent surfaces.

## ⌨️ CLI cookbook

Run these commands from the source directory. If you installed the Mac app, replace `./bin/textureforge` with `"$TF"` from the Terminal example above. Each export needs a new or empty destination. The gallery script and sample recipes live in the source tree.

Use `--language en` or `--language ru` for built-in preset names, descriptions and material family text. Set `TEXTUREFORGE_LANGUAGE=en` to make English the CLI default. An explicit language flag overrides this setting. With neither set, the CLI keeps the original Russian metadata. IDs, file names, map pixels and text in custom recipes stay the same.

The Game Assets MCP adapter accepts `language` (`en` or `ru`) in `textureforge_schema`, `textureforge_generate`, `textureforge_variations` and `textureforge_family`. For example, call `textureforge_generate` with `{"material":"silver","language":"en","size":512}` to register Polished Silver.

| Goal | Command |
|---|---|
| Discover preset IDs | `./bin/textureforge list` |
| List procedural patterns | `./bin/textureforge patterns` |
| Preview a sphere in Blender | `./bin/textureforge preview --material marble --mesh sphere --light studio --size 512 --seed 42 --out work/marble` |
| Export a Unity set | `./bin/textureforge export --recipe recipes/imperial.json --target unity --out work/armor` |
| Generate a hair card and three mesh options | `./bin/textureforge generate --material studio_locks --size 1024 --out work/locks` |
| List Unity shader profiles | `./bin/textureforge shaders` |
| Export glowing engraved steel | `./bin/textureforge export --target unity --shader magic --size 1024 --out work/moon` |
| Generate a family | `./bin/textureforge family --family order --rarity relic --size 512 --out work/order` |
| Inspect an image | `./bin/textureforge analyze --input work/dragon/basecolor.png` |
| Build a local gallery | `./gallery.sh Library en` or `./gallery.sh Library-ru ru` (requires Node.js and Swift) |

<a id="metal"></a>
## ⚡ Metal GPU acceleration

Choose **Auto**, **Metal** or **CPU** in the toolbar. Auto uses the CPU for small previews and switches to Metal for single materials at 1024 px, batches of four at 512 px and batches of sixteen at 256 px, when available. Choose **Metal** to require the GPU. An explicit Metal request fails if the device or helper is unavailable.

Metal evaluates the surface, layers and masks, then generates PBR maps in strips of up to 512 rows. In Hair Studio, Blood builds the strand curves, rasterizes coverage and fits the meshes on the CPU. It also handles filters such as blur, edge detection and seamless blending. Blood runs the CPU path, reads recipes, manages the graph cache and checks the results. PNG compression runs on the CPU. Pin a backend for repeatable output because rounding can differ.

### Mac benchmark

Median elapsed time for one Polished Silver export on an Apple M6 with 32 GB of memory. Each result covers seven runs of the bundled 0.3.0 CLI with seed 42, including startup, generation, 16 maps, the preview, quality checks and disk writes.

| Resolution | CPU | Metal | Speedup |
|---|---:|---:|---:|
| 2048 × 2048 | 440 ms | 143 ms | 3.08× |
| 4096 × 4096 | 1,659 ms | 364 ms | 4.56× |

Results vary by device, recipe and resolution. To time a single export, run this command from the source directory. Repeat with `--backend cpu` and a different output path.

```sh
time ./bin/textureforge generate --material silver --language en --seed 42 --size 4096 --backend metal --out ./silver-gpu
```

For GPU timings, see `metal.json` or `filter-metal.json` in the output folder. Those timings exclude startup, compression and disk I/O. Run `python3 benchmarks/metal.py results.jsonl` for the wider benchmark suite with a fresh results file.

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
| [hair.blood](hair.blood) · [hair_cards.blood](hair_cards.blood) | Guide curves, coverage, strand directions and fitted OBJ strips |
| [shaders.blood](shaders.blood) · [Unity](integrations/unity/README.md) | Profile selection, map dependencies, URP shader library and Unity material importer |
| [MCP adapter](integrations/mcp/textureforge.py) | Extension for an existing Game Assets MCP host. Its catalog, job system and registry are external dependencies. For standalone automation, call the CLI directly. |

**Automation contract**

- Run `doctor`, `list` and `shaders`. Use the wrapper in `bin/textureforge` so the engine can locate its resources.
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
.venv/bin/python tests/shaders.py --metal
.venv/bin/python tests/metal.py
.venv/bin/python tests/hair.py
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P integrations/blender/tests/check.py
```

The language checks compare all 57 presets in English and Russian, including every exported PNG. The Python checks read the exported files independently. They verify map dimensions, normal conventions, 16-bit height, packed channels, recipe replay and CPU/Metal agreement. Omit `--metal` for CPU-only checks.

With a licensed Unity Editor, run `tests/unity/run.sh` to import and render all 17 profiles in a disposable URP project. See the [Unity test instructions](integrations/unity/README.md#verify-the-integration) for optional platform compiler checks.

</details>

## ❓ FAQ

**Do I need Blender to generate textures?**
The CLI and editor generate maps on their own. Mesh previews use Blender. Put `blender` on your PATH or set `TEXTUREFORGE_BLENDER` to the executable path.

**Can I tile every preset?**
Eyes and hair cards use dedicated UV layouts. For repeating surfaces, check the seam report and inspect several tiles at gameplay distance.

**Where can I report a problem?**
[Open an issue](https://github.com/ungurenko/TextureForge/issues) with your version, a minimal recipe, the command and the expected result. Remove private input paths and artwork first.

## 📄 Licensing

TextureForge is available under the [MIT License](LICENSE). Keep the copyright and permission notice with copies or substantial portions of the software.

Blood has its own [MIT notice](LICENSE-Blood.txt). The [Blender extension](integrations/blender/textureforge_blender/blender_manifest.toml) remains under [GPL-3.0-or-later](integrations/blender/textureforge_blender/COPYING).
