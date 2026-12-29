"""Material Studio for Game Assets MCP. Every modification creates a new catalog asset."""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import tempfile
import time
from typing import Annotated, Any, Literal
import uuid

from mcp.server.fastmcp import Image
from pydantic import Field

import textureforge as tf

ID = re.compile(r"[A-Za-z0-9_-]{1,64}\Z")
MARK = set("id kind variant enabled effect material color opacity value radius hardness symmetry angle aspect pattern mask seed points".split())
EDITABLE = set(tf.Recipe.model_fields) - {"origin", "dependencies", "version"}
MAPS = ("preview", "basecolor", "normal", "roughness", "metallic", "height", "mask", "emission", "ao",
        "smoothness", "metallic_smoothness", "flow", "anisotropy", "opacity", "shader_mask", "cavity",
        "curvature", "subsurface", "thickness")
OPTIONS = {
    "material": {"id", "preset", "changes", "image_asset", "clone"},
    "bind": {"part", "material", "variant"},
    "part": {"part", "name", "group", "vertex_mix"},
    "variant": {"id", "name", "clone"},
    "layer": {"part", "layer", "image_asset", "index"},
    "remove": {"part", "id"},
    "move": {"part", "id", "index"},
    "project": {"name", "resolution"},
}


def schema():
    return dict(
        asset="Catalog kit ID. Omit for The Sunward Shield. Use prepare on a verified OBJ model ID.",
        operations={
            "inspect": "Mesh, variants, assignments and material summaries. Supply part for editable recipes and layers.",
            "probe": "One to 256 object-space rays. Optional part isolates a surface. A hit includes a brush-ready point.",
            "prepare": "Create a kit from a catalog OBJ. Geometry and slots only, no linked files.",
            "edit": "Create an editable snapshot without baking. Use edits below in order.",
            "export": "Bake a new immutable kit with optional edits. For a Blender render omit part and set render=true.",
        },
        conventions="Right-handed, Y up, front +Z. Position and radius in model units. Symmetry across X=0. Angles in degrees.",
        edits={k: sorted(v) for k, v in OPTIONS.items()},
        rules=[
            "material edits the shared recipe by ID, or creates one from preset/clone/image_asset. Use bind for one part.",
            "Omit variant on bind to set a base binding. Explicit variant assignments override the base.",
            "variant clones bindings and variant-specific marks. Materials remain linked until cloned and rebound.",
            "layer upserts by part and layer.id. Unspecified fields are kept. index is zero-based. Use image_asset for catalog PNGs.",
            "A layer with no variant applies to all looks. Use the same ID with enabled=false to disable it.",
        ],
        masks="edge border cavity low dust snow moss rust scratches wet all".split(),
        patterns="star laurel sun diamond rune rivet wings flower cross image".split(),
        effects="color material roughness height wear dirt emission direction erase gild engrave emboss stitch".split(),
        layer_fields=sorted(MARK), recipe_fields=sorted(EDITABLE), maps=MAPS,
        probe=[dict(x=0, y=0, z=2, dx=0, dy=0, dz=-1)],
        edits_example=[
            dict(op="variant", id="dawn", name="Dawn", clone="sun"),
            dict(op="material", id="bronze", preset="bronze", changes={"color": "#b17c42", "roughness": 0.41}),
            dict(op="bind", part="rim", variant="dawn", material="bronze"),
            dict(op="layer", part="rim", layer=dict(id="rim_wear", variant="dawn", kind="smart", mask="edge",
                                                     effect="wear", radius=0.025, opacity=0.42)),
            dict(op="layer", part="shield", layer=dict(id="seal", kind="decal", pattern="rune", effect="engrave",
                                                        points="replace with [hit.point] from probe", radius=0.13)),
        ])


def engine(args, cancelled=None):
    """Use a separate process group so cancellation also stops a Blender child."""
    with subprocess.Popen([tf.cli(), *map(str, args)], start_new_session=True, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True) as proc:
        try:
            until = time.monotonic() + 1800
            while True:
                if cancelled and cancelled(True):
                    raise InterruptedError()
                if time.monotonic() >= until:
                    raise TimeoutError("Studio job timed out")
                try:
                    output, err = proc.communicate(timeout=0.35)
                    break
                except subprocess.TimeoutExpired:
                    continue
        except BaseException:
            if proc.poll() is None:
                try:
                    os.killpg(proc.pid, signal.SIGTERM)
                    proc.wait(3)
                except subprocess.TimeoutExpired:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
            raise
        if proc.returncode:
            raise ValueError("Material Studio failed: " + (err or output)[-1600:])
        return json.loads(output)


def item(seq, key):
    for entry in seq:
        if entry["id"] == key:
            return entry
    raise ValueError("Unknown ID: " + str(key))


def safe_id(s):
    if not isinstance(s, str) or not ID.fullmatch(s):
        raise ValueError("Invalid Studio ID")
    return s


def ensure_fields(record, fields):
    if not isinstance(record, dict) or set(record) - fields:
        raise ValueError("Expected an object with only these fields: " + ", ".join(sorted(fields)))


def stage(path: Path, folder: Path, asset=None):
    """Only copy adjacent, declared resources. Never walk the source directory."""
    if path.stat().st_size > 64 * 1024**2:
        raise ValueError("Project JSON exceeds 64 MiB")
    kit = json.loads(path.read_text())
    if "studio_bundle" in kit:
        folder.parent.mkdir(parents=True, exist_ok=True)
        engine(["studio", "--kit", path, "--unpack", "--out", folder])
        return json.loads((folder / "project.json").read_text())
    folder.mkdir(parents=True, exist_ok=False)
    images = [m.get("input") for m in kit["materials"]]
    images.extend(l.get("file") for p in kit["parts"] for l in p.get("layers", []))
    for name in {kit["model"], *filter(None, images)}:
        suffix = ".obj" if name == kit["model"] else ".png"
        if (not name or name.startswith(".") or "\\" in name or ":" in name or Path(name).name != name
                or not name.lower().endswith(suffix)):
            raise ValueError("Expected an adjacent " + suffix)
        original = path.parent / name
        if original.is_symlink() or original.resolve(strict=True).parent != path.parent.resolve():
            raise ValueError("Resource outside the project")
        if asset:
            tf.verified_artifact(asset, original, "kit resource")
        shutil.copyfile(original, folder / name)
    return kit


def image_name(asset, folder, deps):
    from PIL import Image as PILImage
    a = tf.verified(asset)
    src, digest = tf.verified_file(a, "basecolor")
    with PILImage.open(src) as img:
        if img.format != "PNG" or max(img.size) > 8192 or img.width * img.height > 32_000_000:
            raise ValueError("Use a catalog PNG up to 32 megapixels")
        img.verify()
    name = "image_" + digest + ".png"
    target = folder / name
    if target.exists():
        from db import sha
        if sha(target) != digest:
            raise ValueError("Project image name conflict")
    else:
        shutil.copyfile(src, target)
    deps.add(asset)
    return name


def edit(kit, cmd, folder, deps):
    from copy import deepcopy
    op = cmd.get("op")
    if op not in OPTIONS:
        raise ValueError("Unknown edit operation")
    ensure_fields(cmd, OPTIONS[op] | {"op"})
    materials, variants = kit["materials"], kit["variants"]
    if op == "project":
        kit.update({k: v for k, v in cmd.items() if k != "op"})
        return
    if op == "material":
        key = safe_id(cmd["id"])
        changes = cmd.get("changes", {})
        ensure_fields(changes, EDITABLE)
        if sum(k in cmd for k in ("preset", "clone", "image_asset")) > 1:
            raise ValueError("Choose one material source")
        before = next((m for m in materials if m["id"] == key), None)
        if "clone" in cmd:
            if before is not None:
                raise ValueError("Cloning needs an unused ID")
            m = deepcopy(item(materials, cmd["clone"]))
            m.pop("variant_copy", None)
            m["id"] = key
        elif "preset" in cmd or "image_asset" in cmd:
            library = (Path(tf.cli()).parent.parent / "presets").resolve(strict=True)
            file = (library / (safe_id(cmd.get("preset", "silver")) + ".json")).resolve(strict=True)
            file.relative_to(library)
            m = dict(id=key, recipe=json.loads(file.read_text()))
            if "image_asset" in cmd:
                m["input"] = image_name(cmd["image_asset"], folder, deps)
                m["recipe"].update(name=key, category="source", generator="source", pattern="plain",
                                   color="#ffffff", shader="lit", roughness=0.55, metallic=0, layers=[], graph=[])
        elif before is not None:
            m = before
        else:
            raise ValueError("New materials need a preset, clone or image_asset")
        m["recipe"].update(changes)
        if before is None:
            materials.append(m)
        elif m is not before:
            materials[materials.index(before)] = m
        return
    if op == "variant":
        key = safe_id(cmd["id"])
        source = cmd.get("clone")
        bindings = deepcopy(item(variants, source).get("bindings", [])) if source else []
        if any(v["id"] == key for v in variants):
            raise ValueError("Variant already exists")
        variants.append(dict(id=key, name=cmd.get("name", key), bindings=bindings))
        if source:
            for part in kit["parts"]:
                layers = []
                for layer in part.get("layers", []):
                    layers.append(layer)
                    if layer.get("variant") == source:
                        new = deepcopy(layer)
                        import hashlib
                        suffix = hashlib.sha256((key + "." + layer["id"]).encode()).hexdigest()[:12]
                        new.update(id=layer["id"][:51] + "_" + suffix, variant=key)
                        layers.append(new)
                part["layers"] = layers
        return
    part = item(kit["parts"], cmd["part"])
    if op == "part":
        part.update({k: v for k, v in cmd.items() if k not in ("op", "part")})
        return
    if op == "bind":
        material = item(materials, cmd["material"])["id"]
        if cmd.get("variant"):
            v = item(variants, cmd["variant"])
            v["bindings"] = [b for b in v.get("bindings", []) if b["part"] != part["id"]]
            v["bindings"].append(dict(part=part["id"], material=material))
        else:
            part["material"] = material
        return
    layers = part.setdefault("layers", [])
    if op == "layer":
        update = dict(cmd["layer"])
        ensure_fields(update, MARK)
        key = safe_id(update["id"])
        prev = next((l for l in layers if l["id"] == key), None)
        layer = {**(prev or {}), **update}
        if "image_asset" in cmd:
            layer.update(kind="decal", pattern="image", file=image_name(cmd["image_asset"], folder, deps))
        index = layers.index(prev) if prev else len(layers)
        if prev:
            layers.remove(prev)
    else:
        layer = item(layers, cmd["id"])
        layers.remove(layer)
        if op == "remove":
            return
        index = cmd["index"]
    index = cmd.get("index", index)
    if type(index) is not int or index < 0 or index > len(layers):
        raise ValueError("Invalid layer index")
    layers.insert(index, layer)



def publish(folder, kit, deps, start, cancelled=None, title=None):
    from db import db, get, put, record_file, sha
    project = folder / "source/project.json"
    manifest = folder / "kit.json"
    entries = json.loads(manifest.read_text())["entries"] if manifest.exists() else []
    shots = {f.stem: str(f) for f in sorted((folder / "renders").glob("*.png"))}
    preview = next(iter(shots.values()), None)
    if entries and not preview:
        preview = str(folder / entries[0]["directory"] / "preview.png")
    deps = sorted(deps)
    hashes = {}
    for f in folder.rglob("*"):
        if f.is_file():
            if cancelled and cancelled():
                raise InterruptedError()
            hashes[str(f)] = sha(f)
    if cancelled and cancelled(True):
        raise InterruptedError()
    rec = dict(id="local:tf-kit-" + uuid.uuid4().hex, provider="local", kind="material",
               title=title or kit["name"], tags=["textureforge", "material-studio", "kit"],
               description="Editable TextureForge kit. " + ", ".join(p["name"] for p in kit["parts"])[:350],
               textureforge_kit=1, preview=preview, hashes=hashes, dependencies=deps,
               input_hashes={d: get(d)["sha256"] for d in deps}, author="Local artist",
               license="inherited" if deps else "original", terms="Local project. Retain all source conditions.",
               changes="TextureForge Material Studio snapshot" if not entries else "TextureForge Material Studio bake",
               **record_file(project))
    with db() as c:
        put(c, rec)
    return dict(id=rec["id"], name=rec["title"], project=str(project), preview=preview,
                variants=[v["id"] for v in kit["variants"]], parts=len(kit["parts"]),
                manifest=str(manifest) if manifest.exists() else None, renders=shots,
                surfaces=len(entries), inputs=deps, rights=tf.rights(rec["id"]),
                elapsed_ms=round((time.monotonic() - start) * 1000))


def snapshot(src, kit, target):
    project = target / "source/project.json"
    raw = json.dumps(kit, ensure_ascii=False, allow_nan=False, indent=2)
    (src / "project.json").write_text(raw)
    stage(src / "project.json", project.parent)
    project.write_text(raw)


def catalog_project(path, *, original=False, dependencies=(), title=None):
    """Trusted local authoring hook. Never provided as a path-taking MCP tool."""
    from registry import HOME
    if not dependencies and not original:
        raise ValueError("Confirm original authorship or provide catalog dependencies")
    for dep in dependencies:
        tf.verified(dep)
    begin = time.monotonic()
    with tempfile.TemporaryDirectory(dir=HOME / "staging") as tmp:
        src = Path(tmp) / "in"
        kit = stage(Path(path).resolve(strict=True), src)
        target = HOME / "derived/textureforge" / uuid.uuid4().hex
        try:
            snapshot(src, kit, target)
            engine(["studio", "--kit", target / "source/project.json", "--inspect", "--size", "128"])
            return publish(target, kit, dependencies, begin, title=title)
        except BaseException:
            shutil.rmtree(target, ignore_errors=True)
            raise


def inspect(kit, info, part):
    charts = {x["id"]: x for x in info["parts"]}
    result = dict(name=kit["name"], engine=info["engine"], resolution=kit.get("resolution", 512),
                  model_sha256=info["model_sha256"], variants=kit["variants"], warnings=info["warnings"],
                  parts=[], materials=[])
    for p in kit["parts"]:
        if p["id"] in charts:
            result["parts"].append({**p, "mesh": charts[p["id"]],
                                    "layers": p.get("layers", []) if part else [l["id"] for l in p.get("layers", [])]})
    for m in kit["materials"]:
        r = m["recipe"]
        if part:
            used = {item(kit["parts"], part)["material"]}
            used.update(b["material"] for v in kit["variants"] for b in v.get("bindings", []) if b["part"] == part)
            used.update(l.get("material") for l in result["parts"][0]["layers"])
            if m["id"] in used:
                result["materials"].append(m)
        else:
            result["materials"].append(dict(id=m["id"], name=r["name"], seed=r["seed"], shader=r.get("shader", "lit")))
    return result


def execute(p, cancelled=None):
    from registry import HOME
    operation = p["operation"]
    start = time.monotonic()
    part, variant, size = p.get("part"), p.get("variant", "all"), p["size"]
    asset = p.get("asset")
    a = tf.verified(asset) if asset else None
    deps = {asset} if a else set()
    if part is not None:
        safe_id(part)
    safe_id(variant)
    if operation != "export" and (p.get("render") or p.get("masks")):
        raise ValueError("render and masks require export")
    if operation != "probe" and p.get("rays"):
        raise ValueError("Rays require probe")
    if operation not in {"edit", "export"} and p.get("edits"):
        raise ValueError("Edits require edit or export")
    with tempfile.TemporaryDirectory(dir=HOME / "staging") as tmp:
        src = Path(tmp) / "in"
        project = src / "project.json"
        if operation == "prepare":
            if not a or Path(a["path"]).suffix.lower() != ".obj":
                raise ValueError("prepare requires a catalog OBJ model")
            model = tf.verified_artifact(a, a["path"], "OBJ")[0]
            if Path(model).stat().st_size > 256 * 1024**2:
                raise ValueError("OBJ exceeds 256 MiB")
            obj = Path(tmp) / "model.obj"
            # Drop mtllib, call, maplib and other external directives before Blender sees the input.
            with open(model, encoding="utf-8-sig") as f, obj.open("w") as out:
                for line in f:
                    fields = line.strip().split()
                    if fields and fields[0] in {"o", "g", "v", "vt", "vn", "f", "s", "usemtl"}:
                        out.write(" ".join(fields) + "\n")
            engine(["prepare", "--input", obj, "--out", src], cancelled)
            kit = json.loads(project.read_text())
            kit["name"] = a["title"]
        else:
            if a and a.get("textureforge_kit") != 1:
                raise ValueError("Expected a Material Studio kit ID")
            origin = (Path(tf.verified_artifact(a, a["path"], "kit")[0]) if a
                      else Path(tf.cli()).parent.parent / "studio/atelier.json")
            kit = stage(origin, src, a)
        for modification in p.get("edits") or []:
            edit(kit, modification, src, deps)
        project.write_text(json.dumps(kit, ensure_ascii=False, indent=2, allow_nan=False))
        args = ["studio", "--kit", project, "--size", size, "--variant", variant]
        if part and operation not in {"edit", "prepare"}:
            args += ["--part", part]
        if operation == "probe":
            rays = p.get("rays") or []
            if not 1 <= len(rays) <= 256:
                raise ValueError("Provide 1 to 256 rays")
            return dict(hits=engine([*args, "--probe", json.dumps(rays, allow_nan=False)], cancelled))
        if operation == "inspect":
            return inspect(kit, engine([*args, "--inspect"], cancelled), part)
        target = HOME / "derived/textureforge" / uuid.uuid4().hex
        try:
            if operation == "export":
                if part and p.get("render"):
                    raise ValueError("Blender needs a full kit, omit part")
                count = (len(kit["parts"]) if not part else 1) * (len(kit["variants"]) if variant == "all" else 1)
                tf.reserve(size, count)
                if p.get("masks"):
                    args.append("--masks")
                if p.get("render"):
                    args += ["--render", "--light", p.get("light", "studio")]
                result = engine([*args, "--out", target], cancelled)
            elif operation in {"edit", "prepare"}:
                result = engine([*args, "--inspect"], cancelled)
                snapshot(src, kit, target)
            else:
                raise ValueError("Unknown studio operation")
            data = publish(target, kit, deps, start, cancelled)
            data["warnings"] = result["warnings"]
            if operation == "export":
                data.update(size=size, backend=result["backend"], baked_variant=variant, baked_part=part)
            return data
        except BaseException:
            shutil.rmtree(target, ignore_errors=True)
            raise


def register(m):
    import jobs

    @m.tool()
    async def textureforge_studio(operation: Literal["schema", "inspect", "probe", "prepare", "edit", "export"],
                                  asset: str | None = None, variant: str = "all", part: str | None = None,
                                  size: Annotated[int, Field(ge=32, le=4096)] = 256,
                                  edits: Annotated[list[dict[str, Any]], Field(max_length=128)] | None = None,
                                  rays: Annotated[list[dict[str, float]], Field(max_length=256)] | None = None,
                                  masks: bool = False, render: bool = False,
                                  light: Literal["studio", "game", "day", "sunset", "night", "rim"] = "studio",
                                  background: bool = True) -> dict[str, Any]:
        """Edit or bake a verified multi-part kit. Omit asset for the example. Request schema for edit commands and ray picking."""
        if operation == "schema":
            return schema()
        if edits and len(json.dumps(edits, allow_nan=False)) > 2_000_000:
            raise ValueError("Split large edits across snapshots")
        request = dict(action="studio", operation=operation, asset=asset, variant=variant, part=part, size=size,
                       edits=edits, rays=rays, masks=masks, render=render, light=light)
        return await jobs.submit("textureforge", request, background)

    @m.tool()
    def textureforge_studio_view(asset: str, variant: str, part: str | None = None,
                                 channel: str = "preview", layer: str | None = None):
        """Show a Blender render by variant or a specific kit map by part and channel, optionally a named layer mask."""
        a = tf.verified(asset)
        if a.get("textureforge_kit") != 1:
            raise ValueError("Expected a Material Studio export ID")
        folder = Path(a["path"]).parent.parent
        safe_id(variant)
        if part:
            manifest = tf.verified_artifact(a, folder / "kit.json", "kit manifest")[0]
            entries = json.loads(Path(manifest).read_text())["entries"]
            entry = next((e for e in entries if e["variant"] == variant and e["part"] == part), None)
            if not entry or channel not in MAPS:
                raise ValueError("Unknown part, variant or channel")
            sub = "masks/" + safe_id(layer) if layer else channel
            path = folder / entry["directory"] / (sub + ".png")
        else:
            if layer or channel != "preview":
                raise ValueError("Specify a part for a map or layer")
            path = folder / "renders" / (variant + ".png")
        if not path.is_file():
            raise ValueError("Image missing. Export first with the required render or masks option.")
        file, digest = tf.verified_artifact(a, path, "kit image")
        return [json.dumps({"asset": asset, "path": file, "sha256": digest}), Image(path=file)]
