# VFX Studio

Press **⇧⌘V** to open VFX Studio in TextureForge 0.7.0. Choose **Glacier Heart** and press **Space**. Watch the crystal condense, leave the palm, break on impact and fade.

![Glacier Heart in the TextureForge editor](vfx-studio.png)

## Design a cast

1. Select an effect in the [gallery](vfx-catalog.png). The library includes five variations each of orbs, fire, frost, lightning, vortex, smoke, aura, shield, portal and impact.
2. Use **Close-up** for surface detail and **Flight** for travel. Drag to orbit and scroll to zoom. Inspect the individual layers and switch between light and dark environments.
3. Edit the attachment, diameter and lift in metres. Adjust colour, core, accent and intensity. The motion controls include spin, pulse, turbulence, particle count and shard count.
4. Click the timeline to seek. Step to adjacent sampled keys, loop the selected phase, or loop the full cast. A zero duration skips a phase. For a sustained ward, set flight to zero and bind to a palm. For a projectile, use a positive flight time and a destination in Unity.
5. Compare against the original. Save a working document with **⌘S** or save a standalone JSON recipe. Export to an unused directory, then copy the runtime kit from the File menu once per Unity project. Changing seeds creates new particle layouts without changing timing.

## Use from a script

Run from the root of a source build or use the executable inside the Mac app. The core accepts plain recipe JSON. Use **Save Recipe JSON** for the CLI if your document ends in `.textureforge`.

```sh
TF="/Applications/TextureForge.app/Contents/Resources/Engine/bin/textureforge"
"$TF" vfx list
"$TF" vfx validate --preset ice_orb
"$TF" vfx export --preset ice_orb --quality high --out "$HOME/Glacier-High"
"$TF" vfx preview --input "$HOME/Glacier-High" --time 1.54 --size 768 --no-grid --out "$HOME/Glacier.png"
```

The [Blood format](VFX-Format.md) describes the data files, preset ranges and five quality profiles. The PNG is a **linear, four-channel data texture**. Its alpha carries particle data. Always preserve all four files together.

## Inspect the result in Unity

Follow the [URP import and playback guide](../integrations/unity/VFX/README.md). Select the exported `effect.json` in the Project window and choose **Tools → TextureForge → Create VFX Prefab**. Attach a transform at the intended grip or palm centre. For a synchronised cast, drive `ForgeEffect.Sample` once per update after the skeleton has moved. The player supplies lift. An animator or the game supplies the gesture.

Blood generates the field, distribution and playback curves. The macOS editor renders them with Metal. The Unity player generates mesh batches and shades the volume, fragments, particles and shield in URP. The studio camera and illumination approximate the game. Check motion, transparency, occlusion and light on the target mesh. The shell refracts the interior field. It needs no copy of the camera colour buffer and does not distort the scene behind it.

## Game Assets MCP

The [extension](../integrations/mcp/textureforge_vfx.py) runs in an existing Game Assets MCP server. Install the three `textureforge*.py` modules together. It uses the host's catalogue, permissions, storage, jobs and cancellation. The CLI and Mac editor work offline without a server.

- Call `textureforge_vfx` with `{"operation":"schema"}`, then `{"operation":"list","query":"ice"}`.
- Inspect with `{"operation":"inspect","preset":"ice_orb"}`. Choose exactly one preset, full recipe or verified catalogue asset. Use `changes` to override individual parameters and timeline keys.
- Export with `{"operation":"export","preset":"ice_orb","changes":{"timeline":{"flight":0}},"count":3}`. Poll the returned job through `job_status`. Each variant has a new ID and a consecutive seed.
- Call `textureforge_vfx_view` with an asset ID and optional `seconds` or `trajectory`. The stored thumbnail is available without a GPU. Rendering another time uses the Metal helper.
- Pass the asset ID back to export with new changes to preserve verified parentage. Use `textureforge_register` after applying and checking the effect in the target scene.

## Reproduce the checks

After building the CLI, run `blood --frozen test` and `python3 tests/vfx.py`. The Python checks require NumPy and Pillow. On a Mac use `desktop/check.sh` to exercise editing, persistence and Metal rendering. The [Unity test harness](../tests/unity-vfx/run.sh) creates an isolated project. With a configured Game Assets MCP host, use its Python environment to run `tests/vfx_mcp.py /path/to/host/start.sh` against a disposable catalogue.
