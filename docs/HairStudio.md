# Hair Studio

A hair card is a small mesh that carries many visible strands in a texture. It can bend with a character's skeleton. This workspace builds the material and a flat mesh for each card. The artist places it on the head, shapes the strip in a 3D editor and assigns deformation weights.

![An eyebrow in Hair Studio on the skin-tone background](hair-studio.png)

## Make a pair of brows

1. Open [TextureForge 0.7.0 for Mac](https://github.com/ungurenko/TextureForge/releases/tag/v0.7.0) and choose **Hair Studio** above the Library search field.
2. Select **Eyebrow**. Switch to the skin-tone background. Set arch height first, then adjust the density and spread. Inspect the tail at the intended screen size.
3. Save a variant with **+**. Use **Compare** to check the silhouette and root color. Check alpha on both light and dark backgrounds.
4. Save the project and export the first brow into its own folder. Turn on **Mirror horizontally** and export the second brow to another folder. Change the seed for slight asymmetry. The generator updates the strand directions when it reflects the curves.
5. For a character, fit each strip to the brow ridge. Inspect the face in profile and during expressions. Use a skin overlay when a raised card would float above the skin.

**Library and 3D** returns to the general workspace. Hair Studio works with the same project, variants, undo history and export settings. Interactive drafts use up to 256 px and refine up to 1024 px when edits stop. The export uses the resolution in the inspector.

## Presets

| Preset | Main use | Layout before mirroring |
| --- | --- | --- |
| [studio_locks](../presets/studio_locks.json) | Main locks | Dense roots near the top, grouped tips below |
| [studio_wisps](../presets/studio_wisps.json) | Loose edges | Sparse strands with independent bends |
| [studio_brows](../presets/studio_brows.json) | Eyebrows | Upright inner hairs on the left, fine tail on the right |
| [studio_lashes](../presets/studio_lashes.json) | Eyelashes | Curved margin below, longer lashes toward the outside |
| [studio_fur](../presets/studio_fur.json) | Fur | Staggered tufts, short undercoat and longer guard hairs |

## Reproduce an export

Use these commands from a source build, or replace `./bin/textureforge` with `"/Applications/TextureForge.app/Contents/Resources/Engine/bin/textureforge"` for the Mac download. Use fresh output paths.

```sh
./bin/textureforge generate --material studio_brows --size 1024 --language en --backend cpu --out work/first-brow
./bin/textureforge render --recipe work/first-brow/recipe.json --backend cpu --out work/replayed-brow
./bin/textureforge export --target unity --material studio_locks --backend metal --out work/unity-lock
```

All five presets use version 1 and generator `hair`. Choose `locks`, `wisps`, `brows`, `lashes` or `fur` as the pattern. Older hair recipes retain their original rendering path. For a full recipe, start with the exported JSON and edit these fields.

| Field | Meaning |
| --- | --- |
| `scale` | Density, integer 1–128. Each pattern converts it to a different count. |
| `seed` | Reproduces the same arrangement for a fixed recipe, build and backend. |
| `shape` | Brow arch height, 0–1. Neutral at 0.5. |
| `thickness`, `taper` | Diameter and thinning toward the tip. |
| `clump`, `curl`, `spread` | How strongly hairs follow guides, bend and fan apart. |
| `flyaway`, `grayness` | Fractions of loose and silver hairs. |
| `color`, `accent` | Root and tip colors in sRGB hex. |
| `roughness`, `depth` | Surface response and relief. |
| `mirror`, `rotation` | Reflect horizontally before rotation by 0, 90, 180 or 270 degrees. |

Scalar appearance controls use 0–1. The seed, scale, colors and rotation have the units above. Blood generates the same guide curves and anti-aliased strand coverage for both backends. Metal accelerates surface shading, layering and map generation. The curve rasterizer and OBJ fitting run on the CPU.

## Read the export

Use full export for production. The two additional RGBA textures are linear data. A transparent pixel has no valid strand direction.

- **basecolor.png** contains straight sRGB color and linear alpha. **opacity.png** carries the same coverage separately.
- **flow.png** stores the signed UV tangent as `normalize(2 * RG - 1)` with V pointing up. B runs from root to tip. A is coverage.
- **strand.png** stores a seeded per-strand variation in R, a procedural cross-section in G, root progress in B and coverage in A. The 8-bit R values can repeat and cannot identify every individual hair.
- **card.obj**, **card_lod1.obj** and **card_lod2.obj** have 32, 8 and 2 triangles. They share UVs and a pivot at the center of the unit square in XY, facing +Z. Strip widths fit the envelope of visible pixels. The meshes are alternative detail levels. Use one at a time.
- The regular export includes **card.mtl** with color and opacity for OBJ import. Keep textures next to the file. The Unity export omits the material link. Follow the [URP import instructions](../integrations/unity/README.md) to create the material, import the desired mesh separately and assign the material. The Hair profile uses flow for the highlight, with the original rotation fallback for older recipes.

The existing MCP adapter includes the extra textures in `maps` and the mesh files in `cards`. Use the saved recipe for changes. Materials have no automatic scalp fitting, simulated collisions or physical strand dynamics. The game rig supplies motion. Check lashes at full blink, flyaways against a bright sky and mipmaps at gameplay distance.

## Checks

Run `python3 tests/hair.py` with NumPy and Pillow. The checks cover replay, controls, mirrored direction vectors, UV coverage and triangle winding. Run `desktop/check.sh` for preview and export consistency.

```sh
for part in locks wisps brows lashes fur; do ./bin/textureforge generate --material studio_$part --size 1024 --out "work/cards/$part"; done
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P integrations/blender/tests/hair.py -- "$PWD/work/cards"
```

## Further reading

- [Epic Games on groom cards and meshes](https://dev.epicgames.com/documentation/unreal-engine/setting-up-cards-and-meshes-for-grooms-in-unreal-engine)
- [Blender guide curves and clumping](https://docs.blender.org/manual/en/dev/modeling/geometry_nodes/hair/guides/clump_hair_curves.html)
- [Unity hair asset builder](https://github.com/Unity-Technologies/com.unity.demoteam.hair/blob/master/Editor/HairAssetBuilder.cs)
