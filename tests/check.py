"""Black-box export and interoperability audit. Uses Pillow/NumPy only as independent readers."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "bin/textureforge"
MAPS = "basecolor normal roughness metallic height ao emission opacity metallic_smoothness smoothness cavity curvature mask thickness subsurface anisotropy preview".split()


def read(path):
    with Image.open(path) as im:
        im.load()
        return np.asarray(im)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def family_fallback(tmp):
    root = tmp / "family-root"
    (root / "bin").mkdir(parents=True)
    for name in ("presets", "families", "locales"):
        os.symlink(ROOT / name, root / name)
    helper = root / "bin/tf-metal"
    helper.write_text("#!/bin/sh\nif [ \"${1:-}\" = check ]; then exit 0; fi\n"
                      "mkdir -p \"$2/.writing\" 2>/dev/null || true\n"
                      "printf 'simulated Metal failure' > \"$2/.writing/error\"\nexit 1\n")
    helper.chmod(helper.stat().st_mode | stat.S_IXUSR)
    env = dict(os.environ, TEXTUREFORGE_ROOT=str(root))
    out = tmp / "family-auto"
    proc = subprocess.run([str(ROOT / "bin/forge"), "family", "--family", "order", "--rarity", "rare",
                           "--size", "1024", "--backend", "auto", "--out", str(out)],
                          capture_output=True, text=True, timeout=180, env=env)
    assert proc.returncode == 0 and (out / "family.json").is_file() and "simulated Metal failure" in proc.stderr, proc.stderr
    assert not (out / ".writing").exists()
    metal = subprocess.run([str(ROOT / "bin/forge"), "family", "--family", "order", "--rarity", "rare",
                            "--size", "1024", "--backend", "metal", "--out", str(tmp / "family-metal")],
                           capture_output=True, text=True, timeout=180, env=env)
    assert metal.returncode != 0 and not (tmp / "family-metal" / "family.json").exists()
    print("PASS family auto falls back to CPU after a Metal failure; explicit Metal fails")


def validate(folder):
    recipe = json.loads((folder / "recipe.json").read_text())
    size = recipe["resolution"]
    maps = {key: read(folder / f"{key}.png") for key in MAPS}
    assert all(im.shape[:2] == (size, size) for im in maps.values())
    assert maps["height"].dtype == np.uint16
    packed = maps["metallic_smoothness"]
    assert np.array_equal(packed[..., 0], maps["metallic"])
    assert np.array_equal(packed[..., 3], maps["smoothness"])
    assert np.array_equal(maps["basecolor"][..., 3], maps["opacity"])
    assert np.max(abs(maps["roughness"].astype(float) + maps["smoothness"] - 255)) <= 1
    norm = maps["normal"].astype(float) / 127.5 - 1
    assert np.max(abs(np.linalg.norm(norm, axis=-1) - 1)) < .007
    assert norm[..., 2].min() >= 0
    quality = json.loads((folder / "quality.json").read_text())
    assert quality["nonfinite"] == 0
    if folder.name == "enchanted_steel":
        mask = maps["mask"] > 180
        # Blue accent is 1.0 in linear space. Compare in linear light while
        # accounting for half-LSB rounding of both the mask and sRGB output.
        encoded = maps["emission"][..., 2] / 255.
        actual = np.where(encoded <= .04045, encoded / 12.92, ((encoded + .055) / 1.055) ** 2.4)
        expected = maps["mask"] / 255. * recipe["glow"]
        assert np.mean(maps["emission"][mask]) > 50
        assert np.max(abs(actual - expected)) <= (2.275 + recipe["glow"]) / 510
        assert maps["height"][mask].mean() < maps["height"][~mask].mean()
        assert maps["roughness"][mask].mean() < maps["roughness"][~mask].mean()
    return quality["warnings"]


def run(*args, fail=False):
    p = subprocess.run([CLI, *map(str, args)], capture_output=True, timeout=180)
    assert (p.returncode != 0) == fail, (args, p.stderr)
    return json.loads(p.stderr if fail else p.stdout)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--catalog", type=Path)
    parser.add_argument("--metal", action="store_true")
    parser.add_argument("--batch", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        a, b = tmp / "a", tmp / "b"
        run("generate", "--recipe", ROOT / "recipes/imperial.json", "--out", a, "--size", 141)
        run("render", "--recipe", a / "recipe.json", "--out", b, "--serial")
        validate(a)
        for key in MAPS:
            assert digest(a / f"{key}.png") == digest(b / f"{key}.png"), key
        run("generate", "--out", a, fail=True)
        for opt, arg in [("--size", "8193"), ("--material", "../evil"), ("--seed", "-1"), ("--backend", "bogus")]:
            run("generate", opt, arg, "--out", tmp / "reject", fail=True)
        source_out = tmp / "sourced"
        run("generate", "--recipe", ROOT / "recipes/imperial.json", "--size", 64,
            "--input", a / "basecolor.png", "--out", source_out)
        sources = json.loads((source_out / "sources.json").read_text())
        assert sources["--input"] == digest(a / "basecolor.png")
        rec = json.loads((a / "recipe.json").read_text())
        path = tmp / "draft.json"
        path.write_text(json.dumps({"extends":"silver","version":0,"size":128}))
        run("render","--recipe",path,"--out",tmp/"migrated")
        updated = json.loads((tmp/"migrated/recipe.json").read_text())
        assert (updated["version"],updated["resolution"]) == (1,128)
        path.write_text(json.dumps({**rec,"pattern":"invalid-pattern"}))
        run("render","--recipe",path,"--out",tmp/"reject",fail=True)
        for label in ("unity","blender"):
            run("export","--recipe",a/"recipe.json","--target",label,"--out",tmp/label)
            assert (tmp/label/"metallic_smoothness.png").exists() == (label=="unity")
            assert (tmp/label/"subsurface.png").exists() == (label=="blender")
        cache = tmp/"cache"
        run("render","--recipe",a/"recipe.json","--cache",cache,"--node","bad","--out",tmp/"reject",fail=True)
        assert not (tmp/"reject").exists()
        for name, hits in [("cold",0),("warm",3),("branch",1)]:
            if name=="branch":
                rec["graph"][0]["seed"] += 1
            path.write_text(json.dumps(rec))
            response=run("render","--recipe",path,"--cache",cache,"--node","patina","--out",tmp/name)
            assert response["cache_hits"] == hits
        assert digest(tmp/"cold/node.png") != digest(tmp/"branch/node.png")
        for key in MAPS:
            assert digest(tmp/f"warm/{key}.png") == digest(a/f"{key}.png")
        import shutil
        (tmp/"items").mkdir()
        for i in range(3):
            shutil.copyfile(a/"basecolor.png", tmp/f"items/{i}.png")
        regions=run("atlas","--input",tmp/"items","--size",128,"--padding",4,"--out",tmp/"atlas")
        assert len(regions)==3 and regions[1]["side"]==56 and regions[2]["y"]==68
        assert read(tmp/"atlas/atlas.png").shape==(128,128,4)
        assert not (tmp/"atlas/.writing").exists()
        levels=np.arange(65536,dtype=np.uint16).reshape(256,256)
        Image.fromarray(levels).save(tmp/"ramp.png")
        path.write_text(json.dumps({"extends":"silver","depth":0}))
        run("generate","--recipe",path,"--height-input",tmp/"ramp.png","--size",256,"--out",tmp/"ramp")
        assert np.array_equal(read(tmp/"ramp/height.png"),levels)
        for fmt in ["png","jpg","webp","tga"]:
            run("process","--input",a/"basecolor.png","--format",fmt,"--out",tmp/fmt,"--size",91)
            assert read(tmp/fmt/f"result.{fmt}").shape[:2] == (91,91)
        print("PASS draft migration, target profiles, graph cache 0/3/1, 65536 height levels, four codecs")
        rec["graph"] = [{"id": "bad", "op": "invert", "a": "bad"}]
        path = tmp / "bad.json"
        path.write_text(json.dumps(rec))
        run("render", "--recipe", path, "--out", tmp / "bad", fail=True)
        rec["graph"] = []
        rec["futureField"] = True
        path.write_text(json.dumps(rec))
        run("render", "--recipe", path, "--out", tmp / "bad-future", fail=True)
        assert not (tmp / "bad-future").exists()
        run("generate", "--recipe", a / "recipe.json", "--normal", "dx", "--out", tmp / "dx")
        gl = read(a / "normal.png").astype(int)
        dx = read(tmp / "dx/normal.png").astype(int)
        assert np.array_equal(gl[..., ::2], dx[..., ::2])
        assert np.max(abs(gl[..., 1] + dx[..., 1] - 255)) <= 1
        if args.metal:
            run("generate", "--recipe", a / "recipe.json", "--backend", "metal", "--out", tmp / "gpu")
            gpu = read(tmp / "gpu/normal.png").astype(int)
            assert np.max(abs(gl - gpu)) <= 1
        print("PASS 17-map replay, validation, packing, emission, DX" + (", Metal" if args.metal else ""))
        family_fallback(tmp)
    if args.catalog:
        folders = [p for p in args.catalog.iterdir() if p.is_dir()]
        warnings = {p.name: w for p in folders if (w := validate(p))}
        assert len({digest(p / "basecolor.png") for p in folders}) == len(folders)
        print(f"PASS {len(folders)} unique exports. Review {json.dumps(warnings)}")
    if args.batch:
        folders = [args.batch / str(i) for i in range(100)]
        for i, folder in enumerate(folders):
            assert json.loads((folder / "recipe.json").read_text())["seed"] == 42000 + i
            validate(folder)
        assert len({digest(p / "basecolor.png") for p in folders}) == 100
        print("PASS 100 unique silver variants")


if __name__ == "__main__":
    main()
