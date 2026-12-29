"""Cross-backend audit. Pillow and NumPy are independent PNG readers, never generators."""
import json
from pathlib import Path
import tempfile
import numpy as np
from PIL import Image
from check import ROOT, MAPS, read, run, validate, digest


def compare(cpu, gpu, name, totals):
    assert not list(gpu.glob(".*")), gpu
    assert {p.name for p in cpu.glob("*.png")} == {p.name for p in gpu.glob("*.png")}, name
    for img in cpu.glob("*.png"):
        a, b = read(img), read(gpu / img.name)
        assert a.dtype == b.dtype and a.shape == b.shape
        delta = np.abs(a.astype(np.int32) - b)
        key = "height16" if a.dtype == np.uint16 else "channel8"
        totals.setdefault(key, []).append((int(delta.max()), float(delta.mean()), name, img.name))
        if delta.max() > 1:
            print("DRIFT", name, img.name, delta.max(), delta.mean(), flush=True)


def audit(tmp):
    totals = {}
    n = 129
    source = tmp / "input.png"
    rng = np.random.default_rng(42)
    Image.fromarray(rng.integers(0, 256, (n, n, 4), dtype=np.uint8)).save(source)
    for plane in ["occlusion","height","up","curvature","cheek","lip","ear"]:
        Image.fromarray(rng.integers(0, 65536, (n, n), dtype=np.uint16)).save(tmp / (plane+".png"))

    def pair(label, *args):
        dest = tmp / label
        for backend in ("cpu", "metal"):
            out = dest / backend
            result = run(*args, "--size", n, "--backend", backend, "--out", out)
            if args[0] != "process":
                assert result["backend"] == backend
                if backend == "metal":
                    validate(out)
                    info = json.loads((out / "metal.json").read_text())
                    assert info["gpu_ms"] > 0 and info["maps_ms"] > 0 and info["raster_ms"] > 0
            elif backend == "metal":
                assert (out / "filter-metal.json").is_file()
        compare(dest/"cpu", dest/"metal", label, totals)

    pack = ["--pack","metallic,roughness,mask,opacity"]
    presets = sorted((ROOT / "presets").glob("*.json"))
    for preset in presets:
        pair(preset.stem,"generate","--recipe",preset,*pack)
    print("PASS",len(presets),"presets, 17 maps + packing",flush=True)
    for gen, patterns in run("patterns").items():
        for pattern in patterns:
            label = gen + "-" + pattern
            recipe = dict(version=1,name=label,generator=gen,pattern=pattern,rotation=90,
                          shape=.74,scale=11,depth=.88,glow=.22,seed=7119)
            path = tmp/"recipe.json"
            path.write_text(json.dumps(recipe))
            pair(label,"render","--recipe",path,"--normal","dx",*(["--input",source] if gen=="source" else []))
    for op in ["distance","none","blur","horizontal","seamless","stylize","erode","dilate","edges"]:
        pair("filter-"+op,"process","--input",source,"--filter",op,"--gamma",1.3,
             "--contrast",.78,"--saturation",.83,"--warmth",.59)

    points = np.zeros((n,n,4),dtype=np.uint8)
    points[2,5] = points[40,66] = points[124,126] = 255
    Image.fromarray(points).save(tmp/"sites.png")
    pair("distance-sparse","process","--input",tmp/"sites.png","--filter","distance")
    nodes = [dict(id="n"+str(i),op=k,a="n0",b="n1",seed=i) for i,k in enumerate(
        "perlin worley wave value constant invert add multiply max min".split())]
    blends = "normal multiply screen overlay soft_light add subtract difference min max height mask".split()
    layers = [dict(id=str(i),type=k,blend=blends[i%len(blends)],opacity=.6,seed=i,mask="n"+str(i%10)) for i,k in enumerate(
        "scratches engraving dirt edge_wear rust emission color noise dust snow moss burn blood water corruption paint_damage".split())]
    path.write_text(json.dumps(dict(version=1,name="Regions",generator="skin",pattern="face",graph=nodes,layers=layers)))
    pair("regions","render","--recipe",path,"--geometry",tmp,"--anatomy",tmp,"--input",source,
         "--mask-input",source,"--height-input",tmp/"height.png","--roughness-input",source,*pack)
    for rep in range(2):
        result = run("render","--recipe",path,"--backend","metal","--cache",tmp/"cache",
                     "--node","n0","--size",n,"--out",tmp/("cached"+str(rep)))
        assert result["cache_hits"] == rep*10
    for ch in MAPS+["node"]:
        assert digest(tmp/"cached0"/(ch+".png")) == digest(tmp/"cached1"/(ch+".png"))
    for dim in [513,1025]:
        n = dim
        pair("strip-"+str(dim),"generate","--material","enchanted_steel")
    for key,rows in totals.items():
        print(key, "maps",len(rows),"max",max(rows),"largest mean",max(rows,key=lambda r:r[1]))
    for key,rows in totals.items():
        assert all(m <= 1 for m,avg,*_ in rows), key
    for name in ("a","b"):
        run("variations","--material","enchanted_steel","--count",34,"--size",129,"--backend","metal","--out",tmp/name)
    for i in range(34):
        for ch in MAPS:
            file = Path(str(i))/(ch+".png")
            assert digest(tmp/"a"/file) == digest(tmp/"b"/file)
    assert len({digest(tmp/"a"/str(i)/"basecolor.png") for i in range(34)}) == 34
    print("PASS deterministic multi-chunk batch and distinct seeds")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as d:
        audit(Path(d))
