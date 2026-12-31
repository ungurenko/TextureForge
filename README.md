<div align="center">

# TextureForge

**Create materials and animated effects on your Mac. Paint directly on 3D models for Blender or Unity. Choreograph spells in VFX Composer and play them in Unity URP.**

[![License: MIT](https://img.shields.io/badge/license-MIT-146b62)](LICENSE)
![Source](https://img.shields.io/badge/source-1.1.0-146b62)
![Blood](https://img.shields.io/badge/Blood-0.0.28-9a3647)
![Platform](https://img.shields.io/badge/macOS-Apple_Silicon-303943)
![Materials](https://img.shields.io/badge/materials-150-b57c2c)
![Effects](https://img.shields.io/badge/effects-50-3977ae)

**[Download TextureForge 0.7.0 for Mac](https://github.com/ungurenko/TextureForge/releases/download/v0.7.0/TextureForge-0.7.0-macOS-arm64.zip)** · [Release notes](https://github.com/ungurenko/TextureForge/releases/tag/v0.7.0) · [Checksums](https://github.com/ungurenko/TextureForge/releases/download/v0.7.0/SHA256SUMS)

Apple Silicon · macOS 15+ · English and Russian · Metal GPU acceleration

**[Combat Studio](#combat-studio)** · **[VFX Composer](#vfx-composer)** · **[VFX Studio](#vfx-studio)** · **[Material Library](#material-library)** · **[Material Studio](#material-studio)** · [Hair Studio](#hair-studio) · [17 Unity URP shader profiles](#unity-shaders) · [Download the Unity kit](https://github.com/ungurenko/TextureForge/releases/download/v0.7.0/TextureForge-0.7.0-Unity-URP.zip)

[Install with an agent](#agent-install) · [Browse all 150 materials](docs/MaterialLibrary.md) · [Unity shaders](integrations/unity/README.md) · [First recipe](#first-recipe) · [Metal benchmarks](#metal) · [Build from source](#build-the-cli-and-editor) · [Agent guide](#agent-guide)

<img src="docs/scales.png" width="24%" alt="Overlapping teal dragon scales"><img src="docs/enchanted_steel.png" width="24%" alt="Blue engraving on polished steel"><img src="docs/marble.png" width="24%" alt="White marble with gray veins"><img src="docs/walnut.png" width="24%" alt="Warm walnut grain">

*Dragon scales, enchanted steel, marble and walnut. Rendered in Blender under the same studio light.*

</div>

## Combat Studio

**1.1.0 source build** · [Build the Mac editor](#build-the-cli-and-editor) · [Agent tools, format and Unity integration](docs/Combat-Studio.md) · [Directed scene](combat/director.json) · [Scene recipe](combat/tempest.json) · [Cinematic recipe](combat/impact.json) · [Basic recipe](combat/storm.json)

Press **⇧⌘J** to open the combat timeline. Key a character's movement, pin a foot and bring the striking hand to its target. Drive hair, chains, ribbons and debris with the same force. Cut between cameras, shape the light and sound, and leave an imprint on the ground. A cue can follow the actual battle result for each recipient, including a broken shield or a revival.

Combat Studio 1.1 adds independent camera keys, paired action and reaction, per-channel timing, layer controls, temporary 3D environments and animated projections. Choose a take and use **Blockout** to judge weight and contact before lighting the scene. In a connected project with matched takes, choose **Takes → Blind comparison** to play them in random order and reveal the versions after watching.

The editor and 32 agent tools share a compiler. Record a matched pair in a connected Unity project. Check actual silhouette coverage, hand contact, visual interference and sound, then compare with 1.0. Scores from 0.8 through 1.0 remain playable. Keyed motion uses MotionForge 0.2 at export time. Physical fracture uses Physika and NumPy. Both are optional. Playback is self-contained. The linked 0.7.0 downloads predate Combat Studio.

## VFX Composer

**New in 0.7.0** · [Build from source](#build-the-cli-and-editor) · [Recipe and CLI](docs/Composer-Format.md) · [Unity playback](integrations/unity/VFX/README.md#play-a-composition)

Press **⇧⌘K** and choose **Examples → Sky Chorus**. Scrub to the **hit** marker, isolate a wing by hiding the other layers, and drag a keyframe to reshape the flight. Move **hit** in **Scene & events** to retime every layer attached to it. Save the editable JSON before exporting for Unity. Copy the full export into Unity, select `manifest.json` and choose **Tools → TextureForge → Create Composer Prefab**. Projects using the 0.6.0 kit need the updated VFX folder.

![VFX Composer showing a wing effect with its timeline, keyframes and motion curve](docs/composer-en.png)

Build a sequence from up to 32 layers. Combine any of the 50 VFX Studio presets with wings, jaws, tendrils, rings, ribbons and bursts. Animate scale, opacity, spin, travel to target and three position coordinates with linear, smooth or hold segments. Try **Furnace Bite** for a single target or **Abyssal Bloom** for a group.

The Mac preview shows motion and timing. Check depth, lighting and occlusion in your own Unity scene. To generate a package without opening the editor, run `./bin/textureforge compose export --recipe compositions/sky_chorus.json --out work/chorus` with a fresh destination.

## VFX Studio

[Open the guide](docs/VFXStudio.md) · [See all 50 effects in Unity](docs/vfx-catalog.png) · [Unity URP kit](integrations/unity/VFX/README.md)

Press **⇧⌘V**, choose **Glacier Heart** and press **Space**. Watch the ice orb form, fly and shatter. Loop the impact, adjust the shard count and compare your edit with the original in the live Metal preview.

The library includes **50 editable effects** across ten families. Choose from orbs, fire, frost, lightning, vortices, smoke, auras, shields, portals and impacts. Each recipe stores the seed, motion and timing for eight phases. Export at Mobile, Low, Medium, High or Cinematic quality.

For Unity 6 URP, install the [Unity kit](https://github.com/ungurenko/TextureForge/releases/download/v0.7.0/TextureForge-0.7.0-Unity-URP.zip) once. Copy the exported folder under `Assets`, select `effect.json` and choose **Tools → TextureForge → Create VFX Prefab**. Drag the prefab into a scene and press Play.

![TextureForge VFX Studio with an ice orb, layer controls and the playback timeline](docs/vfx-studio.png)

## Material Library

**[Browse all 150 materials and open their recipes →](docs/MaterialLibrary.md)**

![TextureForge Material Library with offline swatches, material categories and surface parameters](docs/material-library.jpg)

Press **⌘L** to browse 150 editable recipes in 23 categories. Search in English or Russian, save favorites, or choose **New in 0.5** for the 93 additions. Open a sample in the editor or apply it directly to the selected part in Material Studio. A linked surface gets an independent material by default. Choose the shared option to update all linked parts.

The 19 new generators cover Damascus steel, chain mail, embroidery, lace, woven textiles, leatherwork, feathers, chitin, horn, bone, shells, leaves, bark, porcelain, gemstones, pearls, crystal growth, masonry and terrain. Every recipe includes an offline Blender Cycles swatch. The editor and CLI use the same Blood recipes and Metal kernels.

```sh
TF="/Applications/TextureForge.app/Contents/Resources/Engine/bin/textureforge"
"$TF" library --query "flight" --language en
"$TF" library --generator embroidery
"$TF" generate --material wild_feather_flight --backend metal --size 1024 --out "$HOME/TextureForge-Flight"
```

The optional [Game Assets MCP adapter](integrations/mcp) exposes `textureforge_library`. Pass a result's stable `id` to `textureforge_generate`. The library search accepts `query`, `category`, `generator`, `offset`, `limit` and `language`. The desktop app and CLI work offline without an MCP server.

## Material Studio

Paint a model one surface at a time. The included Sunward Shield has six parts and two finishes. You can try both immediately after installing the app.

[![One shield, two finishes, a shared camera and matching lights in Material Studio](docs/material-studio.png)](docs/MaterialStudio.md)

In the main editor’s sidebar, click **Material Studio**, then choose **Open Example**. Select the face of the shield, add a mark and compare *Solstice* with *Moonrise*. A kit keeps the model, materials, surface assignments and editable layers in one project. Change a shared finish everywhere or unlink one surface. Paint across UV seams, place a PNG or SVG emblem, or let exposed edges and recesses guide the wear.

[Studio guide, CLI and agent examples](docs/MaterialStudio.md) · [Editable example](studio/atelier.json) · [Unity kit importer](integrations/unity/README.md#material-studio-kits)

## 🚀 Get started on Mac

1. [Download the Mac app](https://github.com/ungurenko/TextureForge/releases/download/v0.7.0/TextureForge-0.7.0-macOS-arm64.zip), unzip it and move **TextureForge.app** to Applications. The app includes VFX Composer, VFX Studio, Material Studio, Hair Studio, 150 materials, 50 effects, the command-line tools and the Unity URP kit.
2. Open **TextureForge**. Use the globe at the bottom right to choose **English** or **Русский**. Leave the toolbar on **Auto** to let TextureForge choose between CPU and Metal.
3. Press **⌘L**, search for **Polished Silver** and double-click its swatch. Drag to rotate the sphere and adjust **Roughness** to see how the highlights change. Click **Export** and choose a folder for the maps and recipe.

The app targets Apple Silicon Macs running macOS 15 or later. It is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. You can also [build from source](#build-the-cli-and-editor). The prebuilt app needs no compiler, cloud account or API key.

<details>
<summary>Use the command line included in the Mac app</summary>

After installing in Applications, run these commands in Terminal. Choose a new output folder for each export.

```sh
TF="/Applications/TextureForge.app/Contents/Resources/Engine/bin/textureforge"
"$TF" doctor
"$TF" generate --material silver --language en --seed 42 --size 2048 --backend auto --out "$HOME/TextureForge-Silver"
open "$HOME/TextureForge-Silver/preview.png"

"$TF" vfx export --preset ice_orb --quality high --out "$HOME/Glacier-High"
"$TF" vfx preview --input "$HOME/Glacier-High" --time 1.54 --size 768 --no-grid --out "$HOME/Glacier.png"
open "$HOME/Glacier.png"
```

The `doctor` command reports the engine version and whether Metal is available. The generation result reports which backend actually ran.

</details>

<a id="agent-install"></a>
## 🤖 Install with your AI agent

Copy this prompt into a coding agent with terminal access on your Mac. Replace the first material with your own idea if you like.

```text
Install TextureForge 0.7.0 on my Mac and use it to create a material for me.
My first material is teal dragon scales with a subtle metallic finish.

1. Check for Apple Silicon and macOS 15 or newer. Preserve existing installs,
   projects and exports. If the Mac is unsupported, explain why and stop.
2. Get TextureForge-0.7.0-macOS-arm64.zip and SHA256SUMS from
   https://github.com/ungurenko/TextureForge/releases/tag/v0.7.0
   Verify the Mac ZIP against its SHA-256 entry before extracting it.
   Stop on a mismatch. The app is ad hoc signed and has no Apple notarization.
   Respect macOS protections. Ask me if a system dialog requires my input.
3. Install TextureForge.app in ~/Applications or reuse a verified 0.7.0 copy.
   Set TF to the absolute path of Contents/Resources/Engine/bin/textureforge
   inside that app. Run "$TF" doctor, "$TF" list and "$TF" vfx list. Confirm
   version 0.7.0, 150 materials and 50 effects. Report Metal availability.
   Search by name, pattern or tag.
   "$TF" library --query "scales" --language en
   Adapt the query to my request and use a result ID as the material.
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
   https://github.com/ungurenko/TextureForge/blob/v0.7.0/integrations/unity/README.md
7. For a model, open Material Studio. Use Open Example for a practice run
   on the six-part shield. Start with a copy of my project. Select a surface,
   press Command-L and apply a preset. Keep other linked surfaces unchanged
   unless I request a shared edit. Save a new .textureforge file and export
   the kit to a fresh folder. Keep the original mesh, UVs and rig.
8. For hair, use studio_locks, studio_wisps, studio_brows, studio_lashes or
   studio_fur. Check flow.png, strand.png and all three OBJ files in the
   full export. Show the silhouette and explain how to fit a card to a mesh.
9. For effects, choose a preset from "$TF" vfx list. Set ID to its ID and
   OUT to a fresh folder. Export and inspect a frame before importing.
   "$TF" vfx export --preset "$ID" --quality high --out "$OUT"
   "$TF" vfx preview --input "$OUT" --time 1.54 --size 768 --out "$OUT.png"
   Keep effect.json, field.png, particles.json and timeline.json together.
   https://github.com/ungurenko/TextureForge/blob/v0.7.0/docs/VFXStudio.md
10. For a layered spell, set ENGINE to the app’s Contents/Resources/Engine
    directory and OUT to a fresh folder. Start with a copy of a composition.
    "$TF" compose validate --recipe "$ENGINE/compositions/sky_chorus.json"
    "$TF" compose export --recipe "$ENGINE/compositions/sky_chorus.json" --out "$OUT"
    Verify manifest.json, composition.json and any nested effect folders.
    Keep the exported folder intact. Use the Composer prefab importer in Unity.
    https://github.com/ungurenko/TextureForge/blob/v0.7.0/docs/Composer-Format.md
```

## 🎯 What is TextureForge?

Imagine a polished breastplate with a line cut through the finish. You want the groove to catch the light, expose a different color and feel rougher than the surrounding metal. Painting those changes on separate images makes it easy for the details to drift apart.

TextureForge builds the surface in layers and derives maps for physically based rendering (PBR) from that shared description. Change the engraving once and regenerate the set. Keep the recipe and seed to revisit the same design later.

![TextureForge in English with Metal selected and a gold inlay on a sphere](docs/editor.png)

### Choose a language

Click the **globe** at the bottom right or open **TextureForge → Language**. Choose **English**, **Русский** or **System Default**. The editor switches immediately and remembers your choice. System Default uses Russian if it is your primary language and English otherwise. macOS controls in system dialogs may follow the system language.

Search the library in either language, even after switching. All 150 presets have English names and descriptions. Changing the language keeps your own material names, favorites, edits and undo history intact.

### Build the CLI and editor

Install [anomalyco/blood 0.0.28](https://github.com/anomalyco/blood/tree/v0.0.28) and the Xcode Command Line Tools. Make sure `blood version` reports `0.0.28`. The first build may fetch the pinned image and noise packages.

```sh
# Run these commands in the source directory.
blood version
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
| ✨ [50 effects](vfx/presets) | Edit the timing, light and motion, then build a reusable Unity URP prefab. |
| 🎨 [150 materials](presets) | Start with metal, leather, fabric, stone, wood, terrain, scales, skin, eyes or hair. |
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

- **Blender 5.3+** · Install the [Blender extension ZIP](https://github.com/ungurenko/TextureForge/releases/download/v0.7.0/TextureForge-Blender-1.1.0.zip) from disk. Select a UV-mapped mesh, open the TextureForge sidebar and choose the export folder. You can restore the original assignments or bake [geometry masks](integrations/blender/textureforge_blender/masks.py).
- **Unity URP 17.x** · Install the [Unity kit](integrations/unity/README.md) once. For a multi-surface export, select **Tools → TextureForge → Import material kit…** and choose the exported `kit.json`. For a single material, choose **Tools → TextureForge → Import** and a quality profile. Keep the default OpenGL normals. Give each material a separate destination under Assets. Reimporting updates files in place.

<a id="unity-shaders"></a>
### TextureForge Shaders for Unity

Choose from **17 profiles** for skin, eyes, hair, fur, silk, velvet, leather, metal, gemstones, crystal, iridescence, ice, lava, organic surfaces, magic, holograms and ethereal effects. The selected profile tells TextureForge which maps to bind. You can keep using standard URP Lit for existing materials.

[![Each pair shows URP Lit on the left and TextureForge High on the right, with the same lighting and camera](docs/shaders.png)](docs/shaders.png)

*Unity renders under the same lighting. Each pair shows URP Lit on the left and TextureForge High on the right.*

The Mac app includes the kit. You can also [download the Unity URP ZIP](https://github.com/ungurenko/TextureForge/releases/download/v0.7.0/TextureForge-0.7.0-Unity-URP.zip) and place its `TextureForge` folder under `Assets`. Install one copy per project.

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
| Search by name, tag or pattern | `./bin/textureforge library --query "feather" --language en` |
| Inspect the six-part shield | `./bin/textureforge studio --kit studio/atelier.json --inspect --size 256` |
| Export both shield finishes | `./bin/textureforge studio --kit studio/atelier.json --variant all --masks --size 512 --out work/shield` |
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

Single-material generation and batches retain their CPU and Metal options. Material Studio evaluates its mesh and paint operations on the CPU. Its viewport uses SceneKit. The timings below cover a single material.

Choose **Auto**, **Metal** or **CPU** in the toolbar. Auto uses the CPU for small previews and switches to Metal for single materials at 1024 px, batches of four at 512 px and batches of sixteen at 256 px, when available. Choose **Metal** to require the GPU. An explicit Metal request fails if the device or helper is unavailable.

Metal evaluates the surface, layers and masks, then generates PBR maps in strips of up to 512 rows. In Hair Studio, Blood builds the strand curves, rasterizes coverage and fits the meshes on the CPU. It also handles filters such as blur, edge detection and seamless blending. Blood runs the CPU path, reads recipes, manages the graph cache and checks the results. PNG compression runs on the CPU. Pin a backend for repeatable output because rounding can differ.

### Mac benchmark

Median elapsed time for one Polished Silver export on an Apple M6 with 32 GB of memory. Each result covers seven runs of the bundled 0.5.0 CLI with seed 42, including startup, generation, 16 maps, the preview, quality checks and disk writes.

| Resolution | CPU | Metal | Speedup |
|---|---:|---:|---:|
| 2048 × 2048 | 471 ms | 140 ms | 3.36× |
| 4096 × 4096 | 1,774 ms | 355 ms | 5.00× |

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
  B --> V[VFX field, particles and timeline]
  V --> P[Metal effect preview]
  V --> U[Unity URP effect player]
  B --> J[Material Library]
  J --> D
  B --> K[Material Studio mesh and paint]
  K --> G
  C[Scripts or MCP host] --> B
  A --> R[Combat recipe compiler]
  C --> R
  R --> F3[Optional offline Physika bake]
  F3 --> S[Unity ForgeDirector and capture adapter]
  R --> S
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
| [Combat Studio](docs/Combat-Studio.md) · [Scene controls](integrations/mcp/textureforge_scene.py) | Source recipes, choreography, linked scene effects, Unity recordings and frame review |
| [vfx.blood](vfx.blood) · [VFX format](docs/VFX-Format.md) | Procedural effects, phase timing, seeds, quality and package export |
| [main.blood](main.blood) · [recipe.blood](recipe.blood) | CLI, validation, batch control and recipe schema |
| [library.blood](library.blood) · [Swatches](desktop/Resources/Swatches) | Search by preset ID, words, generator or category across English and Russian. |
| [surface.blood](surface.blood) · [graph.blood](graph.blood) · [cache.blood](cache.blood) | Surface generation, ordered mask dependencies and cached node results |
| [metal.blood](metal.blood) · [GPU kernels](gpu) | Blood validates and packs the recipe. Swift runs Metal compute and parallel PNG compression. |
| [desktop](desktop) | SwiftUI and SceneKit editor, project files and export jobs |
| [studio_schema.blood](studio_schema.blood) · [studio_export.blood](studio_export.blood) | Shared materials, surface bindings, variants, paint layers and portable projects |
| [studio_chart.blood](studio_chart.blood) · [studio_brush.blood](studio_brush.blood) · [studio_finish.blood](studio_finish.blood) | UV rasterization, mesh topology, brush evaluation, smart masks and coordinated surface changes |
| [hair.blood](hair.blood) · [hair_cards.blood](hair_cards.blood) | Guide curves, coverage, strand directions and fitted OBJ strips |
| [shaders.blood](shaders.blood) · [Unity](integrations/unity/README.md) | Profile selection, map dependencies, URP shader library and Unity material importer |
| [MCP adapter](integrations/mcp/textureforge.py) | Extension for an existing Game Assets MCP host. Its catalog, job system and registry are external dependencies. For standalone automation, call the CLI directly. |

**Automation contract**

- Run `doctor`, `list`, `vfx list` and `shaders`. Use the wrapper in `bin/textureforge` so the engine can locate its resources.
- Pass arguments as an array. Read JSON from stdout and progress from stderr. Check the exit code before reading results. Treat interrupted exports as incomplete.
- Start at 256 or 512 pixels. Individual materials support square sizes from 32 to 8192. Studio kits support 32 to 4096 per surface on the Blood CPU backend. Large jobs can require several gigabytes of memory.
- Keep the recipe, seed, source files, command flags, backend and version together. Input paths can appear in `sources.json`. Review that file before sharing an export.

<details>
<summary>🧰 Run the checks</summary>

```sh
blood --frozen test
./desktop/check.sh
python3 tests/languages.py
python3 -B tests/combat.py
python3 -B tests/combat_scene.py
python3 -B tests/combat_direction.py --cli
python3 -m venv .venv
.venv/bin/python -m pip install numpy pillow
.venv/bin/python tests/vfx.py
.venv/bin/python tests/composer.py
.venv/bin/python tests/library.py --export work/catalog-audit --size 512 --metal
.venv/bin/python tests/check.py --metal
.venv/bin/python tests/shaders.py --metal
.venv/bin/python tests/metal.py
.venv/bin/python tests/hair.py
.venv/bin/python tests/studio.py --blender --formats
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P integrations/blender/tests/check.py
```

The language checks compare all 150 presets in English and Russian, including every exported PNG. The Python checks read the exported files independently. They verify map dimensions, normal conventions, 16-bit height, packed channels, recipe replay and CPU/Metal agreement. Omit `--metal` for CPU-only checks.

With a licensed Unity Editor, run `tests/unity/run.sh` to import and render all 17 profiles in a disposable URP project. Run `tests/unity-vfx/run.sh` to check the effects in Unity. See the [Unity test instructions](integrations/unity/README.md#verify-the-integration) for optional platform compiler checks.

</details>

## ❓ FAQ

**Do I need Blender to generate textures?**
The built-in viewport uses SceneKit. CLI mesh renders and model conversion use Blender. Put `blender` on your PATH or set `TEXTUREFORGE_BLENDER` to the executable path.

**Can I tile every preset?**
Eyes and hair cards use dedicated UV layouts. For repeating surfaces, check the seam report and inspect several tiles at gameplay distance.

**Where can I report a problem?**
[Open an issue](https://github.com/ungurenko/TextureForge/issues) with your version, a minimal recipe, the command and the expected result. Remove private input paths and artwork first.

## 📄 Licensing

TextureForge is available under the [MIT License](LICENSE). Keep the copyright and permission notice with copies or substantial portions of the software.

Blood has its own [MIT notice](LICENSE-Blood.txt). The [Blender extension](integrations/blender/textureforge_blender/blender_manifest.toml) remains under [GPL-3.0-or-later](integrations/blender/textureforge_blender/COPYING).
