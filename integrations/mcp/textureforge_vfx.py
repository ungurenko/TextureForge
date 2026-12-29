"""Catalog-backed VFX Studio. Recipes contain data only. No user paths or commands."""
from __future__ import annotations

import asyncio
import json
import os
from pathlib import Path
import shutil
import tempfile
import time
from typing import Annotated, Any, Literal
import uuid

from mcp.server.fastmcp import Image
from pydantic import Field

import textureforge as tf

FILES = ("effect.json", "field.png", "timeline.json", "particles.json")
PROFILES = ("cinematic", "high", "medium", "low", "mobile")
PHASES = ("appear", "charge", "hold", "release", "flight", "impact", "residue", "fade")
Source = Annotated[str, Field(min_length=1, max_length=128)]
Seconds = Annotated[float, Field(ge=0, le=240, allow_inf_nan=False)]


def has_preview():
    return os.access(Path(tf.cli()).with_name("tf-vfx-preview"), os.X_OK)


def library():
    return tf.invoke(["vfx", "list"])[0]["items"]


def schema():
    items = library()
    return dict(
        version=1, generators=sorted({item["generator"] for item in items}),
        profiles=PROFILES, bindings=["palm", "weapon", "body", "world"], preview=has_preview(),
        example=next(item for item in items if item["id"] == "ice_orb"),
        workflow="Supply exactly one preset, recipe or catalog asset. Changes merge individual timeline phases. "
                 "Use export for a new immutable package, count for consecutive seeds. Poll job_status for exports. "
                 "Use textureforge_vfx_view for a frame. Register actual use with textureforge_register.",
        units="Lengths in metres, spin in degrees/s, pulse in Hz, colours in sRGB #RRGGBB.",
        limits=dict(diameter=[.02, 8], lift=[-2, 4], opacity=[0, 1], intensity=[0, 6], speed=[.01, 8],
                    turbulence=[0, 2], spin=[-720, 720], pulse=[0, 10], mist=[0, 1], seed=[0, 2147483647],
                    spread=[.01, 5], particles=[0, 512], shards=[0, 64], lightRadius=[0, 10]),
        timeline=dict(phases=PHASES, seconds=[0, 30], skip=0, total="positive"),
        files=FILES,
    )


def fetch(asset):
    row = tf.verified(asset)
    if row.get("textureforge_vfx") != 1 or row.get("textureforge_composer"):
        raise ValueError("Expected a VFX Studio asset ID")
    directory = Path(row["path"]).parent
    for name in FILES:
        tf.verified_artifact(row, directory / name, name)
    return row


def resolve(p):
    if sum(p.get(k) is not None for k in ("preset", "recipe", "asset")) != 1:
        raise ValueError("Specify exactly one preset, recipe or asset")
    parent = None
    if p.get("asset") is not None:
        parent = fetch(p["asset"])
        source = json.loads(Path(parent["path"]).read_text())
    elif p.get("preset") is not None:
        source = next((item for item in library() if item["id"] == p["preset"]), None)
        if not source:
            raise ValueError("Unknown VFX preset")
    else:
        source = p["recipe"]
    changes = dict(p.get("changes") or {})
    if isinstance(changes.get("timeline"), dict) and isinstance(source.get("timeline"), dict):
        changes["timeline"] = {**source["timeline"], **changes["timeline"]}
    recipe = {**source, **changes}
    if p.get("quality"):
        recipe["quality"] = p["quality"]
    return recipe, parent


def write_recipe(path, recipe):
    data = json.dumps(recipe, ensure_ascii=False, allow_nan=False).encode()
    if len(data) > 65536:
        raise ValueError("VFX recipe exceeds 64 KiB")
    path.write_bytes(data)


def render(directory, path, size, seconds, trajectory, cancelled=None):
    if not has_preview():
        raise ValueError("The Metal frame renderer is not installed")
    args = ["vfx", "preview", "--input", directory, "--out", path, "--size", size, "--no-grid"]
    if seconds is not None:
        args += ["--time", seconds]
    if trajectory:
        args.append("--path")
    return tf.run_engine(args, cancelled, "VFX frame")


def prepare(row_id, out, meta, parent, elapsed, preview):
    from db import record_file, sha

    recipe = json.loads((out / FILES[0]).read_text())
    files = {f: str(out / f) for f in FILES}
    if preview:
        files["preview.png"] = str(out / "preview.png")
    deps = [parent["id"]] if parent else []
    return dict(
        id=row_id, provider="local", kind="vfx", category=recipe["generator"], title=recipe["name"],
        tags=["vfx", "textureforge", recipe["nameRu"], recipe["binding"], recipe["generator"], recipe["id"]],
        description=recipe["nameRu"] + " · " + recipe["quality"], textureforge_vfx=1, files=files,
        preview=files.get("preview.png"), frame=preview, textureforge_effect=recipe, elapsed_ms=elapsed,
        technical={k: v for k, v in meta.items() if k != "out"},
        dependencies=deps, input_hashes={parent["id"]: parent["sha256"]} if parent else {},
        changes={"tool": "TextureForge VFX Studio", "recipe": recipe},
        license="inherited" if deps else "original", author="TextureForge procedural generation",
        terms="Original procedural output. Parent recipes are recorded in dependencies.",
        hashes={f: sha(f) for f in files.values()}, **record_file(out / FILES[0]),
    )


def checkpoint(cancelled):
    if cancelled and cancelled(True):
        raise InterruptedError()


def execute(p, cancelled=None):
    from db import db, put
    from registry import HOME
    from transfer import space

    if p.get("composer"):
        return compose(p, cancelled)
    op = p["operation"]
    if op == "schema":
        return schema()
    if op == "list":
        words = p.get("query", "").casefold().split()
        keys = ("id", "name", "nameRu", "generator", "binding")
        matches = [{k: r[k] for k in keys} for r in library()
                   if all(w in " ".join(r[k] for k in keys).casefold() for w in words)]
        offset, limit = p.get("offset", 0), p.get("limit", 12)
        return {"count": len(matches), "offset": offset, "items": matches[offset:offset+limit]}
    if op not in ("inspect", "validate", "export"):
        raise ValueError("Unknown VFX operation")
    recipe, parent = resolve(p)
    with tempfile.TemporaryDirectory(prefix="vfx-", dir=HOME / "staging") as tmp:
        path = Path(tmp) / "recipe.json"
        write_recipe(path, recipe)
        info = tf.run_engine(["vfx", "validate", "--recipe", path], cancelled, "VFX Studio")
        if op != "export":
            result = dict(info, recipe=recipe)
            if parent:
                result["source"] = dict(id=parent["id"], files=parent["files"], rights=tf.rights(parent["id"]))
            return result
        count = p.get("count", 1)
        if recipe["seed"] + count - 1 > 2147483647:
            raise ValueError("Seed range would overflow")
        space((12 * count + 16) * 1024**2)
        dirs, rows, warnings = [], [], []
        want_preview = p.get("preview", True)
        if want_preview and not has_preview():
            warnings.append("Metal preview unavailable. The exported packages work in Unity.")
            want_preview = False
        # Commit all variants in a single transaction. A cancelled job leaves no half-batch in search.
        try:
            for i in range(count):
                checkpoint(cancelled)
                start = time.monotonic()
                token = uuid.uuid4().hex
                directory = HOME / "derived" / ("tf-vfx-" + token)
                directory.mkdir()
                dirs.append(directory)
                write_recipe(path, {**recipe, "seed": recipe["seed"] + i})
                info = tf.run_engine(["vfx", "export", "--recipe", path, "--out", directory],
                                     cancelled, "VFX Studio")
                frame = None
                if want_preview:
                    frame = render(directory, directory / "preview.png", p.get("size", 640),
                                   p.get("seconds"), p.get("trajectory", False), cancelled)
                elapsed = round(1000 * (time.monotonic() - start))
                rows.append(prepare("local:tf-vfx-" + token, directory, info, parent, elapsed, frame))
            checkpoint(cancelled)
            if parent:
                fetch(parent["id"])
            with db() as c:
                for row in rows:
                    put(c, row)
        except BaseException:
            for directory in dirs:
                shutil.rmtree(directory, ignore_errors=True)
            raise
    results = []
    for row in rows:
        result = {k: row[k] for k in ("id", "path", "files", "preview", "frame", "elapsed_ms", "dependencies",
                                     "technical", "license", "sha256")}
        results.append(dict(result, seed=row["textureforge_effect"]["seed"], rights=tf.rights(row["id"])))
    return dict(assets=results, recipe=recipe, count=count, warnings=warnings)


def composition_examples():
    folder = Path(tf.cli()).parent.parent / "compositions"
    return {path.stem: path for path in sorted(folder.glob("*.json")) if path.is_file() and not path.is_symlink()}


def composition_source(p):
    if sum(p.get(k) is not None for k in ("example", "recipe", "asset")) != 1:
        raise ValueError("Specify exactly one example, recipe or composition asset")
    if p.get("asset") is not None:
        row = tf.verified(p["asset"])
        if row.get("textureforge_composer") != 1:
            raise ValueError("Expected a VFX Composer asset ID")
        path, _ = tf.verified_artifact(row, row["files"]["composition.json"], "composition.json")
        return json.loads(Path(path).read_bytes()), row
    if p.get("example") is not None:
        path = composition_examples().get(p["example"])
        if not path:
            raise ValueError("Unknown composition example")
        return json.loads(path.read_bytes()), None
    return p["recipe"], None


def compose(p, cancelled=None):
    from db import db, put, record_file, sha
    from registry import HOME
    from transfer import space

    op = p["operation"]
    if op == "schema":
        return dict(version=1, examples=list(composition_examples()), profiles=PROFILES,
                    shapes=["effect", "wing", "jaw", "tendril", "ring", "ribbon", "burst"],
                    anchors=["source", "target", "world"], easing=["linear", "smooth", "hold"],
                    workflow="Inspect an example to get a recipe. Change a copy and validate. "
                             "Bake returns all frames. Export creates one immutable asset. Poll job_status.",
                    limits=dict(duration=[.1, 30], layers=[1, 32], events=[0, 32], layerSeconds=[.05, 30],
                                keys=[2, 64], count=[1, 32], seed=[0, 2147483647], travel=[0, 1], alpha=[0, 1],
                                scale=[0, 12], offsetMetres=[-100, 100], spinDegrees=[-36000, 36000]))
    if op not in ("validate", "inspect", "bake", "export"):
        raise ValueError("Unknown composition operation")
    recipe, parent = composition_source(p)
    raw = json.dumps(recipe, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()
    if len(raw) > 1048576:
        raise ValueError("Composition exceeds 1 MiB")
    with tempfile.TemporaryDirectory(prefix="composer-", dir=HOME / "staging") as tmp:
        path = Path(tmp) / "composition.json"
        path.write_bytes(raw)

        def run(mode, *args):
            return tf.run_engine(["compose", mode, "--recipe", path, *args], cancelled, "VFX Composer")

        if op == "bake":
            return run("bake")
        info = run("validate")
        if op == "validate":
            return info
        if op == "inspect":
            result = dict(info, recipe=recipe)
            if parent:
                result["source"] = dict(id=parent["id"], files=parent["files"], rights=tf.rights(parent["id"]))
            return result
        space((12 * info["effects"] + 32) * 1024**2)
        checkpoint(cancelled)
        start = time.monotonic()
        token = "tf-composer-" + uuid.uuid4().hex
        out = HOME / "derived" / token
        quality = p.get("quality") or "high"
        out.mkdir()
        try:
            report = run("export", "--out", out, "--quality", quality)
            names = ["composition.json", "manifest.json"]
            for layer in recipe["layers"]:
                if layer["enabled"] and layer["shape"] == "effect":
                    names.extend(layer["id"] + "/" + name for name in FILES)
            files = {name: str(out / name) for name in names}
            technical = dict(report, quality=quality)
            del technical["out"]
            row = dict(id="local:" + token, provider="local", kind="vfx", category="composition",
                       title=recipe["name"], tags=["vfx", "textureforge", "composer", recipe["id"]],
                       description="VFX Composer · " + quality, textureforge_vfx=1, textureforge_composer=1,
                       files=files, technical=technical, hashes={f: sha(f) for f in files.values()},
                       dependencies=[parent["id"]] if parent else [],
                       input_hashes={parent["id"]: parent["sha256"]} if parent else {},
                       changes={"tool": "TextureForge VFX Composer", "quality": quality},
                       license="inherited" if parent else "original", author="TextureForge procedural generation",
                       terms="Original procedural output. Parent compositions are recorded in dependencies.",
                       elapsed_ms=round(1000 * (time.monotonic() - start)), **record_file(out / "manifest.json"))
            if parent:
                tf.verified(parent["id"])
            checkpoint(cancelled)
            with db() as c:
                put(c, row)
        except BaseException:
            shutil.rmtree(out, ignore_errors=True)
            raise
    fields = ("id", "path", "files", "elapsed_ms", "dependencies", "technical", "license", "sha256")
    return dict({k: row[k] for k in fields}, rights=tf.rights(row["id"]))


def register(m):
    import jobs

    @m.tool()
    async def textureforge_compose(operation: Literal["schema", "inspect", "validate", "bake", "export"],
                                    example: Source | None = None, asset: Source | None = None,
                                    recipe: dict[str, Any] | None = None,
                                    quality: Literal["cinematic", "high", "medium", "low", "mobile"] | None = None,
                                    background: bool = True) -> dict[str, Any]:
        """Compose animated VFX layers. Inspect one example, recipe or asset. Bake returns all frames. Export queues a catalog job."""
        if quality is not None and operation != "export":
            raise ValueError("Only export accepts quality")
        request = dict(action="vfx", composer=True, operation=operation, example=example, asset=asset,
                       recipe=recipe, quality=quality)
        if len(json.dumps(request, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()) > 1048576 + 4096:
            raise ValueError("Composition request exceeds the recipe budget")
        if operation != "export":
            return await asyncio.to_thread(execute, request)
        return await jobs.submit("textureforge", request, background)

    @m.tool()
    async def textureforge_vfx(operation: Literal["schema", "list", "inspect", "validate", "export"],
                               preset: Source | None = None, asset: Source | None = None,
                               recipe: dict[str, Any] | None = None, changes: dict[str, Any] | None = None,
                               quality: Literal["cinematic", "high", "medium", "low", "mobile"] | None = None,
                               query: Annotated[str, Field(max_length=180)] = "",
                               offset: Annotated[int, Field(ge=0)] = 0,
                               limit: Annotated[int, Field(ge=1, le=50)] = 12,
                               count: Annotated[int, Field(ge=1, le=12)] = 1, preview: bool = True,
                               size: Annotated[int, Field(ge=64, le=1536)] = 640,
                               seconds: Seconds | None = None, trajectory: bool = False,
                               background: bool = True) -> dict[str, Any]:
        """Find, inspect or export a procedural effect. Provide one preset, recipe or asset, plus optional changes. See schema."""
        request = dict(action="vfx", operation=operation, preset=preset, asset=asset, recipe=recipe, changes=changes,
                       quality=quality, query=query, offset=offset, limit=limit, count=count, preview=preview,
                       size=size, seconds=seconds, trajectory=trajectory)
        if len(json.dumps(request, ensure_ascii=False, allow_nan=False).encode()) > 135168:
            raise ValueError("VFX request exceeds the recipe and changes budget")
        if operation != "export":
            return await asyncio.to_thread(execute, request)
        return await jobs.submit("textureforge", request, background)

    @m.tool()
    def textureforge_vfx_view(asset: Source, seconds: Seconds | None = None, trajectory: bool = False,
                               size: Annotated[int, Field(ge=64, le=1536)] = 640):
        """Show the stored VFX preview, or render a specific time on Metal. Use trajectory for a flight overview."""
        row = fetch(asset)
        if seconds is None and not trajectory and row.get("preview"):
            path, digest = tf.verified_artifact(row, row["preview"], "preview")
            return [json.dumps({"asset": asset, "sha256": digest, "frame": row["frame"]}), Image(path=path)]
        with tempfile.TemporaryDirectory(prefix="vfx-frame-") as tmp:
            path = Path(tmp) / "frame.png"
            frame = render(Path(row["path"]).parent, path, size, seconds, trajectory)
            return [json.dumps({"asset": asset, "time": frame["time"], "size": size}), Image(data=path.read_bytes(), format="png")]
