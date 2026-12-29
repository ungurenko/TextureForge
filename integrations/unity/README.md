# TextureForge Shaders for Unity URP

Choose a material response in TextureForge. The exporter writes the maps and a small `shader.json` file. Import the directory into Unity to create a material that uses those maps.

TextureForge 0.6.0 includes the importer and all 17 profiles in the [Mac app](https://github.com/ungurenko/TextureForge/releases/tag/v0.6.0). If you only need the Unity files, [download the Unity URP kit](https://github.com/ungurenko/TextureForge/releases/download/v0.6.0/TextureForge-0.6.0-Unity-URP.zip).

[![Unity URP Lit and TextureForge High renders of the same materials](../../docs/shaders.png)](../../docs/shaders.png)

Each pair uses the same recipe, geometry, lights and camera. The left image uses URP Lit. The right image uses the indicated TextureForge profile at High. Speed is set to zero for stills. The transparent examples have a patterned backdrop so that transmission is visible.

## Material Studio kits

Copy the **Editor** and **Shaders** folders from the 0.6.0 kit into `Assets/TextureForge/`. Keep both editor scripts together. For animated effects, also copy the **VFX** folder and follow the [VFX import guide](VFX/README.md). When upgrading from 0.3.0, update the existing files in place to preserve their Unity metadata and avoid duplicate classes.

1. Export a complete kit in Material Studio. From the repository root you can also run `./bin/textureforge studio --kit studio/atelier.json --variant all --size 512 --out work/outfit`.
2. Choose **Tools → TextureForge → Import material kit…** and select the exported `kit.json`. Keep its `source` directory and part folders beside it. The original source project and a draft export are different files.
3. Choose a dedicated destination under `Assets`. The importer checks all variants, creates a rest-pose prefab per variant, assigns materials by part ID and selects the last imported variant. Drag a prefab into a scene to inspect it. The menu uses the High profile.
4. To update the same assets, export to a fresh folder and choose the existing Unity destination. Keep the variant IDs, part IDs, labels and Unity metadata intact. The importer refuses to overwrite unrelated files. Review any local changes before confirming a reimport.

The mesh in `source/paint.tfm` carries the exact triangles, UVs and normals used for painting. The prefab does not transfer a skeleton or animation. For a renderer with matching UVs and submesh order, the editor API `TextureForgeIntegration.TextureForgeKits.Apply(renderer, variantFolder, partIds)` records Undo. Supply the part IDs in the renderer’s material slot order. Preserve existing rig and UV data in a game-specific importer if you change the chart layout.

Studio exports `mask.png` as accumulated paint coverage. Shaders that need a separate mask read `shader_mask.png`. Hair, silk and metal can consume painted tangent-space direction from the red and green channels of `flow.png`. Use the shader code and importer from the same version.

## Try a material

1. Use a project with the **Universal Render Pipeline** active. The tested versions are Unity 6000.7.1f1 and URP 17.7.0. Work in Linear color space.
2. Install one copy of the kit. From the ZIP, put the extracted `TextureForge` folder under `Assets`. From the Mac app, choose **Export ▾ → Show Unity Files in Finder** and copy both folders into `Assets/TextureForge/`. From source, copy [TextureForgeImporter.cs](TextureForgeImporter.cs) into `Assets/TextureForge/Editor/` and [Shaders](Shaders) into `Assets/TextureForge/Shaders/`.
3. In the Mac inspector, choose **Material → Unity shader**. Select **Auto** for a matched profile or pick one explicitly. Choose **Export ▾ → Export for Unity…**. The editor uses SceneKit to preview PBR maps. Unity renders the profile itself.
4. In Unity choose **Tools → TextureForge → Import → High**. Select the generated material folder, then a dedicated destination folder under `Assets`. Drag `TextureForge.mat` onto a mesh with UVs, normals and tangents.

The equivalent CLI command starts with the *Moon Sigil* preset.

```sh
./bin/textureforge export --target unity --shader magic --language en --size 1024 --out work/moon
```

With a profile ID alone, TextureForge chooses its sample preset. To keep your own surface, supply `--material` or `--recipe`. Reuse an empty output directory per export. In Unity, reuse the **same destination** for a reimport. The importer keeps material and texture GUIDs and preserves tint, tiling, offset, strength, speed, depth and cutoff when the profile stays the same. The recipe controls the initial fibre angle. Imported textures and generated assignments are replaced. Keep unrelated work in separate folders.

## Profiles

| ID | Starter preset | Effect | Extra maps at High |
| --- | --- | --- | --- |
| `skin` | `skin_rose` | Soft diffuse wrap and warm transmitted light | thickness, subsurface |
| `eye` | `eye_blue` | Refracted iris depth and a smooth corneal highlight | mask, height |
| `hair` | `raven` | Two directional highlights on cutout cards | anisotropy, mask, optional flow from [Hair Studio](../../docs/HairStudio.md) |
| `fur` | `raven` | Soft backlighting and a view-dependent density layer | height, mask |
| `silk` | `brocade` | Directional thread sheen and cross-thread embroidery | anisotropy, mask |
| `velvet` | `scarlet_cloth` | Dark pile and soft grazing sheen | height |
| `leather` | `embossed` | Broad highlights and a polished coating on raised details | cavity, mask |
| `metal` | `gold_engraving` | Brushed reflections and a patterned coating | anisotropy, mask |
| `gemstone` | `crystal` | View-dependent inner facets | height, mask |
| `crystal` | `crystal` | Tinted transparency and screen-space refraction | thickness, mask |
| `iridescent` | `dragon_scales` | Angle-dependent pearlescent color | height, mask |
| `ice` | `ice` | Milky depth with a second layer of cracks | thickness, mask |
| `lava` | `lava` | Pulsing heat along the crack mask | mask |
| `organic` | `serpent` | A wet coating with soft transmission | thickness, mask |
| `magic` | `enchanted_steel` | Controllable pulsing energy within the pattern | mask |
| `holographic` | `runes` | Spectral shift and animated scan lines | mask |
| `ethereal` | `veil` | Drifting translucent edges | thickness |

**Surface inputs matter.** Use a skin generator for the tissue map, centred eye UVs for an iris, and cards with alpha for hair or fur. Silk and hair read anisotropy from the fabric and hair generators. Explicit selection keeps your source data. Applying Eye to a metal recipe cannot create an iris. The fur comparison uses a warmer, denser version of Raven on three curved mesh layers. The shader does not generate strands or geometry.

## Quality and controls

Import one material per desired quality level. For distance changes, import into different folders and assign each material to the corresponding renderer in a Unity LOD Group. Selection happens at import time. There is no additional runtime component.

| Import menu | Shader tier | Desktop texture cap | Material texture inputs |
| --- | --- | --- | --- |
| Cinematic / High | High | 8192 / 4096 | 6–8, including normals, occlusion and full detail |
| Medium | Medium | 2048 | 5–7, omitting occlusion, eye height, leather and silk detail masks |
| Low / Mobile | Low | 1024 | 4–6, also omitting the normal map and screen refraction |

The importer sets mipmaps, linear data textures and ASTC overrides for iPhone and Android. The figures count TextureForge maps bound to the material. Hair Studio cards use one additional flow map, included in the upper bound. URP supplies lighting, shadow and camera textures separately. Mobile caps are at most 2048, or 1024 on Low and Mobile.

- **Effect strength** blends the response with its base. **Effect tint** colors the additional light. The original emission map still contributes at zero strength.
- **Fibre angle** rotates the directional highlight on hair, metal and silk. The Hair Studio flow map already encodes the rotation of the strands, so the importer starts that angle at zero. **Optical depth** controls the eye, crystal and internal layers. **Motion speed** animates lava, magic, holographic and ethereal profiles. Set it to zero for repeatable comparisons.
- **Alpha cutoff** controls the silhouette on both sides of hair and fur cards. MSAA can smooth cutout edges. Crystal, holographic and ethereal surfaces use transparency and skip shadow and depth passes.
- For crystal refraction, enable **Opaque Texture** on the active URP asset or camera. The shader can sample only visible opaque background pixels. Low quality and cameras without this texture use tinted blending. The kit never changes your pipeline settings.
- These are real-time approximations for a forward URP pass. Skin uses local scattering, Eye uses an optical UV offset, and the gemstone and ice layers approximate interior depth. The secondary directional effects use the main light. URP handles the base PBR lighting. The library targets URP and does not install shaders into Blender, HDRP or the Built-in pipeline.

## Export and integration contract

`./bin/textureforge shaders` returns the [profile catalog](Shaders/TextureForgeProfiles.json). Recipes can add an optional `shader` field. A CLI argument overrides it. The default `lit` keeps the conventional workflow and needs only the importer. `auto` tries an exact generator and pattern match, then the generator, then Lit. For example, `metal.runes` resolves to Magic and ordinary metal to Metal.

```json
{"extends":"brocade","shader":"silk","rotation":90,"roughness":0.38}
```

- A full export keeps every editable map. A compact `--target unity` export keeps the complete input set for the selected profile, plus a preview. Both write `shader.json` for specialized materials. A Blender export and the fast preview omit it.
- `shader.json` version 1 records the resolved profile ID, the ordered map list, rotation in degrees and the `gl` or `dx` normal convention. The importer validates the sidecar against its installed catalog before copying any file. An export without a sidecar follows the existing Lit path. Keep OpenGL normals for that path.
- All profiles use base color with opacity in alpha, emission, and packed metallic in red with smoothness in alpha. Only color and emission use sRGB. High also uses occlusion and normals. DirectX normals in a specialized export get a green-channel flip on import. Height, thickness, anisotropy and subsurface are generated estimates.
- Game Assets MCP exposes `unity_shaders` through `textureforge_schema`. Pass `shader` to `textureforge_generate`, `textureforge_variations` or `textureforge_family`. The external host keeps the full editable map set and verifies the sidecar before handing selected maps to Unity. Shader rendering requires a host bridge that accepts `maps["shader"]` as a verified JSON file and includes the shader kit in the resulting Unity package.

## Verify the integration

Run `tests/unity/run.sh` from the repository root with a built CLI and a licensed Unity Editor. It creates a fresh project under `work/`, renders Lit and three tiers for all 17 profiles, and checks material GUIDs, missing maps, cutout shadows, anisotropy and refraction. Its final line gives the comparison folder. Override `UNITY_EDITOR`, `UNITY_VERSION` and `URP_VERSION` together for a different installation.

On a Mac with Android build support, `TF_CHECK_COMPILERS=1 tests/unity/run.sh` also compares shader texture bindings with the imported materials on Metal, Vulkan and OpenGL ES 3. Cross-compilation does not measure phone performance.
