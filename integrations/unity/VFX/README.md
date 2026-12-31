# TextureForge VFX for Unity URP

Use Unity 6 with the Universal Render Pipeline active and Linear color space. The kit includes the runtime players, two editor actions, twelve shaders and their shared HLSL. All playback is local. Refraction samples opaque color. The optional scene pass also samples depth.

## Play a combat score

[Combat Studio](../../../docs/Combat-Studio.md) uses the complete 1.1 kit, including its **Resources** folder. Versions 1 through 4 of the combat format are supported. Supply a compiled score to `ForgeDirector` and sample its stage with the host's phase and target list. Existing Composer prefabs continue to work. A recording adapter is only needed for a new preview from the editor or an agent.

Use `ForgeImpactClock` for one-shot timing and `ForgeLensState` to restore the host camera before each new sample. The host enables the opaque texture on the rendering camera while `director.NeedsOpaqueTexture` is true. Set `stage.allowRefraction` only if that copy is available. Set `stage.cameraCeiling` under low roofs and `stage.viewForward` for view-oriented wings. Mobile and reduced-motion modes skip refraction. Shatter tracks carry their sampled meshes and trajectories in the score and require no runtime plugin.

For v3, enable depth when `director.NeedsDepthTexture` is true. Preserve joint and material overrides and restore them before the next base pose. Set the camera, joint and skin bindings, supply each target's actual outcome and resolve audio through the game's mixer. Keep one `ForgeGround` for the arena and call `Begin` and `Present` even between casts. Read the [host contract](../../../docs/Combat-Studio.md#host-contract) before wiring the director.

For v4, call `director.Prepare(stage, seconds)` before sampling base motion. Use `stage.TimeFor("caster")` and `stage.TimeFor("target")` for the presentation of each character. Respect the layer sets when updating the arena and Composer. Set `stage.attackAxis`, the target's actual guard surface, and the optional outline providers before `Sample`. For shots with `fit`, set `stage.frameInset` to the occupied fraction at either vertical edge. The actor projections and worlds are local meshes. Use `ForgeReview` only for requested captures. See [Directed scenes](../../../docs/Combat-Studio.md#directed-scenes) for the staging and review workflow.

## Play a composition

1. Copy the full **VFX** folder from TextureForge 1.1 into **Assets/TextureForge/**. In the Mac app you can export the kit from the Composer file menu.
2. Open Composer with **⇧⌘K**, choose an example, then use **Export for Unity**. Copy its complete export directory under **Assets/**. Keep the nested effect directories beside **manifest.json**.
3. Select **manifest.json** and choose **Tools → TextureForge → Create Composer Prefab**. Drag the resulting prefab into the scene. Bind **Socket** and **Destination** to transforms or leave them empty to use the player position. Press Play.
4. To update the prefab, keep the same composition ID, replace the data in place, preserve Unity metadata and run the menu again. The importer refuses to overwrite a prefab that belongs to another manifest.

The editable document is **composition.json**. Blood resolves timing, samples the seven motion channels and generates the nested VFX kits. The Unity player reads the exported **manifest.json**. It needs no runtime compiler. Objects are positioned in world space with Y up.

```csharp
// With Auto Play off, bind a caster and an opponent, then start the sequence.
player.Bind(palm, opponent);
player.Play();

// Alternatively, give a replay or animation controller ownership of the clock.
player.Sample(player.CueTime("hit"), palm.position, opponent.position);
player.Stop();
```

`Play()` raises `Marker` once for each crossed event in chronological order. By default `Sample(seconds, source, target)` takes over silently. Pass a fourth argument with the previous timestamp to dispatch forward crossings during manual playback. Call `Stop()` on interruption. Let the host simulation own damage and rewards. Disable **Use Lights** if the scene already manages local lights. For mobile, export with the mobile profile and enable **Reduced Detail** on the component to simplify procedural geometry.

For a moving group, set `targetRadiusScale` to fit the footprint of target-anchored rings and tendrils without changing their height. The default is 1.

To load from a Resources folder, call `LoadResources("VFX/Example")` on a component with Auto Play off. Keep the same directory structure and set every nested field.png to linear colour with alpha preserved. The menu importer configures the textures for prefab users.

## First effect

1. Copy the entire **VFX** folder into **Assets/TextureForge/** once. Keep **Editor**, **Resources** and **Runtime** together. Remove duplicate installations when upgrading.
2. Export a preset or recipe from TextureForge. From the repository root, an example is `./bin/textureforge vfx export --preset ice_orb --out work/glacier`. Use a new or empty destination for each export.
3. Copy the exported folder under Assets. Keep **effect.json**, **field.png**, **particles.json** and **timeline.json** in the same folder.
4. In the Project window select **effect.json**. Choose **Tools → TextureForge → Create VFX Prefab**. Unity creates and selects **ice_orb.prefab** beside the export. For other recipes the filename uses the recipe ID.
5. Drag the prefab into a scene visible to the camera. Set **Socket** and **Destination** in the Inspector if needed. Press Play to run the sequence. Generated geometry appears during playback.

For a new version, replace just the exported data in the same folder and run the menu again. Keep the ID and the existing Unity metadata. The importer preserves the prefab GUID and local component settings. It rejects an unrelated prefab at the destination. A different ID creates a separate prefab. Use separate folders for side-by-side variants and quality levels. Editor automation can call `TextureForge.VFX.Editor.ForgeEffectImporter.Create("Assets/Glacier/effect.json")`.

## Control playback

A socket is a transform attached to the animated palm, weapon or body. Configure the relevant transform in the Inspector or call `Bind`. Without a socket the player uses its own transform. World bindings capture the start position on Play. Other bindings follow the socket until launch. Lift is measured along world Y. The player ignores inherited scale and rotation to keep shapes and distances in metres. Use **Size Multiplier** for uniform scaling, including lift and light radius.

```csharp
using TextureForge.VFX;
using UnityEngine;

public sealed class CastEffect : MonoBehaviour
{
    public ForgeEffect spell;
    public Transform palm;
    public Transform enemy;

    public void BeginCast()
    {
        spell.Bind(palm, enemy);
        spell.Play(true);
    }

    public void Launch() => spell.Release(enemy.position);
    public void Cancel() => spell.Stop();
}
```

Turn off **Auto Play** on the prefab for this example. Call the methods from animation events. The generated light has no shadows. Disable **Use Light** if your application handles lighting through `Center`, `Energy`, `LightColor` and `LightRadius`. The latter and `LiftMetres` are unscaled recipe values.

- `Play()` runs once using scaled game time. `Play(true)` holds a stable middle frame while the procedural layers keep moving. A zero-length hold skips this behavior.
- `Release()` starts the release stage and follows the bound destination. `Release(worldTarget)` locks a world position. An absent destination keeps the cast at its source. A recipe with zero flight stays at the source for every stage.
- `Stop()` immediately hides the layers and light and keeps geometry for reuse. Disabling the component stops it. Destroying the owner releases generated objects, materials and meshes.
- `Sample(seconds, origin, target)` takes manual control of a frame, including when seeking backward. Pass the raw world socket before lift and the final world destination. Keep the launch origin fixed during flight for a straight trajectory. `SampleNormalized(progress, origin, target)` uses a fraction of the full duration in [0, 1].
- `Stage`, `StageProgress`, `Elapsed`, `Duration`, `StageStart(ForgeStage.Impact)` and `IsPlaying` support synchronization. Stages are Appear, Charge, Hold, Release, Flight, Impact, Residue and Fade. Zero-duration stages are skipped. The player makes no gameplay decisions.

To use data references directly, add `ForgeEffect` to an active GameObject, set `AutoPlay = false` and call `Configure(effect, field, particles, timeline)` with three TextAssets and a Texture2D in the indicated order. Configure once, then sample or play repeatedly. Set the field texture to Default, linear data, input alpha, transparency processing off, repeat wrapping, mipmaps, trilinear filtering and uncompressed RGBA. The prefab menu applies these settings automatically. Alpha stores fine sparks, so preserve RGB where alpha is zero.

## Quality and rendering

The export controls particle counts and field resolution. Mobile, Low, Medium, High and Cinematic use 64, 128, 256, 512 and 1024 pixel fields respectively. The player also scales shell tessellation, strip segments, atmospheric layers and the orb shader sample count. Changing the recipe alone leaves the sidecar data stale. Re-export the entire set.

The shell and fractured prisms are 3D meshes. Camera-facing wisps, sparks and trails are batched by depth policy. Facets write depth first, atmospheric layers sit behind the shell, and foreground highlights test against its depth. The orb stops writing depth as it breaks up so the impact flash fills its centre. The shield blends its lattice without writing depth. As with other transparent meshes, intersecting effects and unrelated transparent objects can change the blend order. Evaluate the intended camera and tone mapping in the destination project.

The ten generators cover orb, fire, frost, lightning, vortex, smoke, aura, shield, portal and impact. They consume the same exported timeline and particle distribution. The Unity shaders and geometry implement the final appearance for URP. They target real-time rendering, so results can vary with platform, exposure and preview renderer.

## Verify from source

Run `tests/unity-vfx/run.sh` from the TextureForge repository with a built CLI and a licensed Unity Editor. It creates a new temporary project, imports through the actual menu, renders all 50 presets and five orb quality levels, checks seeking and allocation, protects unrelated prefabs and runs an automated Play mode cast. Logs and PNGs stay under the printed work directory. Set `TF_KEEP_PROJECT=1` to keep the generated project. Set `TF_CHECK_COMPILERS=1` on a Mac with Android build support to compile Metal, Vulkan and OpenGL ES 3 variants. Cross-compilation does not measure phone performance.

Tested editor and pipeline versions are Unity 6000.7.1f1 and URP 17.7.0. Override `UNITY_EDITOR`, `UNITY_VERSION` and `URP_VERSION` together for a different installation.
