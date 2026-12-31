"""TextureForge tools for Game Assets MCP. Inputs are catalog IDs, never paths."""
from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import time
import uuid
from typing import Annotated, Any, Literal, get_args

from pydantic import BaseModel, ConfigDict, Field
from mcp.server.fastmcp import Image

Color = Annotated[str, Field(pattern=r"^#[0-9a-fA-F]{6}$")]
Unit = Annotated[float, Field(ge=0, le=1, allow_inf_nan=False)]
Seed = Annotated[int, Field(ge=0, le=1_000_000_000)]
Scale = Annotated[int, Field(ge=1, le=128)]
Language = Literal["en", "ru"]
Backend = Literal["auto", "cpu", "metal"]
ShaderId = Annotated[str, Field(pattern=r"^[a-z]{2,32}$")]
Profile = Literal["Cinematic", "High", "Medium", "Low", "Mobile"]
Channel = Literal["basecolor", "normal", "roughness", "metallic", "height", "ao", "emission", "opacity",
                  "metallic_smoothness", "smoothness", "cavity", "curvature", "mask", "thickness", "subsurface", "anisotropy", "flow", "strand"]
Filter = Literal["seamless", "stylize", "blur", "erode", "dilate", "horizontal", "edges"]
Size = Annotated[int, Field(ge=32, le=8192)]


class StrictModel(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, allow_inf_nan=False)


class Layer(StrictModel):
    id: str
    type: Literal["scratches", "engraving", "dirt", "edge_wear", "rust", "emission", "color", "noise", "dust", "snow", "moss", "burn", "blood", "water", "corruption", "paint_damage"]
    color: Color
    opacity: Unit
    enabled: bool
    blend: Literal["normal", "multiply", "screen", "overlay", "soft_light", "add", "subtract", "difference", "min", "max", "height", "mask"]
    seed: Seed
    mask: str = ""
    locked: bool = False
    group: str = ""


class Node(StrictModel):
    id: str
    op: Literal["perlin", "worley", "value", "wave", "add", "multiply", "max", "min", "invert", "constant"]
    a: str = ""
    b: str = ""
    value: Unit = 0.5
    scale: Scale = 8
    seed: Seed = 0


class Recipe(StrictModel):
    version: Literal[1]
    name: str = Field(min_length=1, max_length=100)
    category: str = Field(min_length=1, max_length=80)
    generator: str = Field(min_length=1, max_length=80)
    pattern: str = Field(min_length=1, max_length=80)
    shader: ShaderId = "lit"
    description: str = Field(max_length=1000)
    tags: list[str] = Field(max_length=32)
    origin: Literal["TextureForge"] = "TextureForge"
    dependencies: list[str] = Field(default_factory=list, max_length=0)
    seed: Seed
    resolution: Annotated[int, Field(ge=32, le=8192)]
    color: Color
    accent: Color
    roughness: Unit
    metallic: Unit
    scale: Scale
    depth: Unit
    wear: Unit
    micro: Unit
    glow: Unit
    rotation: Literal[0, 90, 180, 270]
    shape: Unit = 0.5
    thickness: Unit = 0.46
    clump: Unit = 0.55
    curl: Unit = 0.18
    flyaway: Unit = 0.18
    taper: Unit = 0.70
    grayness: Unit = 0.0
    spread: Unit = 0.35
    mirror: bool = False
    units: Literal["m"] = "m"
    tile_size: Annotated[float, Field(gt=0, le=10000, allow_inf_nan=False)] = 1.0
    layers: list[Layer] = Field(max_length=64)
    graph: list[Node] = Field(max_length=64)


def cli():
    from registry import PROJECT
    path = Path(os.environ.get("TEXTUREFORGE_CLI", PROJECT / "Tools/TextureForge/bin/textureforge")).resolve(strict=True)
    if not path.is_file() or not os.access(path, os.X_OK):
        raise ValueError("TextureForge CLI is not executable")
    return str(path)


def presets():
    result = subprocess.run([cli(), "list"], capture_output=True, text=True, timeout=30, check=True)
    data = json.loads(result.stdout)
    if not isinstance(data, dict) or not isinstance(data.get("presets"), list):
        raise ValueError("Unexpected TextureForge preset list")
    return data


def families(language=None):
    folder = (Path(cli()).parent.parent / "families").resolve(strict=True)
    result = {}
    for path in sorted(folder.glob("*.json")):
        path.resolve(strict=True).relative_to(folder)
        result[path.stem] = json.loads(path.read_text())
    if (language or os.environ.get("TEXTUREFORGE_LANGUAGE")) == "en":
        translations = json.loads((folder.parent / "locales/en.json").read_text())["families"]
        for key, spec in result.items():
            if key in translations:
                for field in ("name", "motif"):
                    spec[field] = translations[key][field]
    return result


def run_engine(args, cancelled=None, label="TextureForge"):
    """Use a separate process group so cancellation also stops a Blender child."""
    return _run_engine(args, cancelled, label, 1800, ValueError)[0]


def invoke(args, cancelled=None, timeout=900, label="TextureForge"):
    return _run_engine(args, cancelled, label, timeout, RuntimeError)


def _run_engine(args, cancelled, label, timeout, failure):
    start = time.monotonic()
    with subprocess.Popen([cli(), *map(str, args)], start_new_session=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True) as proc:
        try:
            until = time.monotonic() + timeout
            while True:
                if cancelled and cancelled(True):
                    raise InterruptedError(label + " cancelled")
                if time.monotonic() >= until:
                    raise TimeoutError(label + " job timed out")
                try:
                    output, err = proc.communicate(timeout=0.35)
                    break
                except subprocess.TimeoutExpired:
                    continue
        except BaseException:
            if proc.poll() is None:
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                try:
                    proc.wait(3)
                except subprocess.TimeoutExpired:
                    try:
                        os.killpg(proc.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    try:
                        proc.wait(1)
                    except subprocess.TimeoutExpired:
                        pass
            raise
        if proc.returncode:
            raise failure(label + " failed: " + (err or output)[-1600:])
        return json.loads(output), round((time.monotonic() - start) * 1000)


def verified(asset):
    from db import get, verify_tree, license_info
    a = get(asset)
    verify_tree(asset)
    if not license_info(asset)["commercial_confirmed"]:
        raise ValueError("Asset has unverified usage rights: " + asset)
    check_provenance(a, set())
    return a


def verified_file(a, channel):
    maps = a.get("maps") or {}
    raw = maps.get(channel) or (a.get("path") if channel == "basecolor" and not maps else None)
    if not raw:
        raise ValueError("Asset has no " + channel + " map")
    return verified_artifact(a, raw, channel)


def verified_artifact(a, raw, label):
    from db import resolve, sha
    path = resolve(raw)  # Resolves symlinks and restricts files to catalog roots.
    primary = resolve(a["path"])
    expected = a.get("sha256") if path == primary else (a.get("hashes") or {}).get(str(path))
    if not expected or sha(path) != expected:
        raise ValueError("Unverified or changed artifact: " + label)
    return str(path), expected


def check_provenance(a, seen):
    from db import get
    if a["id"] in seen:
        raise ValueError("Cyclic TextureForge provenance")
    seen = seen | {a["id"]}
    inputs = a.get("textureforge_inputs") or {}
    hashes = a.get("textureforge_input_hashes") or {}
    if set(inputs) != set(hashes):
        raise ValueError("Incomplete TextureForge input provenance")
    for channel, expected in hashes.items():
        parent = get(inputs[channel])
        if verified_file(parent, channel)[1] != expected:
            raise ValueError("TextureForge input changed: " + channel)
        check_provenance(parent, seen)
    source = a.get("textureforge_source")
    if source:
        parent = get(source["asset"])
        if verified_file(parent, source["channel"])[1] != source["sha256"]:
            raise ValueError("TextureForge source channel changed: " + source["channel"])
        check_provenance(parent, seen)


def rights(asset):
    from db import license_info
    info = license_info(asset)
    return {k: info[k] for k in ("license", "commercial_confirmed", "attribution")}


def reserve(size, count=1):
    # Follow the catalog's disk reserve before starting a large batch.
    from transfer import space
    space(size * size * 40 * count + 16 * 1024**2)


def input_maps(asset, use_maps=True):
    if not asset:
        return {}, []
    a = verified(asset)
    maps = a.get("maps") or {}
    source, _ = verified_file(a, "basecolor")
    source = Path(source)
    if source.suffix.lower() not in {".png", ".jpg", ".jpeg", ".tga", ".webp"}:
        raise ValueError("Input asset must provide a base color image")
    result = {"basecolor": str(source)}
    if use_maps:
        for channel in ("height", "roughness"):
            if maps.get(channel):
                result[channel] = verified_file(a, channel)[0]
    return result, [asset]


def computation(out, filename="metal.json"):
    path = out / filename
    return json.loads(path.read_text()) if path.is_file() else {"backend": "cpu"}


def publish_folder(out, deps, inputs=None, filter_name=None, family=None, elapsed_ms=None, input_digests=None):
    from db import db, get, put, record_file, sha, license_info
    recipe_file = out / "recipe.json"
    actual = Recipe.model_validate_json(recipe_file.read_text()).model_dump()
    maps = {k: str(out / (k + ".png")) for k in get_args(Channel) if (out / (k + ".png")).is_file()}
    if not all(k in maps for k in ("basecolor", "normal", "roughness", "metallic")) or not (out / "preview.png").is_file():
        raise RuntimeError("TextureForge output is missing required maps or preview")
    quality_file = out / "quality.json"
    quality = json.loads(quality_file.read_text()) if quality_file.is_file() else None
    files = [*maps.values(), str(recipe_file), str(out / "preview.png")]
    cards = {k: str(out/k) for k in ("card.obj", "card_lod1.obj", "card_lod2.obj", "card.mtl") if (out/k).is_file()}
    files.extend(cards.values())
    shader_file = out / "shader.json"
    shader = None
    if shader_file.is_file():
        shader = json.loads(shader_file.read_text())
        if shader.get("version") != 1 or not shader.get("maps") or set(shader["maps"]) - maps.keys():
            raise RuntimeError("Incomplete TextureForge shader export")
        files.append(str(shader_file))
    if (out / "sources.json").is_file():
        files.append(str(out / "sources.json"))
    if quality:
        files.append(str(quality_file))
    compute = computation(out)
    inputs = inputs or {}
    rec = dict(id="local:tf-" + uuid.uuid4().hex, provider="local", kind="material", title=actual["name"],
               tags=actual["tags"], description=actual["description"], maps=maps, preview=str(out / "preview.png"),
               textureforge_cards=cards, textureforge_shader=str(shader_file) if shader else None,
               textureforge_recipe=actual, textureforge_input=inputs.get("basecolor"), textureforge_inputs=inputs,
               textureforge_input_hashes=input_digests or {},
               textureforge_compute=compute, textureforge_filter=filter_name, textureforge_family=family, quality=quality, elapsed_ms=elapsed_ms,
               dependencies=deps, input_hashes={i: get(i).get("sha256") for i in deps},
               changes={"tool": "TextureForge", "recipe": actual, "inputs": inputs, "filter": filter_name, "family": family},
               license="inherited" if deps else "original", author="TextureForge procedural generation",
               terms="Original procedural output; input rights are listed in dependencies.",
               hashes={f: sha(f) for f in files}, **record_file(maps["basecolor"]))
    with db() as c:
        a = put(c, rec)
    return {**{k: a[k] for k in ("id", "path", "maps", "preview", "sha256", "dependencies")},
            "cards": cards, "shader": shader, "seed": actual["seed"], "compute": compute, "quality": quality, "elapsed_ms": elapsed_ms,
            "license": license_info(a["id"])["license"], "rights": rights(a["id"])}


def generate(p, cancelled=None):
    from registry import HOME
    material, recipe = p.get("material"), p.get("recipe")
    if bool(material) == (recipe is not None):
        raise ValueError("Provide exactly one of material or recipe")
    if material and material not in presets()["presets"]:
        raise ValueError("Unknown preset")
    if recipe is not None:
        recipe = Recipe.model_validate(recipe).model_dump()
    if recipe:
        default_recipe = recipe
    else:
        folder = (Path(cli()).parent.parent / "presets").resolve(strict=True)
        preset = (folder / (material + ".json")).resolve(strict=True)
        preset.relative_to(folder)
        default_recipe = json.loads(preset.read_text())
    reserve(p.get("size") or default_recipe.get("resolution", 512), p.get("count") or 1)
    sources, deps = input_maps(p.get("input_asset"), p.get("use_source_maps", True))
    from db import sha
    if sources:
        from db import get
        parent = get(p["input_asset"])
        input_digests = {channel: verified_file(parent, channel)[1] for channel in sources}
    else:
        input_digests = {}
    if p.get("filter") and not sources:
        raise ValueError("A source asset is required for filtering")
    out = HOME / "derived" / ("textureforge-" + uuid.uuid4().hex)
    cmd = ["variations" if p.get("count") else "generate"]
    if material:
        cmd += ["--material", material]
        if p.get("language"):
            cmd += ["--language", p["language"]]
    else:
        # Recipe input is kept outside the output directory, which must be empty.
        import tempfile
        with tempfile.NamedTemporaryFile(mode="w", suffix=".json", dir=HOME / "staging", delete=False) as f:
            json.dump(recipe, f, ensure_ascii=False)
            recipe_path = Path(f.name)
        cmd += ["--recipe", str(recipe_path)]
    cmd += ["--out", str(out), "--backend", p.get("backend", "auto")]
    if p.get("shader") is not None:
        cmd += ["--shader", p["shader"]]
    if p.get("size") is not None:
        cmd += ["--size", str(p["size"])]
    if p.get("seed") is not None:
        cmd += ["--seed", str(p["seed"])]
    if p.get("count"):
        cmd += ["--count", str(p["count"])]
    if p.get("filter"):
        cmd += ["--filter", p["filter"]]
    for channel, flag in (("basecolor", "--input"), ("height", "--height-input"), ("roughness", "--roughness-input")):
        if channel in sources:
            cmd += [flag, sources[channel]]
    try:
        metrics, elapsed = invoke(cmd, cancelled)
    except BaseException:
        shutil.rmtree(out, ignore_errors=True)
        raise
    finally:
        if recipe is not None:
            recipe_path.unlink(missing_ok=True)
    inputs = {k: p["input_asset"] for k in sources}
    if any(sha(path) != input_digests[channel] for channel, path in sources.items()):
        raise ValueError("Input map changed while TextureForge was running")
    elapsed = metrics.get("elapsed_ms", elapsed)
    if p.get("count", 0) > 1:
        return {"assets": [publish_folder(out / str(i), deps, inputs, p.get("filter"), elapsed_ms=elapsed, input_digests=input_digests)
                           for i in range(p["count"])], "elapsed_ms_total": elapsed}
    return publish_folder(out, deps, inputs, p.get("filter"), elapsed_ms=elapsed, input_digests=input_digests)


def image_source(asset, channel):
    a = verified(asset)
    path = Path(verified_file(a, channel)[0])
    if path.suffix.lower() not in {".png", ".jpg", ".jpeg", ".tga", ".webp"}:
        raise ValueError("Expected an image asset")
    return str(path), a


def image_operation(p, cancelled=None):
    from db import db, get, put, record_file, sha, license_info
    from registry import HOME
    path, source = image_source(p["asset"], p["channel"])
    source_digest = verified_file(source, p["channel"])[1]
    source_rights = license_info(p["asset"])
    if p["action"] == "analyze":
        metrics, elapsed = invoke(["analyze", "--input", path], cancelled)
        if sha(path) != source_digest:
            raise ValueError("Source map changed while TextureForge was running")
        return {"analysis": metrics, "elapsed_ms": elapsed, "license": source_rights["license"],
                "rights": {k: source_rights[k] for k in ("license", "commercial_confirmed", "attribution")},
                "seed": (source.get("textureforge_recipe") or {}).get("seed", source.get("textureforge_seed")), "source": p["asset"]}
    out = HOME / "derived" / ("textureforge-process-" + uuid.uuid4().hex)
    reserve(p["size"])
    try:
        metrics, elapsed = invoke(["process", "--input", path, "--filter", p["filter"],
                                   "--size", str(p["size"]), "--out", str(out), "--backend", p.get("backend", "auto")],
                                  cancelled)
    except BaseException:
        shutil.rmtree(out, ignore_errors=True)
        raise
    file = out / "result.png"
    compute = computation(out, "filter-metal.json")
    if sha(path) != source_digest:
        raise ValueError("Source map changed while TextureForge was running")
    if not file.is_file():
        raise RuntimeError("TextureForge process did not produce result.png")
    rec = dict(id="local:tf-" + uuid.uuid4().hex, provider="local", kind="texture",
               title=source["title"] + " · " + p["filter"], preview=str(file),
               dependencies=[p["asset"]], input_hashes={p["asset"]: get(p["asset"])["sha256"]},
               license="inherited", terms="See dependencies", author="TextureForge processing",
               changes={"tool": "TextureForge", "operation": "process", "filter": p["filter"], "channel": p["channel"]},
               textureforge_compute=compute, textureforge_seed=(source.get("textureforge_recipe") or {}).get("seed", source.get("textureforge_seed")),
               textureforge_source={"asset": p["asset"], "channel": p["channel"], "sha256": source_digest},
               hashes={str(file): sha(file)}, quality=metrics, elapsed_ms=elapsed, **record_file(file))
    with db() as c:
        a = put(c, rec)
    return {"id": a["id"], "path": a["path"], "preview": a["preview"], "quality": metrics,
            "elapsed_ms": elapsed, "compute": compute, "seed": rec["textureforge_seed"],
            "license": license_info(a["id"])["license"], "rights": rights(a["id"])}


def family(p, cancelled=None):
    from registry import HOME
    specs = families(p.get("language"))
    if p["family"] not in specs:
        raise ValueError("Unknown family")
    reserve(p["size"], len(specs[p["family"]]["presets"]))
    out = HOME / "derived" / ("textureforge-family-" + uuid.uuid4().hex)
    language = ["--language", p["language"]] if p.get("language") else []
    shader = ["--shader", p["shader"]] if p.get("shader") else []
    try:
        _, elapsed = invoke(["family", *language, *shader, "--family", p["family"], "--rarity", p["rarity"],
                             "--size", str(p["size"]), "--out", str(out), "--backend", p.get("backend", "auto")],
                            cancelled)
    except BaseException:
        shutil.rmtree(out, ignore_errors=True)
        raise
    meta = {"id": p["family"], "rarity": p["rarity"], "spec": specs[p["family"]]}
    assets = [publish_folder(out / name, [], family=meta, elapsed_ms=elapsed) for name in specs[p["family"]]["presets"]]
    return {"family": meta, "assets": assets, "elapsed_ms_total": elapsed}


def execute(p, cancelled=None):
    action = p["action"]
    if action == "vfx":
        import textureforge_vfx
        return textureforge_vfx.execute(p, cancelled)
    if action == "studio":
        import textureforge_studio
        return textureforge_studio.execute(p, cancelled)
    if action == "generate":
        return generate(p, cancelled)
    if action in {"analyze", "process"}:
        return image_operation(p, cancelled)
    if action == "family":
        return family(p, cancelled)
    if action == "variations":
        if bool(p.get("material")) == bool(p.get("asset")):
            raise ValueError("Provide one preset or TextureForge asset")
        request = dict(p)
        if p.get("asset"):
            a = verified(p["asset"])
            if not a.get("textureforge_recipe"):
                raise ValueError("Asset has no TextureForge recipe")
            request.update(recipe=a["textureforge_recipe"], input_asset=a.get("textureforge_input"),
                           filter=a.get("textureforge_filter"),
                           use_source_maps=bool(set(a.get("textureforge_inputs") or {}) & {"height", "roughness"}))
        return generate(request, cancelled)
    if action == "edit":
        a = verified(p["asset"])
        if "textureforge_recipe" not in a:
            raise ValueError("Asset has no TextureForge recipe")
        recipe = {**a["textureforge_recipe"], **(p.get("changes") or {})}
        if p.get("seed") is not None:
            recipe["seed"] = p["seed"]
        return generate({"recipe": recipe, "backend": p.get("backend", "auto"), "input_asset": a.get("textureforge_input"),
                         "filter": a.get("textureforge_filter"),
                         "use_source_maps": bool(set(a.get("textureforge_inputs") or {}) & {"height", "roughness"})},
                        cancelled)
    if action == "render":
        from registry import HOME
        import blender_bridge
        import unity_bridge.textureforge as unity_tf
        a = verified(p["asset"])
        maps = a.get("maps", {})
        supported = {"basecolor", "normal", "roughness", "metallic", "height", "ao", "emission", "opacity", "metallic_smoothness"}
        if p["engine"] == "unity" and a.get("textureforge_shader"):
            manifest = verified_artifact(a, a["textureforge_shader"], "shader.json")[0]
            supported = set(json.loads(Path(manifest).read_text())["maps"])
            if "shader" not in getattr(unity_tf, "CHANNELS", ()):
                raise RuntimeError("This host needs the TextureForge shader-aware Unity bridge.")
            maps = {k: verified_file(a, k)[0] for k in supported}
            maps["shader"] = manifest
        else:
            maps = {k: verified_file(a, k)[0] for k in maps if k in supported}
        out = HOME / "derived" / ("tf-render-" + uuid.uuid4().hex)
        out.mkdir()
        if p["engine"] == "unity":
            return unity_tf.run(maps, str(out), p["profile"])
        blender_maps = {k: v for k, v in maps.items() if k != "metallic_smoothness"}
        return blender_bridge.run({"op": "material", "maps": blender_maps, "shape": p.get("shape", "sphere"), "size": 512}, str(out))
    raise ValueError("Unknown TextureForge action")


def register(m):
    import jobs
    import textureforge_studio
    import textureforge_vfx
    textureforge_studio.register(m)
    textureforge_vfx.register(m)
    # The Game Assets host may symlink just the original adapter modules.
    # Resolve siblings against the physical engine checkout in either layout.
    import importlib.util
    path = Path(__file__).resolve().with_name("textureforge_combat.py")
    spec = importlib.util.spec_from_file_location("textureforge_combat",path)
    combat = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(combat)
    combat.register(m)
    from db import register as register_asset
    from transfer import lockfile

    @m.tool()
    def textureforge_schema(language: Language | None = None) -> dict[str, Any]:
        """List local presets and return the validated TextureForge recipe schema."""
        return {**presets(), "engine": invoke(["doctor"])[0], "families": families(language),
                "unity_shaders": invoke(["shaders"])[0], "recipe_schema": Recipe.model_json_schema()}

    @m.tool()
    def textureforge_library(query: Annotated[str, Field(max_length=180)] = "",
                             generator: Annotated[str, Field(pattern=r"^[a-z_]{0,40}$")] = "",
                             category: Annotated[str, Field(pattern=r"^[a-z_]{0,40}$")] = "",
                             language: Language | None = None,
                             offset: Annotated[int, Field(ge=0)] = 0,
                             limit: Annotated[int, Field(ge=1, le=50)] = 12) -> dict[str, Any]:
        """Search the installed Material Library in English or Russian. Use a result id as material."""
        args = ["library"]
        for flag, value in (("--query", query.strip()), ("--generator", generator),
                            ("--category", category), ("--language", language)):
            if value:
                if value.startswith("--") or "\0" in value:
                    raise ValueError("Invalid search text")
                args.extend((flag, value))
        page, _ = invoke(args)
        end = offset + limit
        return {"total": page["count"], "items": page["items"][offset:end],
                "next_offset": end if end < page["count"] else None}

    @m.tool()
    async def textureforge_generate(material: str | None = None, recipe: Recipe | None = None,
                                    input_asset: str | None = None, size: Size | None = None,
                                    seed: Seed | None = None, filter: Literal["seamless", "stylize"] | None = None,
                                    use_source_maps: bool = True, background: bool = False, backend: Backend = "auto",
                                    language: Language | None = None, shader: ShaderId | None = None) -> dict[str, Any]:
        """Generate and catalog a material from one preset or recipe. Use shader="auto", "lit" or a profile ID from textureforge_schema."""
        p = dict(action="generate", backend=backend, language=language, shader=shader, material=material, recipe=recipe.model_dump() if recipe else None,
                 input_asset=input_asset, size=size, seed=seed, filter=filter, use_source_maps=use_source_maps)
        return await jobs.submit("textureforge", p, background)

    @m.tool()
    async def textureforge_variations(material: str | None = None, asset: str | None = None,
                                      count: Annotated[int, Field(ge=2, le=12)] = 4, size: Size | None = None,
                                      seed: Seed | None = None, background: bool = False, backend: Backend = "auto",
                                      language: Language | None = None, shader: ShaderId | None = None) -> dict[str, Any]:
        """Generate and catalog 2–12 consecutive seeds from a preset or a TextureForge asset. Language applies to presets."""
        return await jobs.submit("textureforge", dict(action="variations", backend=backend, language=language, shader=shader, material=material, asset=asset,
                                                        count=count, size=size, seed=seed), background)

    @m.tool()
    async def textureforge_family(family: Literal["order", "celestial", "chimera", "immortal", "depths"],
                                  rarity: Literal["common", "rare", "relic"] = "rare", size: Size = 512,
                                  background: bool = False, backend: Backend = "auto",
                                  language: Language | None = None, shader: ShaderId | None = None) -> dict[str, Any]:
        """Generate and catalog a faction's material family with a shared rarity."""
        return await jobs.submit("textureforge", dict(action="family", backend=backend, language=language, shader=shader, family=family, rarity=rarity, size=size), background)

    @m.tool()
    async def textureforge_analyze(asset: str, channel: Channel = "basecolor", background: bool = False) -> dict[str, Any]:
        """Analyze a verified catalog image or channel. Metrics are image heuristics, not physical measurements."""
        return await jobs.submit("textureforge", dict(action="analyze", asset=asset, channel=channel), background)

    @m.tool()
    async def textureforge_process(asset: str, filter: Filter, channel: Channel = "basecolor", size: Size = 512,
                                   background: bool = False, backend: Backend = "auto") -> dict[str, Any]:
        """Filter a verified image channel and catalog the result with inherited rights."""
        return await jobs.submit("textureforge", dict(action="process", backend=backend, asset=asset, channel=channel,
                                                        filter=filter, size=size), background)

    @m.tool()
    async def textureforge_edit(asset: str, changes: dict[str, Any] | None = None,
                               seed: Seed | None = None, background: bool = False, backend: Backend = "auto") -> dict[str, Any]:
        """Create a new material from a cataloged recipe. Change fields or seed for a variation; original stays intact."""
        return await jobs.submit("textureforge", dict(action="edit", backend=backend, asset=asset, changes=changes, seed=seed), background)

    @m.tool()
    def textureforge_preview(asset: str):
        """Return the real generated preview for visual inspection."""
        a = verified(asset)
        if not a.get("preview"):
            raise ValueError("Asset has no preview")
        path, _ = verified_artifact(a, a["preview"], "preview")
        return [json.dumps({"asset": asset, "preview": path}), Image(path=path)]

    @m.tool()
    async def textureforge_render(asset: str, engine: Literal["blender", "unity"],
                                  profile: Profile = "High", shape: Literal["sphere", "plane", "complex"] = "sphere",
                                  background: bool = False) -> dict[str, Any]:
        """Render verified maps in isolated Blender or import and render in the isolated URP lab."""
        return await jobs.submit("textureforge", dict(action="render", asset=asset, engine=engine,
                                                       profile=profile, shape=shape), background)

    @m.tool()
    def textureforge_register(asset: str, game_object: str) -> dict[str, Any]:
        """Record actual usage in the current project after verifying rights and all source hashes."""
        a = verified(asset)
        if "textureforge_recipe" not in a and a.get("textureforge_kit") != 1 and a.get("textureforge_vfx") != 1:
            raise ValueError("Expected a TextureForge material, kit or effect")
        with lockfile("receipts"):
            return register_asset(asset, game_object)
