# Material Studio · TextureForge 0.5.0

A kit contains one mesh, a library of editable materials, named surfaces and one or more variants. A shield can have a painted face, a metal rim and a leather grip. Two variants can share the grip, use different metals and carry separate emblems.

![Solstice and Moonrise side by side](material-studio.png)

## First edit on a Mac

1. [Install the Mac app](https://github.com/ungurenko/TextureForge/releases/tag/v0.5.0) and open **Material Studio** from the main sidebar. Choose **Open Example** to load [The Sunward Shield](../studio/atelier.json).
2. Select the rim in the viewport or in the surface list. Drag in selection mode to orbit and scroll to zoom. The focus and isolation controls help with small or hidden parts.
3. Check how many surfaces reference the selected material. Edit the shared recipe to change them together. **Unlink** creates an independent copy for the current surface and variant. Press **⌘L** to browse the [150 library materials](MaterialLibrary.md). Double-click a swatch to apply it to the selected part. Select the shared replacement option first if you want to update all linked parts.
4. Choose **Smart Mask** and add wear to exposed edges. Inspect the mask. Change its radius or strength, then check the color, roughness and normal maps.
5. Choose **Brush** for a continuous stroke. Set size, hardness, opacity and effect. Symmetry reflects across the model’s X origin. The **Eraser** blends back toward the base on its own layer. Use **Decal** for a shape, PNG stencil or SVG emblem. The editor rasterizes SVG artwork to PNG before the engine samples it.
6. In **Layers**, adjust, reorder, disable, duplicate or remove an edit. Use ⌘Z and ⇧⌘Z to undo and redo. Use the variant control to limit an edit to one look. Changes to a shared layer affect every variant that uses it.
7. Click **+** to duplicate a variant. **Compare** locks the two views to one camera and lighting setup. Only the active view is editable. Swap sides to edit the other one.
8. Save a `.textureforge` project for editing. Choose **Export Kit** for a complete set of maps. Keep the saved project and the exported directory separate. The viewport uses lower-resolution maps for interaction. Check the target export in the destination renderer.

A saved portable kit includes the geometry and all referenced PNGs. You can move the file to another Mac. Plain JSON projects reference files in the same folder. Recovery data is local to the editor. Save your project before moving it.

## Bring a model

A paint-ready OBJ uses right-handed, Y-up coordinates with +Z toward the viewer. Use unique `usemtl` IDs, non-overlapping UVs in the unit square per part, and consistent normals. Surfaces may reuse the same UV space because each surface has its own maps. A brush stroke follows the surface across a UV seam. Opposite-facing faces and disconnected shells are excluded. For a very thin object or a tight fold, isolate the part and check the layer mask.

The app can open a suitable OBJ directly. Blender 5.3 is used for model preparation, UV repair, FBX, glTF, GLB and BLEND conversion. The converter builds a new paint layout and basic material values from visible geometry. Keep the original file. Existing node graphs, image hookups, animation and armatures are outside this conversion. To retain hand-authored UVs, start with a paint-ready OBJ and a kit referencing the desired PNGs.

## Run without the editor

Run these commands from a built checkout. Choose fresh output locations for every run. The example uses explicit IDs from the included shield. Replace them when using a different model.

```sh
./bin/textureforge doctor
./bin/textureforge studio --kit studio/atelier.json --inspect --size 256
./bin/textureforge studio --kit studio/atelier.json --part shield --probe '[{"x":0,"y":0,"z":2,"dx":0,"dy":0,"dz":-1}]'
./bin/textureforge studio --kit studio/atelier.json --part shield,rim --variant sun --draft --size 256 --masks --out work/finish-preview
./bin/textureforge studio --kit studio/atelier.json --variant all --masks --size 512 --out work/finish
./bin/textureforge studio --kit studio/atelier.json --bundle --out work/shield.textureforge
./bin/textureforge studio --kit work/shield.textureforge --unpack --out work/shield-source
```

These two examples require Blender.

```sh
./bin/textureforge prepare --input studio/atelier.obj --out work/repacked
./bin/textureforge studio --kit work/shield.textureforge --variant all --size 512 --render --blend --light game --out work/lit
```

- `--inspect` reports coverage, overlaps and degenerate UVs. Inspect at the intended output size. Painting on a significantly overlapping layout fails validation.
- `--probe` accepts an array of rays in object space. Copy the returned `point` into a brush or decal layer. Include `--part` to ignore other surfaces. Always check `hit` first.
- `--variant` defaults to the first variant. With `all`, directories are grouped by variant. A comma-separated `--part` selection recomputes only those surfaces. A partial export is useful for a preview. Import a full export into Blender or Unity.
- `--render` and `--blend` require a complete non-draft export. Lights are `studio`, `game`, `day`, `sunset`, `night` and `rim`. The Blender game rig approximates game illumination. Verify the result in your own game.
- Map size ranges from 32 to 4096 pixels per surface. The engine processes surfaces sequentially and can parallelize work within a surface. Add `--serial` for a reference run. Studio uses the Blood CPU backend. An explicit `--backend metal` returns an error. The single-material and batch commands keep their Metal paths.
- The CLI prints JSON results to standard output and progress to standard error. Require a zero exit status and check the output manifest. Discard interrupted exports. Keep the engine version, project, inputs, resolution and backend when comparing runs.

## Project format v1

The [complete example](../studio/atelier.json) includes the material recipes and all bindings. Project and material recipe versions are independent.

| Field | Meaning |
| --- | --- |
| `version`, `name`, `model`, `resolution` | Version 1, display name, adjacent OBJ filename and default square map size |
| `materials[]` | Up to 256 records, each with a stable `id`, a v1 `recipe` and optional adjacent PNG `input` |
| `parts[]` | Up to 128 surfaces. Each has an `id` matching OBJ `usemtl`, a display `name`, an optional `group`, a base `material`, optional `vertex_mix` from 0 to 1 and ordered `layers` |
| `variants[]` | Up to 16 looks with `id`, `name` and optional `bindings`. Each binding maps one `part` to a `material`. Omitted parts inherit the base assignment. |
| `layers[]` | Up to 128 marks per part. Earlier layers are applied first. A layer without a `variant` applies to every look. Set `enabled` to false to mute it. |

IDs accept 1–64 ASCII letters, digits, hyphens and underscores. Keep them unique even when case is ignored. Avoid `source` and `renders` for part and variant IDs, and `all` for variants. Asset references are plain filenames. The loader rejects paths, links and missing resources. A portable kit stores `studio_bundle: 1`, the `project` and a list of `files` containing a name, SHA-256 digest and base64 data. The attachment limit is 256 MiB. The document limit is 384 MiB. For larger assets use a plain project and adjacent files.

A layer can be inserted in the `layers` array of a part. This example exposes a little metal where a curved surface catches wear.

```json
{
  "id": "edge_polish",
  "kind": "smart",
  "mask": "edge",
  "effect": "wear",
  "radius": 0.025,
  "opacity": 0.42,
  "value": 0.6,
  "seed": 93
}
```

- `kind` is `smart`, `paint` or `decal`. A paint or decal mark requires 1–8192 `points` with position `x,y,z` and normal `nx,ny,nz`. Radius uses model units. Angle is in degrees. Aspect is from 0.1 to 10. Opacity, hardness and value range from 0 to 1. The color uses six hexadecimal sRGB digits. The model’s object-space alignment must remain stable.
- Masks include `edge`, `border`, `cavity`, `low`, `dust`, `snow`, `moss`, `rust`, `scratches`, `wet` and `all`. They use local topology, boundary distance, orientation, position and seeded variation. They are artistic controls. A cavity estimate is not a ray-traced occlusion measurement.
- Effects include `color`, `material`, `roughness`, `height`, `wear`, `dirt`, `emission`, `direction`, `erase`, `gild`, `engrave`, `emboss` and `stitch`. A material layer needs a material ID. Height edits feed the final normal map. Gilding also changes metallic response and roughness.
- Stamps include `star`, `laurel`, `sun`, `diamond`, `rune`, `rivet`, `wings`, `flower`, `cross` and `image`. The image option takes an adjacent PNG `file`. An opaque image supplies luminance. An image with transparency supplies alpha. Use a white emblem on transparency.

## Export and handoff

The root `kit.json` lists the variants, material IDs, part directories, size and model and project hashes. `source/project.json` is the editable copy. Keep the OBJ and referenced inputs beside it. `source/paint.tfm` carries the indexed mesh for both importers. Each part receives its recipe, maps, preview and profile data as applicable. `mask.png` records accumulated edits. A separate `shader_mask.png` preserves a profile-specific signal. `flow.png` stores signed direction encoded into red and green. Use `--masks` for individual layers. For object-specific maps, use clamp sampling. A successful export does not imply a seamless tiling texture.

- **Blender 5.3**. Build the [extension](../integrations/blender/textureforge_blender) with `blender --command extension build --source-dir integrations/blender/textureforge_blender --output-dir work`. Install the ZIP from disk. In the TextureForge sidebar choose **Kit folder**, enter an optional variant ID and select **Import Material Studio kit**. This creates a separate mesh. The CLI can save packed scenes for review.
- **Unity URP**. Follow the [kit importer guide](../integrations/unity/README.md#material-studio-kits). Use the exported mesh or your own mesh with matching UVs and material slots. The generic importer creates a rest-pose prefab. Animated characters need a matching rig and UV binding.
- **Game Assets MCP**. Install [both adapter modules](../integrations/mcp) in the existing host. The server supplies asset verification, job scheduling, cancellation and registration. Call `textureforge_studio` with `{"operation":"schema"}` for supported commands. Omit the asset ID to try the shield. Inspect, probe and edit before exporting. A catalog change creates a new asset ID. Use only verified catalog IDs for models and images. `textureforge_studio_view` returns a render by variant or a specific part, channel or layer mask.

A compact agent request for a configured MCP host follows.

```json
{
  "operation": "export",
  "variant": "dawn",
  "size": 512,
  "render": true,
  "light": "studio",
  "masks": true,
  "edits": [
    {"op":"variant","id":"dawn","name":"Dawn","clone":"sun"},
    {"op":"material","id":"bronze","preset":"bronze","changes":{"color":"#b17c42","roughness":0.41}},
    {"op":"bind","part":"rim","variant":"dawn","material":"bronze"},
    {"op":"layer","part":"rim","layer":{"id":"rim_wear","variant":"dawn","kind":"smart","mask":"edge","effect":"wear","radius":0.025,"opacity":0.42}}
  ]
}
```

Wait for the host job to finish. Pass its resulting asset ID and `"variant":"dawn"` to `textureforge_studio_view`. Add `"part":"rim","layer":"rim_wear"` for the layer mask. Use `textureforge_register` only for a chosen export.

## Verification

Run the [project checks](../README.md#agent-guide), including `tests/studio.py --blender`, `desktop/check.sh` and `tests/unity/run.sh`. Add `--formats` to the Blender test to export the example as BLEND, OBJ, FBX, glTF and GLB, rebuild its UV maps and check all six surfaces in each file. The optional `tests/studio_mcp.py /path/to/host/start.sh` uses a fresh temporary catalog with a real MCP client. The host must honor the test data directory. No connected service is needed to edit or bake a prepared local project.
