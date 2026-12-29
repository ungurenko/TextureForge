"""Read the CLI output independently. Run from a built checkout with Python 3."""
import copy
import json
import math
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "bin/textureforge"
CHANNELS = ("x", "y", "z", "travel", "scale", "alpha", "spin")
KIT = {"effect.json", "particles.json", "timeline.json", "field.png"}


def invoke(*args, fail=False):
    result = subprocess.run([CLI, *map(str, args)], capture_output=True, timeout=30)
    if fail:
        assert result.returncode == 2 and not result.stdout and json.loads(result.stderr)["error"], (args, result)
        return
    assert result.returncode == 0 and not result.stderr, (args, result.stderr)
    return result.stdout


def sample(keys, t):
    for a, b in zip(keys, keys[1:]):
        if t < b["t"]:
            u = (t - a["t"]) / (b["t"] - a["t"])
            if a["ease"] == "smooth":
                u = 3*u**2 - 2*u**3
            if a["ease"] == "hold":
                u = 0
            return {k: a[k] + (b[k] - a[k])*u for k in CHANNELS}
    return {k: keys[-1][k] for k in CHANNELS}


def audit(scene, manifest):
    expected = [l for l in scene["layers"] if l["enabled"]]
    cues = {e["id"]: e["time"] for e in scene["events"]}
    assert manifest == dict(scene, layers=manifest["layers"])
    assert len(manifest["layers"]) == len(expected)
    for layer, track in zip(expected, manifest["layers"]):
        start = layer["start"] + cues.get(layer["event"], 0)
        assert math.isclose(track["start"], start, abs_tol=1e-12)
        frames = track["frames"]
        info = {k: v for k, v in layer.items() if k not in ("enabled", "keys", "event", "start")}
        assert track == dict(info, start=track["start"], frames=frames)
        intervals = math.floor(layer["duration"]*60 + .5)
        assert len(frames) == intervals + 1
        for i, frame in enumerate(frames):
            ref = sample(layer["keys"], i / intervals)
            assert frame.keys() == ref.keys()
            for k, v in frame.items():
                assert math.isclose(v, ref[k], abs_tol=1e-10), (layer["id"], i, k, v, ref[k])


def check_export(path, root, quality=None):
    before = set(root.iterdir())
    scene = json.loads(path.read_bytes())
    summary = json.loads(invoke("compose", "validate", "--recipe", path))
    data = invoke("compose", "bake", "--recipe", path)
    assert before == set(root.iterdir())
    manifest = json.loads(data)
    audit(scene, manifest)
    effects = [l for l in manifest["layers"] if l["shape"] == "effect"]
    assert summary == dict(valid=True, id=scene["id"], duration=scene["duration"], events=len(scene["events"]),
                           layers=len(scene["layers"]), enabled=len(manifest["layers"]), effects=len(effects))
    folder = root / (scene["id"] + "-" + (quality or "default"))
    options = ["--quality", quality] if quality else []
    report = json.loads(invoke("compose", "export", "--out", folder, "--recipe", path, *options))
    assert report == dict(summary, out=str(folder))
    assert (folder / "manifest.json").read_bytes() == data
    assert (folder / "composition.json").read_bytes() == path.read_bytes()
    assert invoke("compose", "bake", "--recipe", folder / "composition.json") == data
    assert {p.name for p in folder.iterdir()} == {"composition.json", "manifest.json", *(e["id"] for e in effects)}
    for e in effects:
        out = folder / e["id"]
        assert {p.name for p in out.iterdir()} == KIT
        original = json.loads((ROOT / "vfx/presets" / (e["preset"] + ".json")).read_bytes())
        expected = dict(original, quality=quality or "high", seed=e["seed"], color=e["color"], lift=0)
        assert json.loads((out / "effect.json").read_bytes()) == expected
        standalone = root / (folder.name + "-" + e["id"])
        invoke("vfx", "export", "--recipe", out / "effect.json", "--out", standalone)
        for f in KIT:
            assert (out / f).read_bytes() == (standalone / f).read_bytes(), f
    invoke("compose", "export", "--recipe", path, "--out", folder, fail=True)
    assert (folder / "manifest.json").read_bytes() == data


def fixture():
    keys = [dict(t=t, x=x, y=-x, z=x/2, travel=t, scale=t*12, alpha=1-t, spin=x*360, ease=ease)
            for t, x, ease in [(0, -100, "hold"), (.25, 100, "linear"), (.5, 0, "smooth"), (1, 10, "linear")]]
    layer = dict(id="glow", name="Cold light", preset="ice_orb", shape="effect", anchor="source",
                 enabled=True, start=-.5, duration=1, event="hit", keys=keys, count=1, color="#AA00bf", seed=2147483647)
    return dict(version=1, id="frost", name="Зимний свет", duration=1.5, events=[dict(id="hit", time=1)], layers=[layer])


def edge_cases(root):
    scene = fixture()
    base = scene["layers"][0]
    scene["layers"] += [dict(base, id="duplicate", seed=0, anchor="target", start=0, event=""),
                        dict(base, id="muted", enabled=False, anchor="world")]
    path = root / "Зимний свет.json"
    path.write_text(json.dumps(scene, ensure_ascii=False))
    for quality in ("mobile", "low", "medium", "high", "cinematic"):
        check_export(path, root, quality)
    scene["layers"] = [dict(base, enabled=False, start=0, event="", duration=.05)]
    scene.update(id="muted", duration=.1, events=[])
    path.write_text(json.dumps(scene))
    check_export(path, root)
    keys = [dict(base["keys"][0], t=i/63, x=i) for i in range(64)]
    scene.update(id="full", duration=30, events=[dict(id=f"cue_{i}", time=30) for i in range(32)])
    scene["layers"] = [dict(base, shape="ring", id=f"glow_{i}", event=f"cue_{i}", count=32,
                            duration=30, start=-30, keys=keys) for i in range(32)]
    path.write_text(json.dumps(scene, indent=2))
    audit(scene, json.loads(invoke("compose", "bake", "--recipe", path)))
    print("PASS five quality profiles, disabled layers, repeated presets, 32 layers and 57,632 frames.")


def invalid_inputs(root):
    path = root / "bad.json"
    out = root / "reject"
    scene = fixture()
    layer = scene["layers"][0]
    text = json.dumps(scene)
    cases = [b"", b"\xff", text + " {}", text + " " * 1048576, text.replace('"version":', '"version":1,"version":'),
             text.replace('"alpha":', '"alpha":0,"alpha":'), text.replace('"x": -100', '"x": 1e500')]
    bad = {
        (): {"version": [0, 2, 1.0], "id": ["", "../out", "a"*65], "name": [" ", "\n"],
             "duration": [.099, 30.001], "layers": [[], [layer, layer], [dict(layer, id=f"l{i}") for i in range(33)]],
             "events": [[], scene["events"]*2, [dict(id=str(i), time=0) for i in range(33)]]},
        ("events", 0): {"id": ["", "A"], "time": [-.01, 1.501]},
        ("layers", 0): {"id": ["..", "a-b"], "name": ["\t", ""], "enabled": [0, "true"], "event": ["missing"],
                        "preset": ["no_such_preset", "../ice_orb"], "shape": ["mesh", "wing|jaw"], "anchor": ["palm"],
                        "duration": [.049, 1.001], "start": [-1.001, -.4999], "color": ["fff", "#00000z"],
                        "count": [-1, 0, 33, 1.0], "seed": [-1, 2147483648, 1.5], "keys": [[], layer["keys"][:1],
                            [dict(layer["keys"][0], t=i/64) for i in range(65)]]},
        ("layers", 0, "keys", 1): {"t": [0, .5, .6], "x": [-101], "y": [101], "z": [100.01],
                                    "alpha": [-.01, 1.1], "scale": [-.1, 12.1], "travel": [-.1, 1.1],
                                    "spin": [-36001, 36001], "ease": ["bezier", "hold|linear"]},
        ("layers", 0, "keys", 0): {"t": [.01]},
        ("layers", 0, "keys", 3): {"t": [.99]},
    }
    for route, fields in bad.items():
        doc = copy.deepcopy(scene)
        obj = doc
        for part in route:
            obj = obj[part]
        for field in list(obj):
            value = obj.pop(field)
            cases.append(json.dumps(doc))
            obj[field] = value
        for field, values in dict(fields, unknown=[1]).items():
            for value in values:
                original = obj.get(field)
                obj[field] = value
                cases.append(json.dumps(doc))
                obj[field] = original
    for changes in (dict(enabled=False), dict(shape="jaw")):
        cases.append(json.dumps(dict(scene, layers=[layer, dict(layer, id="other", preset="missing", **changes)])))
    for case in cases:
        path.write_bytes(case if isinstance(case, bytes) else case.encode())
        for op in ("validate", "bake", "export"):
            options = ["--out", out] if op == "export" else []
            invoke("compose", op, "--recipe", path, *options, fail=True)
        assert not out.exists()
    path.write_text(text)
    for args in [(), ("validate",), ("bake", "--recipe", path, "--out", out), ("export", "--recipe", path),
                 ("export", "--recipe", path, "--quality", "unknown", "--out", out),
                 ("export", "--recipe", path, "--out", out, "--out", out), ("validate", "--preset", "ice_orb")]:
        invoke("compose", *args, fail=True)
        assert not out.exists()
    print(f"PASS {len(cases)} invalid inputs rejected in all three modes without writing output.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="composer-") as tmp:
        root = Path(tmp)
        samples = sorted((ROOT / "compositions").glob("*.json"))
        assert samples
        for recipe in samples:
            check_export(recipe, root)
        print(f"PASS {len(samples)} example compositions, independent frame audit and byte-identical VFX kits.")
        edge_cases(root)
        invalid_inputs(root)
