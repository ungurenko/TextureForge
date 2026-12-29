"""Check the real Blood exporter, optionally writing inputs for the Unity batch tests."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "bin/textureforge"
CATALOG = ROOT / "integrations/unity/Shaders/TextureForgeProfiles.json"


def run(*args, ok=True):
    process = subprocess.run([CLI, *args], capture_output=True, text=True)
    assert process.returncode == (0 if ok else 2), (args, process.stderr)
    return json.loads(process.stdout if ok else process.stderr.splitlines()[-1])


def read(path):
    return json.loads(path.read_text())


def export(folder, *options, size=64, backend="cpu", target="unity", ok=True):
    return run("export", *options, "--target", target, "--out", folder,
               "--backend", backend, "--size", str(size), ok=ok)


def pngs(path):
    return {f.stem for f in path.glob("*.png")}


def check(folder, catalog, backends):
    legacy = folder / "legacy"
    export(legacy, "--material", "silver")
    assert not (legacy / "shader.json").exists()
    assert pngs(legacy) == {"basecolor", "normal", "roughness", "metallic", "ao",
                            "emission", "height", "metallic_smoothness", "opacity", "preview"}
    for index, profile in enumerate(catalog["profiles"]):
        name = profile["id"]
        normal = "dx" if index % 2 else "gl"
        args = ["--material", profile["sample"], "--normal", normal, "--shader", name]
        maps = catalog["common"] + profile["extra"]
        for backend in backends:
            small = folder / (name + "-" + backend)
            full = folder / (name + "-" + backend + "-all")
            assert export(small, *args, backend=backend)["backend"] == backend
            recipe = read(small / "recipe.json")
            assert recipe["shader"] == name
            assert read(small / "shader.json") == dict(id=name, version=1, maps=maps,
                                                       rotation=recipe["rotation"], normal=normal)
            assert pngs(small) == {*maps, "preview"}
            export(full, "--recipe", small / "recipe.json", "--normal", normal,
                   backend=backend, target="all")
            assert len(pngs(full)) == 17
            assert read(full / "shader.json") == read(small / "shader.json")
            for image in small.glob("*.png"):
                assert image.read_bytes() == (full / image.name).read_bytes(), (backend, name, image)
    export(folder / "eye-only", "--shader", "eye")
    assert read(folder / "eye-only/recipe.json")["generator"] == "eye"
    for sample, expected in (("skin_rose", "skin"), ("silver", "metal"),
                             ("enchanted_steel", "magic"), ("ash", "lit")):
        path = folder / ("auto-" + sample)
        export(path, "--material", sample, "--shader", "auto")
        if expected == "lit":
            assert not (path / "shader.json").exists() and pngs(path) == pngs(legacy)
        else:
            assert read(path / "shader.json")["id"] == expected
    export(folder / "override", "--recipe", folder / "auto-silver/recipe.json", "--shader", "lit")
    assert pngs(folder / "override") == pngs(legacy)
    assert not (folder / "override/shader.json").exists()
    export(folder / "blender", "--recipe", folder / "auto-silver/recipe.json", target="blender")
    assert not (folder / "blender/shader.json").exists()
    for bad in ("glass", "../skin", "metal|eye", "SKIN"):
        assert "shader" in export(folder / "bad", "--shader", bad, ok=False)["error"]
        assert not (folder / "bad").exists()
    assert "shader" in export(folder / "bad", "--shader", "skin", target="blender", ok=False)["error"]
    batch = folder / "pair"
    run("variations", "--material", "raven", "--shader", "fur", "--count", "2",
        "--size", "64", "--target", "unity", "--out", batch)
    assert read(batch / "0/shader.json") == read(batch / "1/shader.json")
    family = folder / "family"
    run("family", "--family", "order", "--size", "64", "--target", "unity",
        "--shader", "auto", "--normal", "dx", "--out", family)
    manifests = list(family.glob("*/shader.json"))
    assert manifests and all(read(p)["normal"] == "dx" for p in manifests)
    invalid = folder / "invalid-family"
    run("family", "--shader", "unknown", "--out", invalid, ok=False)
    assert not invalid.exists()


def fixtures(folder, catalog):
    for profile in catalog["profiles"]:
        key, sample = profile["id"], profile["sample"]
        source = folder / key
        inputs = ["--material", sample]
        if key == "hair": inputs = ["--material", "studio_locks"]
        if key == "fur":
            # Use a denser, warmer card for the fur pair. Both sides share the same recipe.
            recipe = folder / "tawny.json"
            recipe.write_text(json.dumps({"extends": sample, "scale": 63, "color": "#533428",
                                          "accent": "#daa376", "roughness": .78, "depth": .44}))
            inputs = ["--recipe", recipe]
        export(source, *inputs, "--shader", key, "--normal", "dx" if key == "eye" else "gl", size=512)
        export(folder / (key + "-lit"), *inputs, "--shader", "lit", size=512)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixtures", type=Path, help="New or empty directory for Unity fixtures")
    parser.add_argument("--metal", action="store_true", help="Also test the Apple Silicon backend")
    args = parser.parse_args()
    catalog = run("shaders")
    assert catalog == read(CATALOG) and catalog["version"] == 1
    assert len({p["id"] for p in catalog["profiles"]}) == len(catalog["profiles"]) == 17
    backends = ["cpu", "metal"] if args.metal else ["cpu"]
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp), catalog, backends)
    print("17 shader profiles, map parity, auto, overrides, validation and batches:", ", ".join(backends))
    if args.fixtures:
        fixtures(args.fixtures, catalog)
