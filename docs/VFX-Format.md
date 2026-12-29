# VFX recipe and export format · TextureForge 0.6

A version 1 recipe describes one visual effect. The Blood CLI turns it into a field texture, particle and shard distributions, a sampled animation and a copy of the recipe. The desktop preview and the [Unity URP player](../integrations/unity/VFX/README.md) read the same four files. Each player supplies its own geometry, lighting and shaders, so check the final appearance in the target scene.

## Use the CLI

Run these commands from a built checkout. Choose a new or empty folder for each export.

```sh
./bin/textureforge vfx list
./bin/textureforge vfx validate --recipe vfx/presets/ice_orb.json
./bin/textureforge vfx export --preset ice_orb --out work/glacier
./bin/textureforge vfx export --recipe work/glacier/effect.json --quality mobile --out work/glacier-mobile
```

- `vfx list` returns the catalogue version, count and full recipes in `items`, ordered by ID. The [50 presets](../vfx/presets/) include five designs for each generator.
- `vfx validate` and `vfx export` accept exactly one of `--preset ID` and `--recipe PATH`. Validation checks a recipe without writing files. Both commands return `valid`, `id`, `generator`, `quality`, `size`, `particles`, `shards`, `duration` and `frames`. The two counts reflect the selected quality. Export also returns `out`.
- Only export accepts `--quality`. It validates the original recipe first, then applies the override to the exported copy. For a different seed or palette, edit a copy of the recipe and export that file.
- Success returns JSON on standard output and exits with code 0. A handled failure returns a JSON `error` on standard error and exits with code 2. A non-empty destination is left untouched. If an export is interrupted, choose a fresh folder before retrying.

On macOS with the Metal preview helper installed, render a frame from the exported folder. Choose a new PNG filename. Use `./bin/textureforge vfx preview --help` for camera options.

```sh
./bin/textureforge vfx preview --input work/glacier --out work/glacier.png --size 768 --time 1.54 --no-grid
```

## Recipe

Start with [Glacier Heart](../vfx/presets/ice_orb.json). For an effect that stays at its source, set `timeline.flight` to zero. Set `timeline.impact` to zero as well to skip the burst. [Amber Bastion](../vfx/presets/shield_amber.json) uses this pattern. [Striking Sparks](../vfx/presets/impact_flash.json) starts immediately at impact.

Supply one UTF-8 JSON object in a regular file. Both the source and the normalized recipe must fit within 64 KiB. Every field below is required. Names are case-sensitive. Duplicate keys, extra keys, invalid types, non-finite numbers and trailing data are errors. Integer fields use unsigned JSON integer literals. All ranges include both endpoints.

| Key | Accepted value | Meaning |
| --- | --- | --- |
| `version` | `1` | Recipe schema version |
| `id` | 1–64 characters from `a-z`, `0-9`, `_` | Stable ID. The preset filename must match it. |
| `name`, `nameRu` | Nonblank strings without control characters | English and Russian display names |
| `generator` | `orb`, `fire`, `frost`, `lightning`, `vortex`, `smoke`, `aura`, `shield`, `portal`, `impact` | Field structure and player geometry |
| `seed` | Integer 0–2147483647 | Repeatable field and distributions. Keep this value as an integer to preserve adjacent large seeds. |
| `quality` | `mobile`, `low`, `medium`, `high`, `cinematic` | Sampling and particle budget |
| `binding` | `palm`, `weapon`, `body`, `world` | Intended attachment. Assign the actual socket in the player. |
| `color`, `core`, `accent` | sRGB strings `#RRGGBB` | Base, bright centre and secondary colour |
| `diameter` | 0.02–8 m | Reference diameter at full size |
| `lift` | −2–4 m | Vertical displacement from the socket in world space |
| `opacity`, `mist` | 0–1 | Opacity and mist amount |
| `intensity` | 0–6 | Brightness multiplier |
| `spin` | −720–720 degrees per second | Signed rotation rate |
| `pulse` | 0–10 Hz | Pulse frequency |
| `particles`, `shards` | Integers 0–512 and 0–64 | Requested counts at High quality |
| `lightRadius` | 0–10 m | Radius of the optional local light. Zero disables it. |
| `speed` | 0.01–8 | Internal flow speed. Stage durations stay fixed. |
| `spread` | 0.01–5 | Radial spread multiplier |
| `turbulence` | 0–2 | Field distortion and motion variation |
| `timeline` | Object with the eight durations below | Seconds for each stage |

## Quality

| Quality | Field size | Particle and shard scale | Glacier Heart particles / shards |
| --- | --- | --- | --- |
| `mobile` | 64 × 64 | 25% | 8 / 2 |
| `low` | 128 × 128 | 45% | 14 / 4 |
| `medium` | 256 × 256 | 70% | 22 / 6 |
| `high` | 512 × 512 | 100% | 32 / 9 |
| `cinematic` | 1024 × 1024 | 125% | 40 / 11 |

Scale each count independently and round to the nearest integer, with ties rounded up. Zero stays zero. Positive counts have a minimum of one and a maximum of 512 particles or 64 shards. Lower levels retain a prefix of each higher-level distribution. Changing the number of particles leaves the shard distribution unchanged. The timeline is identical at every quality.

## Exported folder

Keep the four files together. Regenerate the complete folder after editing a recipe. The standalone data package has no executable code. [Install the Unity kit](../integrations/unity/VFX/README.md#first-effect) once in a Unity project, then import each export by selecting its `effect.json`.

### effect.json

This is the editable recipe with the effective quality and original requested counts. It is written last. Use it as the entry point when importing or generating a variant.

### field.png

A square, tileable, linear RGBA8 data texture. Use repeat wrapping, preserve the alpha channel and keep colour conversion and alpha premultiplication disabled. Pixels with zero alpha still carry valid RGB data. Unity's prefab importer sets these options.

| Channel | Data |
| --- | --- |
| R | Low-frequency wisps and flow |
| G | Fine structures, including branching fractures, flame edges, arcs and shield rims. One marks a bright seam. |
| B | Facet or cell value |
| A | Small isolated flecks |

The generator, seed, turbulence and quality determine the field. The player supplies colour from the recipe. Samples lie at texel centres, so the first and last columns are neighbours across a repeat. Duplicating the outer rows or columns would flatten the pattern at each wrap.

### particles.json

The object has two arrays, `particles` and `shards`. Their lengths are the actual counts. Each entry supplies six numbers for a player to position and animate a mote or shard.

| Key | Range | Meaning |
| --- | --- | --- |
| `phase` | 0–1 | Starting angle in turns |
| `radius` | 0–1 | Normalized distance from the centre |
| `height`, `tilt` | −1–1 | Relative height and orientation variation |
| `size`, `rate` | 0.4–1.6 | Size and motion multipliers |

### timeline.json

The recipe stores each stage length in seconds, from 0 to 30. At least one stage must have positive duration. The total must be positive at single precision. A zero length skips the stage. A skipped flight keeps the effect at its source, even if a destination exists.

| Stage | Recipe key | Behaviour |
| --- | --- | --- |
| 0 | `appear` | Grow from zero |
| 1 | `charge` | Build energy and settle after a slight overshoot |
| 2 | `hold` | Maintain unit size and energy while the player animates the interior |
| 3 | `release` | Compress before launch |
| 4 | `flight` | Move from the lifted origin to the destination with increasing speed |
| 5 | `impact` | Flash, expand, then fragment |
| 6 | `residue` | Let the remaining light and fragments disperse |
| 7 | `fade` | Reduce size and energy to zero |

The exported object contains a `frames` array ordered by `time` in seconds. Every frame includes the integer `stage`, local `progress` from 0 to 1, diameter multiplier `size`, brightness multiplier `energy`, path fraction `travel` and fragment spread `scatter`. The latter two range from 0 to 1. Multiply the recipe diameter by `size` and the recipe intensity by `energy`. The terminal frame sets size and energy to zero, including when fade is skipped.

The track uses a 60 Hz grid with additional keys at stage boundaries and at the impact flash. Each other stage lasting at most 1/60 s gets a midpoint key. The last sample is exactly at the total duration. Times that coincide after conversion to a 32-bit float share a key. Extremely short phases near the end of long sequences can merge at that precision. Readers should accept 2–14,416 samples.

Find the two adjacent timestamps and interpolate the continuous values between them. Use the stage durations to resolve the current stage and progress at boundaries. Calculating the frame index as `floor(time * 60)` would skip the extra keys. Sampling a short flash more often than the display refresh rate can preserve its peak in the data, but the display still has to draw a frame during the flash.

For `ice_orb`, flight starts at 2.44 s and reaches the target at 3.00 s. The light peaks at 3.0352 s. The final key is at 3.91 s. The track contains 243 keys.

## Check a build

Run `blood --frozen test -k VFX` for the core tests. After building the CLI, run `python3 tests/vfx.py` with NumPy and Pillow. It decodes the 250 preset and quality combinations, checks timeline precision, repeat edges, count scaling, invalid input and deterministic re-export. The [Unity test](../integrations/unity/VFX/README.md#verify-from-source) exercises import and playback.
