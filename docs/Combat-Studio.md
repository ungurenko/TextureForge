# Combat Studio 1.1

A combat recipe describes one ability. The game supplies its cast phase, contact phase, live transforms, targets and camera. Combat Studio maps those inputs onto one timeline. An existing hit, a revive or a delayed shock wave stays under the game's control. The Unity player reads the exported JSON and runs offline.

## Try it locally

Build the CLI with `./build.sh`. The core commands use Python 3.9 or later and its standard library. The optional fracture worker has a separate environment. The included [Static orchard](../combat/storm.json) sends three spiral ribbons into a formation, chains a bolt between targets and raises shards at contact.

```sh
bin/textureforge combat schema
bin/textureforge combat validate --recipe combat/storm.json
bin/textureforge combat export --recipe combat/storm.json --out work/orchard
```

Choose a fresh output directory for each export. The result contains `recipe.json`, `high/storm_a2.json` and `mobile/storm_a2.json`. Keep the source for edits. Set the player's `stage.reduced` flag on mobile to also reduce mesh detail.

The [Obsidian eclipse](../combat/impact.json) example includes a shot, tempo, a rising slab, a crater and a pressure wave. To validate or edit it, run `bin/textureforge combat validate --recipe combat/impact.json`. To compile a score with a `shatter` track, point `TF_PHYSIKA_PYTHON` to a Python executable with Physika and NumPy. The tested environment uses Python 3.12 and Physika 0.4.2. The compiler also detects `~/AI/game-assets-mcp/.physika-env/bin/python` and otherwise tries its own Python executable. There is no automatic installation or network request.

```sh
bin/textureforge combat export --recipe combat/impact.json --out work/eclipse
python3 -B tests/combat.py
python3 -B tests/combat_physics.py
TF_CHECK_IMPACT=1 tests/unity-vfx/run.sh
```

[Hollow sky](../combat/tempest.json) demonstrates the version 3 scene tracks. Keyed motion needs the MotionForge 0.2 executable when exporting or verifying a take. Set `TF_MOTIONFORGE` or use the bundled `bin/motionforge`, a sibling `../MotionForge/bin/motionforge` or `motionforge` on PATH, in that order. The Mac build includes the binary and license when both are available in the sibling project or `TF_MOTIONFORGE_ROOT`. The compiler bakes parent-local deltas into MFR2. The Unity player loads the samples directly.

```sh
bin/textureforge combat validate --recipe combat/tempest.json
python3 -B tests/combat_scene.py --motion
```

[Hollow sun](../combat/director.json) is a self-contained version 4 example. It holds an arm, changes the shot at a cut, animates both performers and projects an animated double. Run `bin/textureforge combat validate --recipe combat/director.json` and `python3 -B tests/combat_direction.py --motion --cli` to check the authoring path with the built CLI and MotionForge. Run `textureforge --version` to identify the installed engine before choosing the recipe format.

In the Mac editor press **⇧⌘J**. Choose **Abilities** to load another score, open a recipe or connect a trusted Unity project. Select a row to change its marker, offset, duration, peak, strength or trajectory. The orange line marks the hit. **Save as** validates a fresh copy. **Unity export** produces both quality profiles. Choose **+** above the tracks to insert a shot, tempo, optical mask, fracture, crater, vortex or wings. Edit the parameters on the right. The editor keeps a linked peak or split on its marker when the duration changes. Undo also covers added and removed tracks. When a project has a recording adapter, choose a speed and **Record in Unity**. Select a thumbnail, scrub the movie or step a frame at a time. **Impact** returns to the first contact. **Play** opens the selected movie with audio.

The editor looks up a capture by recipe format. Use `work/combat/gallery-1.1/<id>` for version 4, `gallery-1.0/<id>` for version 3, `gallery-0.9/<id>` for version 2 and `gallery/<id>` for version 1. For a v4 ability, **Takes** also lists the alternate sources from `ArtSource/VFX/CombatAlternatives/<id>/<name>.json`. Its recordings live at `gallery-1.1/alternatives/<id>/<name>`. Prefix the path inside that gallery with `blockout/` for the clean performance. Select **Blockout** to inspect contact or switch to the prior version for a matched reference. The active source must match the capture. Choose the reference, step through a hit, or select the split icon and drag the boundary. The equivalent CLI command is `bin/textureforge combat compare --left 1.0 --right CURRENT_TAKE --out NEW_DIRECTORY`. Retake a revision before comparing edits. Match speed, camera cut, scenario, solo mode and form.

For a named encounter, **Compare to 1.0** looks up `gallery-1.0/variants/<id>/<scenario>`. Record extra profiles with the archived 1.0 player in `work/combat/references/1.0/`. The relative path matches the current gallery. In order, use one of `short/`, `fast/`, `x2/` or `x3/` for an alternate speed or cut, then `base/`, `mobile/` and `steady/` when applicable. Append the ability ID for a standard encounter, or `variants/<id>/<scenario>` for another encounter. For example, the old triple-speed mobile capture is `references/1.0/x3/mobile/<id>`. The editor, CLI and MCP use the same paths. If a matching recording is missing, the version shortcut is unavailable. To compare explicit takes, pass both folders or take IDs.

### Watch without the version labels

When the connected project has alternative recordings, open **Takes → Blind comparison**. The eye icon opens the same window. The order is shuffled on each opening. The window uses the current recording, its matching gallery alternatives and the prior version if the same encounter and playback profile exist. Blockouts are compared only to blockouts. Each source and its stored take must agree. Clips must match on the capture profile, dimensions, fps, frame count, target count, contact and recorded outcomes for all recipients. Movie digests are checked before playback.

Manual recordings from version 1.0 show battle controls for the first frame of the lead-in. The blind player and comparison exports repeat the first clean frame for that opening tick when the cue sheet confirms a manual lead-in. The comparison result records that count per side in `opening_hold`. The original file, action frames, clip boundaries and audio stay intact.

Press Space to play or pause the sequence. Select a take to keep the current local frame while switching. Use the arrow keys to step, **Impact** to jump to contact, or choose quarter and half speed. Pick the most convincing take or choose **No difference** to show the names. The selection stays in memory and closes with the window. It does not update a recipe, report or project default.

## Agent workflow

The Game Assets host calls `textureforge.register(m)`. Keep `textureforge_combat.py`, `textureforge_scene.py`, `textureforge_fracture.py`, `textureforge_direction.py` and `textureforge_review.py` next to `textureforge.py`. The host entry point resolves the adapters relative to its actual file, including when linked into the host. Restart the host after updating its tools. Pass the JSON object returned by each edit into the next call.

| Tool | Input and result |
|---|---|
| `combat_inspect` | With no arguments, returns the schema, example and available ability IDs. With `ability`, returns joint names and parents, clip frame counts, sounds, layer IDs, available alternatives and the authored source. Set `alternative` to one of the returned IDs to load it. |
| `combat_direct` | Accepts `recipe` and optional `changes`. Replaces only the supplied top-level properties. Start from the example and change its ID to a catalog ability. |
| `combat_pose` | Adds or revises a `track` with a bone rotation or a target reaction. |
| `combat_effect` | Adds or revises a `track` by ID, including light, camera and sound. |
| `combat_shot` | Adds or tunes one camera track. Use a world anchor, orbit, pitch, bank, push, zoom, look and kick. |
| `combat_tempo` | Sets one hold and a smooth recovery at the first contact. |
| `combat_distort` | Applies a moving optical mask with a distortion style, radius, aspect ratio and pixel strength. |
| `combat_fracture` | Adds a `shatter` track for a collision bake. A new track uses the floor by default. |
| `combat_bind` | Patches `binding` by track ID. Checks named bones against the configured project. |
| `combat_choreograph` | Adds local rotation and translation keys for up to 32 joints. Each `curve` has a bone and increasing `keys` with `at`, `turn` and/or `move`. |
| `combat_contact` | Uses a three-joint chain for `plant` or `reach`, measures `strike`, aims a `glance`, or moves each recipient with `brace`, `lift`, `pull` or `kneel`. |
| `combat_force` | Defines one of up to eight world-space forces. Choose `gravity`, `shock`, `vortex`, `pressure`, `rise`, `wind` or `repel`. |
| `combat_secondary` | Follows a force with a list of joints. Set lag in seconds, frequency in Hz, damping, axis and swing in degrees. |
| `combat_environment` | Places geometry such as ash, flames, cloth, links, bubbles, a passing leviathan or feathers. Use `framing` to choose field, portrait or both. |
| `combat_surface` | Changes terrain relief and leaves a mark for up to 12 seconds. Overlap hot and wet patches for steam, or storm and water for arcs. |
| `combat_sequence` | Sets a series of shots with subject, pose, focus, blur and cut. Use one sequence or one `shot`. |
| `combat_atmosphere` | Controls exposure, saturation, glow, fog, tint, shafts and contact shadow. |
| `combat_stylize` | Applies a short impact frame, smear, joint trail, pose echoes, rim, stretch, speed lines, heat, dissolve, ward or fissure. |
| `combat_audio` | Places a spatial `cue` from the catalog or changes bus levels with a `mix` envelope. |
| `combat_variant` | Gates existing cue IDs with a condition, optional minimum count and inversion. Use `scope: "each"` on the linked cue for one outcome per recipient. |
| `combat_director` | Adds a camera plan. Choose an aim point, eye position, roll, field of view, hard cut, focus and silhouette fit per key. |
| `combat_action` | Sets keyed poses, travel, foot locks, scale or a mass-dependent response for one performer. |
| `combat_layers` | Hides named host, Composer and score layers within a time window. |
| `combat_time` | Remaps one channel's time. Equal adjacent output values hold it still. |
| `combat_world` | Creates a temporary environment with its own horizon and geometry. |
| `combat_actor` | Poses a projected mesh of the caster or defender. Optionally pin it to a joint and limit its radius. |
| `combat_blockout` | Records a clean performance with camera, timing, paired movement and contacts, without decorative layers. |
| `combat_review` | Takes `recipe` and `take_id`. Returns measured errors, missing observations, outcome flags, audio timing and frame numbers to inspect. Add `blockout_id` for a matched pixel comparison. |
| `combat_preview` | Records a local Unity take at `speed` 1, 2 or 3, with optional `mobile`, `awake`, `solo`, `steady`, `scenario` and `cut` controls. Returns a take ID, paths, a contact sheet and frame measurements. |
| `combat_analyze` | Checks both profiles, marker agreement, delayed targets and optional Composer jaw closure. Supply `take_id` for the capture of this exact compiled score. |
| `combat_compare` | Takes `left` and `right` preview IDs. Use `left="1.0"`, `left="0.9"` or `left="0.8"` for a gallery reference. Requires matching ability, speed, form, contact frame, dimensions, fps and target count. Returns a side-by-side video with audio from the right and a paired sheet. |
| `combat_export` | Writes both scores and source to a new local directory. Integration into the game stays explicit. |

For a CLI edit, put the patch into a file and run the matching command. Agent tools use the same compiler.

```sh
printf '%s\n' '{"id":"first","from":"eyes","scope":"each"}' > work/aim.json
bin/textureforge combat bind --recipe combat/storm.json --changes work/aim.json > work/aimed.json
bin/textureforge combat analyze --recipe work/aimed.json
```

## Cinematic controls

Each typed tool takes `recipe` and a partial `track` with an ID. The CLI uses the suffix after `combat_` as the command. The first 0.9 track promotes a v1 source to v2. A scene track promotes the recipe to v3. A directed track or v4-only field promotes it to v4. Each edit returns a new document. Use explicit offsets for free timing or `sync` to align the peak. A duration, split or peak edit without an explicit offset preserves that link.

| Track | Meaning and limits |
|---|---|
| `shot` | At most one. Set `from` and `height` for the subject, `orbit` ±38°, `pitch` ±18°, `bank` ±7°, `push` ±2.8 m, `zoom` ±14° of vertical field-of-view reduction, `look` and `power` 0–1, `kick` 0–0.44 m. A framing check reduces the movement near screen boundaries. |
| `tempo` | One at the first hit. `duration` 0.015–0.65 s includes `freeze` 0–0.14 s. Motion resumes at `rate` 0.12–1 and follows smoothstep to full speed. Added time in seconds is `freeze + (duration - freeze) * (1 - rate) / 2`. |
| `distort` | `style` is `shock`, `heat`, `vortex` or `prism`. Set `pixels` 0–48 at 1080p, `aspect` 0.12–3, `width` 0.01–1, `radius` 0.02–12 m. This samples the opaque scene underneath transparent effects. High only. |
| `shatter` | Up to three tracks. Choose `form` plate, halo or shell, and `style` obsidian, iron, pearl or gold. Version 4 also accepts `basalt`. Set `from` to floor, feet, origin or center. Use 6–32 bodies and a 0.15–3 s lifetime. `split` is the release fraction 0–0.85 and the point aligned by `sync`. |
| `crater`, `vortex`, `fan` | A cooling fissure with ejecta, a contracting spiral with a dark core, or two banks of curved feathers. Use `count` 3–32. A fan can face `to: "view"` or a world anchor. |

The fracture worker uses a disk or spherical Voronoi partition for a plate or shell, and jittered radial wedges for a halo. Use `radius` 0.15–6 m, `width` for thickness, `gap` 0.005–0.6 for clearance and `hollow` 0.12–0.86 for the halo's inner radius ratio. A shell centre must be at least one radius above ground. Set `burst` −10 to 12 m/s (negative for collapse), `lift` −4 to 13 m/s, downward `gravity` −15 to 45 m/s², `spin` 0–30 rad/s and `bounce` 0–0.9. Bakes use a fixed seed, eight substeps and 60 samples per second. The TFR1 payload contains indexed meshes and transform samples. It simulates collisions among pieces and with a flat floor. It does not damage arbitrary level geometry or react to moving characters after baking.

## Build a scene

Start from `scene_example` in the schema. Give it a catalog ID, then replace the example joints, attachments and clip names with ones from `combat_inspect` for that actor. Keep a single contact marker. Write a matching body motion first and record it with `--solo`. A limb uses its actual three joints, ordered from root to tip. A striker can use `from: "cast"` for a hand socket or `blade` for the end of a tool. Keyframe `at` runs from 0 to 1 within the track. Use strictly increasing values between the two neutral endpoints. The default motion pivot is 0.5.

Send a field through the same space as the actor. Place a `force` near the hand or target, add a `secondary` track for hair or cloth joints and a few `environment` elements. These sample the same field as a moving stream. A baked fracture retains its own collision simulation. Choose a `surface` with a limited radius and tune its persistence with the next action visible.

Start a sequence at `at: 0`. Mark a discontinuity with `cut: true` and choose `blend`, `veil`, `wing`, `smoke` or `flash`. Focus 0 follows the shot anchor. A hero portrait can use `framing: "portrait"` on an atmosphere, environment or stylize track with an actor anchor. Keep the impact readable without a full-screen flash. Use `audio` with `style: "mix"` for temporary changes to music, voice, ambience and effects. A single `cue` can specify a clip, pitch, pan, spatial amount, reverb, bass and low-pass cutoff.

Add the affected cues first. Set `include` to a list of their IDs on a variant. For example, link a crack to `broken` and a small deflection to `absorbed`. A track can have one gate. Only `base`, `awakened` and `burning` are known before impact. A resolved cue must start at or after the hit. Use `arrival: true` on an individual recipient's cue when damage travels across the formation. The current schema lists supported conditions and styles.

```sh
bin/textureforge combat inspect --ability "$ABILITY"
bin/textureforge combat preview --ability "$ABILITY" --solo --out work/motion
bin/textureforge combat preview --ability "$ABILITY" --cut full --out work/final
bin/textureforge combat review --ability "$ABILITY" --take work/final
bin/textureforge combat compare --left 0.9 --right work/final --out work/pair
```

Set `TF_COMBAT_PROJECT` and `ABILITY` first. The last command requires a matching 0.9 recording. Record a short or fast cut with `--cut short` or `--cut fast`. Test reduced geometry separately with `--mobile`. Only use `--scenario NAME` for entries listed by the project.

## Directed scenes

Start with the recipient's visible guard, the direction of travel and a single contact. Author the performance in a clean take. Add effects once the silhouette alone conveys the outcome. Use the same score, speed, form, scenario, shake setting, quality and cut to record the final and its blockout. The checks reject differences in these settings.

```sh
bin/textureforge combat inspect --ability "$ABILITY"
bin/textureforge combat blockout --ability "$ABILITY" --out work/clean-11
bin/textureforge combat preview --ability "$ABILITY" --out work/final-11
bin/textureforge combat review --ability "$ABILITY" --take work/final-11 --left work/clean-11
bin/textureforge combat compare --left 1.0 --right work/final-11 --out work/pair-11
```

Set `TF_COMBAT_PROJECT` to a trusted project with a capture adapter. The comparison needs a recorded 1.0 reference. Add `--alternative NAME` to select an alternate source on any command that takes `--ability`. Run `preview` and `blockout` again with `--steady`, `--mobile`, `--speed 2` and `--speed 3` as separate checks. In a connected game, confirm that the title bars, subtitles and menu still fit, and that skipping or ending the shot returns control to the game.

- **Director.** A score has one camera controller. Replace a `shot` or `sequence` when adding `director`. Start `plans` at normalized time 0. Use up to 32 keys. Blend `aim` to `other` using `mix`. The eye is relative to that aim unless `eyeFrom` supplies another anchor. Offsets and positions use metres in `actor`, `strike`, `camera` or `arena` space. Use `weight: 0` to hand the image back to the game. A cut holds the previous key up to the boundary. Set `focus` to `caster`, `target`, `pair` or `auto`. At `fit: 1` the field camera uses both live outlines and the host's vertical inset. Use less for intentional close-ups.
- **Action.** Set `performer` to `caster`, `weapon` or `target`. A `blocking` key accepts `at`, `move`, `turn`, `scale` and a target torso `bend`. Use `scaleBone` for isolated exaggeration. `plantFeet` preserves the two foot positions sampled before the action. MotionForge `curves` apply on top of the pose in `add` mode. In `replace` mode the keyed rotations are absolute local rotations. On heterogeneous targets use blocking and bend. Target mass attenuates displacement. One all-speed, mobile-enabled reach from `cast` to `contact` may request a `guardHeight` in metres. The host chooses the actual contact on the defender.
- **Time.** Choose `caster`, `weapon`, `target`, `camera`, `debris`, `particles`, `world` or `actor` for `channel`. A normalized `remap` starts at (0,0), ends at (1,1) and never moves backwards. Include an identity key at contact if the window crosses it. Select a track's `clock` for an explicit override. Leave sound, damage and global control tracks on their own schedules. Use `playback` groups `full`, `fast` and `all` for speed-specific staging. The `fast` group covers both `stage.quick` and `stage.fast`. The `full` group plays when neither flag is set. Use `all` for shared constraints such as contact. A time channel cannot have concurrent remaps in one group.
- **Layers.** Set `hide` to a list of IDs from `composer`, `arena_fx`, `arena_lights`, `extras`, `scenery`, `layer:<composer_id>` or `track:<cue_id>`. Hosts can map an ability to a Composer source in `Tools/ForgeProject/combat-compositions.json`. Reset temporary visibility each frame and on cancellation.
- **World and actor.** Choose `forge`, `abyss`, `bridge`, `dawn` or `void`. Worlds occupy exclusive windows within one frame and playback group. A projected `double`, `spirit` or `titan` follows a real animated mesh. A `pin` such as `cast` places that joint at the moving anchor. A positive `falloff` limits the projection to a radius around it. The game allocates no combatant or hit for an image.
- **Contact dressing.** `stylize/temper` heats the span between distinct anchors. `environment/spatter` emits sparks and `shatter/basalt` breaks a cooling surface. Gate newly applied burning with `ignited`. The `burning` condition counts stacks at cast. Use `feed` only after the actual heal. Keep the 64-track budget in mind.

## Timing and bindings

- Versions 1 through 4 accept a lowercase `id`, a name, duration in seconds, up to 32 event times including `hit` and 1–64 tracks. Run `combat schema` for field defaults. Event offsets can be negative.
- A track starts at `events[event] + offset`. For a pulse, gain rises to `power` at `peak` and then falls. Directed actions, projections and worlds use `blendIn` and `blendOut` as fractions of the track. Optional `sync` names a marker. A peak that misses it by more than 1/60 s fails validation. For sound the onset is the peak.
- Bind `from` and `to` to `origin`, `cast`, `eyes`, `blade`, `contact`, `floor`, `center`, `feet`, `body` or `bone:<name>`. Frame positions use world metres. `feet` and `body` follow the indexed target.
- `single` samples once. `each` repeats for each recipient. `chain` uses each preceding endpoint as the next source and requires positive `stagger`. Set `arrival` on an after-hit `each` track to follow the game's individual wave arrival phases.
- `stream`, `link` and `blades` support line, arc, spiral, seek and bolt paths. Use `count` for a swarm and `seed` for reproducible variation. Other shapes are seal, crown, shards, plume, fracture and nova. `mobile: false` omits a detail on the reduced profile.
- Other common track kinds are pose, reaction, camera, light and sound. For rotations, `height`, `turns` and `radius` give X, Y and Z degrees. A camera track requests a dolly in metres. The built-in point light uses the strongest contribution. A v3 host can collect multiple lights with `illuminate`. Audio references catalog entries. Supply the previous phase only for forward playback.

## Host contract

Copy the complete [VFX kit](../integrations/unity/VFX) into a Unity 6 URP project. Create one `ForgeDirector` per active score, reuse a `Stage` and refresh its world points each sample. Restore additive pose and camera changes before evaluating the next base pose. Implement `rotate`, `dolly` and `sound` in the host. Fill the joint map once per rig with keys such as `bone:head`. Pass up to 16 targets. Stop on cancellation and dispose on teardown.

```csharp
var director = new TextureForge.VFX.ForgeDirector(gameObject, score.text);
var stage = new TextureForge.VFX.ForgeDirector.Stage { count = 1 };
stage.cast = hand.position;
stage.targets[0] = new TextureForge.VFX.ForgeDirector.Target {
    feet = enemy.position, body = chest.position, reaction = chest, arrival = hitPhase
};
director.Sample(stage, phase, hitPhase, previousPhase);
```

For versions 2 through 4, keep a `ForgeImpactClock` for the action. Reset on a new cast, trigger it once **after** resolving the first hit, and advance the action by `clock.Advance(dt, enabled)` while recovering. Advance neither the clock nor the action on pause. Keep audio and input on their own clocks. Set `stage.impactAge = clock.Age` for real-time recoil. Seek silently with no previous phase. Do not treat repeated samples of the held pose as new damage or new sounds.

Capture the base camera with `new ForgeLensState(camera)`. Assign `stage.shot = shot => shot.Apply(camera, stage)`. Restore the base transform, field of view and asymmetric projection before the next base shot, including on cancellation. Supply `stage.cameraCeiling` for low environments and `stage.viewForward` for wings. Supply `stage.illuminate` for a host light buffer or use the pooled point light. Only enable `stage.allowRefraction` with URP opaque color available. Request it from the camera when `director.NeedsOpaqueTexture` or another effect needs it. Return to the project's setting on release. Set `stage.comfort` and disable the clock on skip, fast playback or reduced motion. The `reduced` detail profile omits refraction and retires secondary fragments early.

In v3, bind `stage.lens`, `actor`, `skin`, the joint map and the target reaction transforms, feet, skins and outcome flags. Use `preserve` to save each changed transform once before the director touches it, then unwind saved transforms before the next base pose. Restore material overrides on interruption as well. Use `refreshSockets` after joint changes and `materialize` for the character shader. Supply `audio` and `mix` callbacks, route them through the user's sound preferences and clear the mix after the cast. Use `cut` to reset transient camera state. Set `portrait`, `awake`, `fuel`, `revivals`, `quick`, `fast`, `solo` and `targets[i].result` from presentation state. The clock still belongs to the game.

Keep one `ForgeGround` per arena. Call `Begin(visualTime, castSerial, reduced)` each frame, sample the active director when present, then call `Present()`. Keep stepping between actions, clear at a location or encounter boundary and dispose on teardown. A receiving ground shader may read `Deformation` as world X, world Z, radius and signed travel strength. The effect is visual. Navigation and collision surfaces remain unchanged. Enable depth on the URP camera when `NeedsDepthTexture` is true and opaque color for `NeedsOpaqueTexture`. Restore both settings when released.

For a v4 host, set `stage.presentationTime` in score seconds, including the advancing time during a held pose. Call `director.Prepare(stage, stage.presentationTime)` before evaluating legacy layers, then use `stage.TimeFor` and `director.PhaseAt` to sample base motion. Consume `stage.hidden` and `stage.hiddenComposition`, using the actual project layer IDs. Supply `stage.preserve` and `stage.refreshSockets` so edits cannot accumulate between samples. Assign the feet, target masses, attack rotation, outlines and lens. Set `stage.frameInset` from the space already occupied by the HUD. A value of 0.075 reserves 7.5% at each vertical edge of a fitted shot. Use `stage.steadyDirector` only to retain planned shots in a host profile with shake disabled. The host is responsible for a static reduced-motion option. Restore actors, renderers, lights, lens and stage on every cancellation path. Clear direction state with `stage.ClearDirection()`.

For recordings, set `TF_COMBAT_PROJECT` or pass `--project` to a trusted project. Configure its `Tools/ForgeProject/combat-catalog.json` with an `actors` dictionary (bones and frames per actor) and a `sounds` array. Put editable recipes under `ArtSource/VFX/Combat/<actor>_a<slot>.json` for slots 1–3. The Mac app can also read the local Game Assets project path.

A recording invokes the project's `Tools/ForgeProject/combat-preview.sh` with the ability ID, unique label, speed and form. It passes a temporary score path in `TF_COMBAT_SCORE` and the quality flag in `TF_VFX_MOBILE`. The v3 adapter also receives `TF_COMBAT_CUT`, `TF_SOLO_MOTION` and `TF_COMBAT_SCENARIO`. Version 4 adds `TF_COMBAT_STEADY`. A project may provide a `Tools/ForgeProject/combat-scenarios.json` dictionary of ability IDs, then preset IDs with `en`, `ru` and optional `awakened` fields. Allow only known combinations in the recording script. The adapter must use a disposable profile and produce `work/tests/<label>/{movie.mp4,combat.tsv,cues.tsv,capture.tsv}`. Successful takes are copied into the chosen destination before removing that scratch directory. Recording and comparison require FFmpeg.

The capture header uses width, height, fps, frame count, sample rate and stereo pair count, tab-separated. Each combat row records frame, ability, phase, hit, targets, active, vertices, outside and overlap. Require exactly one first contact per take. Inspect the video and the nine-frame sheet as well. Projected target centres can flag framing problems but cannot establish full visibility of geometry or legibility of an effect.

The 0.9 adapter also records `impact_age`, `held`, `delay`, `shot`, `fov`, `optics`, `bodies` and `actions`. A held sample includes the exact release boundary when motion is still zero. The timestamped delay measures elapsed time more accurately than counting such samples. Run `combat analyze --recipe FILE --take DIRECTORY` or pass a take ID to the agent to check the score digest, hold continuity, action count, camera range, body count and refraction frames. Comparison preserves both recordings' clocks, extends only the shorter tail with the final frame and trims or pads the right-hand audio to the output duration.

## Review a recording

A capture from 1.0 onward stores SHA-256 digests of the movie and its tabular data, its source, compiled score, `review.json` and `report.json`. A changed recipe or replacement movie requires another recording. `combat review` repeats the checks and returns `valid`, warnings, measured values and the frames to inspect. A missing measurement appears separately in `checks_not_observed`. Check the motion and final images by eye.

The v4 adapter can render a 224 × 126 subject mask using `ForgeReview` after the final camera and poses have been sampled. Record the mask and per-subject isolated pixel counts with the clock values, actor and target positions, field of view, shot focus and contact point. The review distinguishes frame area from visible fraction. Visibility is the fraction of the isolated, on-screen subject that remains in a combined depth pass with the other characters. It cannot certify headroom beyond the frame or detect clipping by the HUD. A missing measurement stays unavailable.

For repeatable camera and pose checks, advance the pre-roll in fixed steps, even while the previous sound is fading in real time. Under the same battle seed, player and profile, compare the `combat.tsv`, `capture.tsv` and `cues.tsv` digests returned by two independent previews. They check geometry and masks, the recording clock, and the timing of sound events. Video bytes and ambient sound may differ. The live test uses `TF_COMBAT_DIRECTION=malgar_a3` together with the Game Assets host and the game project to exercise this path.

A matched blockout also measures brightness on pixels shared by each subject across the two renders. A difference of at least 64 levels on a 0–255 scale counts as a change. Glare requires an increase of at least 64 and a final value of at least 224. Exposure and color grading affect both estimates. Inspect each flagged frame in motion. Phase differences quantify actor and camera movement. Only a viewer can judge the performance.

The optional TSV columns `foot_cm`, `miss_cm`, `mask`, `pose_step` and `backdrop_m` report planted foot drift, contact distance, estimated target coverage, largest angular step and clearance from the portrait backdrop. Current review thresholds are 2 cm, 6 cm, 65%, 35° per sample and zero clearance. The review also checks for off-screen or overlapping centres, more than 18% near-white samples in a 96 × 54 frame, and unconditional single-hit sound cues more than a frame away. The latter uses playback events. Listen to the recording for balance and perceived timing. Results, fuel and revivals in the take help verify why an alternate cue fired.
