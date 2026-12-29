# VFX Composer · TextureForge 0.7

A composition places several [VFX Studio effects](VFX-Format.md) and procedural shapes on one timeline. Each layer has its own motion, colour and visibility. A named event can move several layers together.

## Try a composition

From a built checkout, run the following commands. Use a new or empty destination for each export.

```sh
./bin/textureforge compose validate --recipe compositions/sky_chorus.json
./bin/textureforge compose bake --recipe compositions/sky_chorus.json
./bin/textureforge compose export --recipe compositions/sky_chorus.json --out work/sky
./bin/textureforge compose export --recipe work/sky/composition.json --quality mobile --out work/sky-mobile
```

- `validate` checks the whole composition and every referenced preset, including disabled layers. It returns `valid`, `id`, `duration`, `events`, `layers`, `enabled` and `effects`. The last four values count markers, authored layers, active layers and active VFX kits.
- `bake` writes the complete playback manifest to standard output. It generates no images and creates no files. When calling it from a GUI, drain standard output while the child runs. A large manifest can fill a pipe.
- `export` writes the package and returns the validation summary with an additional `out` path. Only export takes `--quality`. Choose `mobile`, `low`, `medium`, `high` (default) or `cinematic`. The profile changes the nested field and particle budgets. Motion samples stay identical.

Successful commands return JSON and exit with code 0. A handled error produces a JSON `error` on standard error and exits with code 2. Invalid input leaves the destination untouched. If an export is interrupted, retry in a fresh directory.

## Author a recipe

In this example, the pulse starts 0.8 seconds before the hit and ends 0.8 seconds after it. Move `hit` from 1.2 to 1.4 to delay the whole pulse by 0.2 seconds. For complete multi-layer examples, see [Sky Chorus](../compositions/sky_chorus.json), [Furnace Bite](../compositions/furnace_bite.json) and [Abyssal Bloom](../compositions/abyssal_bloom.json).

```json
{
  "version": 1,
  "id": "winter",
  "name": "Winter",
  "duration": 2.4,
  "events": [{"id": "hit", "time": 1.2}],
  "layers": [{
    "id": "pulse",
    "name": "Pulse",
    "enabled": true,
    "preset": "ice_orb",
    "shape": "effect",
    "anchor": "source",
    "event": "hit",
    "start": -0.8,
    "duration": 1.6,
    "color": "#76ECFF",
    "count": 1,
    "seed": 23,
    "keys": [
      {"t":0, "x":0, "y":0, "z":0, "travel":0, "scale":0.1, "alpha":0, "spin":0, "ease":"smooth"},
      {"t":1, "x":0, "y":0, "z":0, "travel":1, "scale":1, "alpha":1, "spin":180, "ease":"linear"}
    ]
  }]
}
```

Supply one UTF-8 JSON object in a regular file up to 1 MiB. All fields are required. The decoder rejects unknown or duplicate keys, trailing data, non-finite numbers and incorrect types. Use unsigned integer literals for `version`, `count` and `seed`. Ranges include both ends.

### Scene and events

- Set `version` to 1. Every `id` uses 1–64 lowercase ASCII letters, digits or underscores. Layer IDs must be unique within the layer list. Event IDs must be unique within the event list. Scene and layer names must contain visible text and no control characters.
- Set `duration` to 0.1–30 seconds. Add 0–32 `events` and 1–32 `layers`. Each event has an `id` and a `time` in seconds from zero through the scene duration. Simultaneous events are allowed.
- Use `"event": ""` for an absolute layer start. Otherwise, supply an event ID and a signed `start` offset in seconds. The resolved layer must fit inside the scene. Each layer lasts 0.05–30 seconds.
- Set `enabled` to `false` to keep a layer in the editable file and omit it from playback. A fully disabled composition bakes to an empty layer list.

### Layer appearance

| Field | Accepted values | Meaning |
| --- | --- | --- |
| `shape` | `effect`, `wing`, `jaw`, `tendril`, `ring`, `ribbon`, `burst` | A VFX kit or procedural geometry drawn by the player |
| `preset` | ID from `./bin/textureforge vfx list` | Required for every layer, so switching to an effect always has a valid source |
| `anchor` | `source`, `target`, `world` | Source point, target point or world origin |
| `count` | Integer 1–32 | Element count for procedural shapes. Each effect uses one kit. |
| `color` | sRGB `#RRGGBB` | Shape tint or base colour of the kit |
| `seed` | Integer 0–2147483647 | Repeatable variation |

### Motion keys

Provide 2–64 keys. The first `t` is 0 and the last is 1. All times must increase strictly. They are fractions of the layer duration.

| Channels | Accepted values | Meaning |
| --- | --- | --- |
| `x`, `y`, `z` | −100 to 100 m each | World-space offsets from the interpolated position |
| `travel` | 0–1 | Fraction of the path from the anchor to the target |
| `scale` | 0–12 | Overall size for geometry and a size multiplier for effects |
| `alpha` | 0–1 | Visibility multiplier |
| `spin` | −36000 to 36000 degrees | Signed angle. A change from 0 to 720 gives two complete turns. |
| `ease` | `linear`, `smooth`, `hold` | Interpolation from this key to the next |

For a segment fraction `p`, use weight `p` for linear motion and `p*p*(3-2*p)` for a smooth start and stop. A hold keeps the previous value until the next key, then takes the new value. The same weight applies to all seven numeric channels. The final key still requires an easing mode.

## Read the export

```text
winter/
  composition.json
  manifest.json
  pulse/
    effect.json
    field.png
    particles.json
    timeline.json
```

`composition.json` is a byte-for-byte copy of the input. Each enabled `effect` gets one [standard kit](VFX-Format.md) directly under its layer ID. Its preset retains the original ID, core, accent and timeline. The exporter applies the layer colour and seed, sets lift to zero and uses the selected quality. Procedural layers need no subdirectory.

`manifest.json` is written last. It matches the bytes from `compose bake` and retains `version`, `id`, `name`, `duration` and `events`. Its `layers` array keeps enabled layers in authored order. Each entry contains `id`, `name`, `shape`, `preset`, `anchor`, absolute `start`, `duration`, `color`, `count`, `seed` and `frames`.

Each frame holds `x`, `y`, `z`, `travel`, `scale`, `alpha` and `spin`. Frames are evenly spaced, including both endpoints. A layer has `floor(duration * 60 + 0.5) + 1` frames, from 4 to 1801. The example produces 97 frames. Its middle frame at the hit has travel 0.5, scale 0.55, alpha 0.5 and spin 90°. Very brief changes can fall between samples. A held step may blend across one sample interval in the player.

For playback, compute `u = (seconds - start) / duration`. Show the layer while `0 <= u < 1`. Interpolate adjacent frames at `u * (frameCount - 1)`. The world position is `lerp(anchor, target, travel) + (x, y, z)`. The editor's reference source and target are (−1, 0, 0) and (1, 0, 0). For an effect, sample the nested timeline at `u * presetDuration` and use the computed position as both endpoints. This keeps the layer in charge of travel.

## Game Assets MCP

The optional [adapter](../integrations/mcp/textureforge_vfx.py) adds `textureforge_compose` to a Game Assets host. It accepts structured recipes, bundled example IDs and verified composition asset IDs. Files and job records live in the host catalogue.

1. Call `{"operation":"schema"}` for example IDs, supported shapes and limits.
2. Call `{"operation":"inspect","example":"sky_chorus"}` to retrieve an editable recipe and counts. Pass exactly one of `example`, `recipe` or `asset` for each operation after schema.
3. Pass your modified object in `recipe` with `operation` set to `validate` to check it, or `bake` for the full sampled manifest.
4. Call `{"operation":"export","example":"sky_chorus","quality":"high"}`. Poll `job_status` with the returned `job` until the status is `done`. Setting `background` to `false` waits for the same job. The result includes `id`, the manifest `path`, all `files`, technical counts and rights.
5. Use `asset` to inspect or re-export a stored composition. Re-export creates a new record linked to the source. Register actual use with `textureforge_register`.

The host verifies hashes for the editable file, manifest and every nested kit. A cancelled or failed export leaves no partial catalogue entry. The separate `textureforge_vfx` and `textureforge_vfx_view` tools handle individual effects.

## Verify the build

Run `blood --frozen test -k Composer` for core sampling checks. After building, run `python3 tests/composer.py` for a separate reader that checks all examples, invalid input, limits, re-export and byte equality against standalone VFX kits.

For the optional adapter, use the Game Assets Python environment to run `python tests/composer_mcp.py /path/to/game-assets-mcp`. The test loads the adapter from this checkout in a host subprocess with a temporary catalogue. It exercises both VFX Studio and Composer, including cancellation and detection of a changed nested file.
