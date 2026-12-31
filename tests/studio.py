"""Material Studio smoke, geometry and reproducibility tests against the CLI."""
import argparse
import os
from copy import deepcopy
from pathlib import Path
import tempfile
import json
import struct
import subprocess
import numpy as np
from check import ROOT, CLI, run, read, validate, digest


def write(folder, data):
    path = folder / "test.json"
    path.write_text(json.dumps(data))
    return ["studio", "--kit", path]


def reject(*args):
    p = subprocess.run([CLI, *map(str, args)], capture_output=True, timeout=30)
    assert p.returncode > 0 and p.stderr and b"panic" not in p.stderr.lower(), (args, p.returncode, p.stderr)


def demo(tmp, blender):
    project = ROOT / "studio/atelier.json"
    job = ["studio", "--kit", project, "--size", 128, "--variant", "all"]
    manifest = run(*job, "--inspect")
    assert manifest["engine"] == run("doctor")["engine"]
    assert manifest["version"] == 1 and len(manifest["parts"]) == 6 and not manifest["warnings"]
    assert sum(q["triangles"] for q in manifest["parts"]) == 7296
    assert manifest["project_sha256"] == digest(project)
    assert manifest["model_sha256"] == digest(project.with_name("atelier.obj"))
    full = tmp / "full"
    extras = ["--render", "--blend", "--light", "game"] if blender else []
    result = run(*job, "--masks", "--out", full, *extras)
    assert result["count"] == 12 and not result["warnings"]
    info = json.loads((full / "kit.json").read_text())
    assert len(info["entries"]) == 12
    assert struct.unpack_from("<4sI", (full / "source/paint.tfm").read_bytes()) == (b"TF04", 6)
    for e in info["entries"]:
        part = full / e["directory"]
        warnings = validate(part)
        assert not json.loads((part / "quality.json").read_text())["periodic_candidate"]
        assert not any("tile" in w for w in warnings)
        assert not np.any(~np.isfinite(read(part / "flow.png")))
        assert (part / "shader.json").is_file()
    for v in ("sun", "moon"):
        if blender:
            assert read(full / "renders" / f"{v}.png").std() > 5
            assert (full / "renders" / f"{v}.blend").stat().st_size > 10000
        assert "flow" in json.loads((full / v / "rim/shader.json").read_text())["maps"]
        assert "flow" not in json.loads((full / v / "shield/shader.json").read_text())["maps"]
    assert digest(full / "sun/shield/basecolor.png") != digest(full / "moon/shield/basecolor.png")
    assert digest(full / "sun/grip/basecolor.png") == digest(full / "moon/grip/basecolor.png")
    repeat = tmp / "repeat"
    run("studio", "--kit", full / "source/project.json", "--variant", "sun", "--part", "shield",
        "--size", 128, "--out", repeat, "--masks", "--serial")
    for x in (repeat / "shield").rglob("*.png"):
        assert digest(x) == digest(full / "sun" / x.relative_to(repeat)), x
    assert not (repeat / "rim").exists()
    archive = tmp / "One file.textureforge"
    packed = run("studio", "--kit", project, "--bundle", "--out", archive)
    assert packed["files"] == 1
    assert run("studio", "--kit", archive, "--inspect", "--size", 128)["model_sha256"] == digest(project.with_name("atelier.obj"))
    reject("studio", "--kit", project, "--bundle", "--out", archive)
    single = tmp / "unpacked"
    run("studio", "--kit", archive, "--unpack", "--out", single)
    reject("studio", "--kit", archive, "--unpack", "--out", single)
    assert json.loads(project.read_text()) == json.loads((single / "project.json").read_text())
    assert digest(single / "atelier.obj") == digest(project.with_name("atelier.obj"))
    assert run("studio", "--kit", archive, "--size", 128, "--part", "shield", "--out", tmp / "restored")["count"] == 1
    assert digest(tmp / "restored/shield/normal.png") == digest(full / "sun/shield/normal.png")
    payload = json.loads(archive.read_text())
    unsafe = tmp / "bad.textureforge"
    for tamper in [dict(name="../outside.obj"), dict(data="!invalid!"), dict(sha256="0" * 64)]:
        damaged = deepcopy(payload)
        damaged["files"][0].update(tamper)
        unsafe.write_text(json.dumps(damaged))
        reject("studio", "--kit", unsafe, "--unpack", "--out", tmp / "refused")
        assert not (tmp / "refused").exists() and not (tmp / "outside.obj").exists()
    payload["files"] = []
    unsafe.write_text(json.dumps(payload))
    reject("studio", "--kit", unsafe, "--inspect")
    linked = tmp / "link"
    linked.mkdir()
    (linked / "project.json").write_bytes(project.read_bytes())
    (linked / "atelier.obj").symlink_to(project.with_name("atelier.obj"))
    reject("studio", "--kit", linked / "project.json", "--bundle", "--out", tmp / "linked.textureforge")
    group = tmp / "subset"
    assert run(*job, "--part", "rim,shield", "--out", group)["count"] == 4
    partial = json.loads((group / "kit.json").read_text())
    assert {e["part"] for e in partial["entries"]} == {"rim", "shield"}
    for e in partial["entries"]:
        for name in ("normal", "basecolor", "mask", "flow", "height"):
            rel = Path(e["directory"]) / (name + ".png")
            assert digest(group / rel) == digest(full / rel)
    for value in ("rim,missing", "rim,rim", ",shield", "rim,,shield", "rim,"):
        reject(*job, "--part", value, "--inspect")
    reject(*job, "--part", "rim,shield", "--probe", '[{"x":0,"y":0,"z":2,"dx":0,"dy":0,"dz":-1}]')
    for args in (["--unknown"], ["--out", full], ["--backend", "metal", "--inspect"],
                 ["--inspect", "--size", 0], ["--inspect", "--part", "../shield"],
                 ["--draft", "--render", "--out", tmp / "draft"], ["--probe", "[]"]):
        reject(*job, *args)
    # A single output directory is exclusive: concurrent writers must not mix files.
    race = tmp / "race"
    jobs = []
    for variant in ("sun", "moon"):
        jobs.append(subprocess.Popen([str(CLI), "studio", "--kit", str(project), "--variant", variant,
                                      "--part", "shield", "--size", "128", "--out", str(race)],
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE))
    codes = [item.wait(timeout=120) for item in jobs]
    assert sorted(code == 0 for code in codes) == [False, True], codes
    info = json.loads((race / "kit.json").read_text())
    winner = info["entries"][0]["variant"]
    baseline = tmp / ("race-reference-" + winner)
    run("studio", "--kit", project, "--variant", winner, "--part", "shield", "--size", "128", "--out", baseline)
    for file in (baseline / "shield").iterdir():
        if file.name == "normal-ns.txt":
            continue
        assert digest(file) == digest(race / "shield" / file.name), file.name
    return json.loads(project.read_text())


# Three independent shells. The first two share one material ID, are less than
# a brush radius apart, point in the same direction, and own disjoint UVs.
MODEL = """v -1 -1 0
v 1 -1 0
v 1 1 0
v -1 1 0
v -1 -1 -0.02
v 1 -1 -0.02
v 1 1 -0.02
v -1 1 -0.02
vt 0 0
vt .49 0
vt .49 1
vt 0 1
vt .51 0
vt 1 0
vt 1 1
vt .51 1
usemtl panel
f 1/1 2/2 3/3 4/4
f 5/5 6/6 7/7 8/8
usemtl inset
f 1/1 2/2 3/3 4/4
"""


def control(tmp, data):
    mesh = tmp / "Layers.ObJ"
    mesh.write_text(MODEL)
    steel = data["materials"][0]
    steel["recipe"].update(shader="metal", rotation=90)
    p = dict(id="panel", name="Panel", material=steel["id"], layers=[])
    inset = dict(id="inset", name="Inset", material=steel["id"])
    k = dict(version=1, name="Probe", resolution=128, model=mesh.name, parts=[p, inset],
             variants=[dict(id="clean", name="Original"), dict(id="marked", name="Painted")],
             materials=[steel])
    job = write(tmp, k)
    rays = [dict(x=x, y=0, z=2, dx=0, dy=0, dz=-1) for x in (-.45, -.25, 3)]
    hits = run(*job, "--probe", json.dumps(rays))
    assert hits[0]["part"] == "panel" and hits[0]["point"]["z"] == 0
    assert hits[0]["point"]["nz"] > .999 and not hits[-1]["hit"]
    assert run(*job, "--part", "inset", "--probe", json.dumps(rays))[0]["part"] == "inset"
    pts = [hits[i]["point"] for i in [0, 1]]
    brush = dict(id="gilt", kind="paint", effect="gild", variant="marked", symmetry=True,
                 color="#cc885e", radius=.16, opacity=.9, hardness=.55, points=pts)
    p["layers"] = [brush, {**brush, "id": "axis", "effect": "direction", "angle": 45, "opacity": 1.0}]
    out = tmp / "controls"
    run(*write(tmp, k), "--variant", "all", "--out", out, "--masks")
    for f in ("mask", "basecolor", "roughness", "metallic", "normal", "height"):
        a = read(out / "clean" / "panel" / (f+".png"))
        b = read(out / "marked" / "panel" / (f+".png"))
        assert np.array_equal(a[:, 64:], b[:, 64:]), f
        assert not np.array_equal(a[:, :64], b[:, :64]), f
        assert digest(out / "clean/inset" / (f+".png")) == digest(out / "marked/inset" / (f+".png"))
    mask = read(out / "marked/panel/masks/gilt.png")
    assert mask[64, 18] > 245 and mask[64, 43] > 245 and not mask[:, 64:].any()
    assert not read(out / "clean/panel/mask.png").any()
    flow = read(out / "marked/panel/flow.png")[:, :, :2]
    assert np.max(abs(flow[64, 18].astype(int) - [218, 218])) <= 2
    assert np.max(abs(flow[64, 104].astype(int) - [128, 0])) <= 2
    erase = {**brush, "id": "erase", "effect": "erase", "opacity": 1.0}
    p["layers"].append(erase)
    run(*write(tmp, k), "--variant", "marked", "--part", "panel", "--out", tmp / "erase")
    for f in ["mask", "height", "basecolor", "flow", "metallic", "roughness"]:
        assert np.array_equal(read(tmp / "erase/panel" / (f+".png"))[64, 18],
                              read(out / "clean/panel" / (f+".png"))[64, 18]), f
    for label, change in (
        ("path", lambda s: s.update(model="../test.obj")),
        ("reserved", lambda s: s["parts"][0].update(id="Source")),
        ("reserved", lambda s: s["variants"][0].update(id="RENDERS")),
        ("case", lambda s: s["parts"][1].update(id="Panel")),
        ("layer", lambda s: s["parts"][0]["layers"][0].update(effect="missing")),
        ("normal", lambda s: s["parts"][0]["layers"][0]["points"][0].update(nz=0)),
        ("stencil", lambda s: s["parts"][0]["layers"][0].update(file="../missing.png")),
        ("binding", lambda s: s["variants"][0].update(bindings=[dict(part="panel", material="none")])),
        ("unknown", lambda s: s.update(futureField=True)),
        ("unknown-layer", lambda s: s["parts"][0]["layers"][0].update(futureField=True))):
        bad = deepcopy(k)
        change(bad)
        reject(*write(tmp, bad), "--inspect")
    mesh.write_text(MODEL.replace("f 5/5 6/6 7/7 8/8", "f 5/1 6/2 7/3 8/4"))
    assert run(*write(tmp, k), "--inspect")["parts"][0]["overlaps"] > 6000
    reject(*job, "--variant", "marked", "--out", tmp / "overlap")
    mesh.write_text(MODEL)
    texture = tmp / "Tint.PnG"
    texture.write_bytes((out / "clean/panel/opacity.png").read_bytes())
    steel.update(input=texture.name)
    steel["recipe"].update(generator="source", pattern="plain", shader="lit", color="#cc8888", layers=[])
    p["layers"] = [dict(**{**brush, "kind": "decal", "pattern": "image", "file": texture.name})]
    run(*write(tmp, k), "--out", tmp / "source", "--variant", "all")
    rgb = read(tmp / "source/clean/inset/basecolor.png")[64, 32, :3]
    assert np.array_equal(rgb, [204,136,136]), rgb
    assert read(tmp / "source/marked/panel/mask.png").max() >= 219
    assert digest(texture) == digest(tmp / "source/source/Tint.PnG")


def concave(tmp, data):
    points = [(0, 0), (3, 0), (3, 3), (2, 3), (2, 1), (1, 1), (1, 3), (0, 3)]
    vertices = "".join(f"v {x} {y} 0\nvt {x/3} {y/3}\n" for x, y in points)
    indices = [f"{i}/{i}" for i in range(1, 9)]
    for sign in [1, -1]:
        (tmp / "slot.obj").write_text(vertices + "usemtl slot\nf " + " ".join(indices[::sign]))
        k = dict(version=1, name="Concave", model="slot.obj", resolution=128, materials=data["materials"],
                 parts=[dict(id="slot", name="Slot", material="blue")], variants=[dict(id="v", name="View")])
        mesh = run(*write(tmp, k), "--inspect")["parts"][0]
        assert mesh["triangles"] == 6 and mesh["overlaps"] == 0 and .77 < mesh["coverage"]/128**2 < .79


def roundtrip_formats(tmp):
    fixtures = tmp / "format fixtures"
    fixtures.mkdir()
    scene = tmp / "full/renders/sun.blend"
    command = [os.environ.get("TEXTUREFORGE_BLENDER") or "blender", "-b", "--factory-startup",
               "--disable-autoexec", str(scene), "--python-exit-code", "1",
               "--python", str(ROOT / "tests/studio_formats.py"), "--", str(fixtures)]
    fixture = subprocess.run(command, capture_output=True, timeout=180)
    assert fixture.returncode == 0, (fixture.stdout[-2000:], fixture.stderr[-2000:])
    for ext in ("blend", "glb", "gltf", "fbx", "obj"):
        source = scene if ext == "blend" else fixtures / f"sun.{ext}"
        dest = tmp / ext
        original = digest(source)
        run("prepare", "--input", source, "--out", dest)
        assert digest(source) == original
        job = ["studio", "--kit", dest / "project.json", "--size", 256]
        info = run(*job, "--inspect")
        parts = info["parts"]
        assert len(parts) == 6 and sum(p["triangles"] for p in parts) == 7296, (ext, parts)
        assert all(p["coverage"] and not p["overlaps"] and not p["degenerate"] for p in parts), (ext, parts)
        baked = run(*job, "--out", tmp / f"baked-{ext}")
        assert baked["count"] == 6 and not baked["warnings"], (ext, baked)
    print("PASS model preparation and six-part bake from BLEND, GLB, glTF, FBX and OBJ")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--blender", action="store_true")
    parser.add_argument("--formats", action="store_true", help="Also test Blender conversion and export of five model formats")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="studio tests ") as name:
        tmp = Path(name)
        data = demo(tmp, args.blender or args.formats)
        if args.formats:
            roundtrip_formats(tmp)
        concave(tmp, data)
        control(tmp, data)
    print("Studio passed: 12 surfaces, serial replay, probes, painted flow, occlusion, symmetry, eraser, PNG tint, concavity, linked edits and portable kit integrity.")
