"""Time complete CLI processes, including Metal startup, compression, QA and disk writes."""
import json
from pathlib import Path
import platform
import statistics
import subprocess
import sys
import tempfile
import time

CLI = Path(__file__).resolve().parents[1] / "bin/textureforge"


def sample(preset, size, mode, count=1):
    with tempfile.TemporaryDirectory() as d:
        folder = Path(d)
        args = [str(CLI), "benchmark" if count == 1 else "variations", "--material",preset,
                "--size",str(size),"--out",d,"--backend","cpu" if mode == "serial" else mode]
        if mode == "serial":
            args.append("--serial")
        if count > 1:
            args.extend(["--count",str(count),"--seed","42000"])
        start = time.perf_counter_ns()
        response = json.loads(subprocess.run(args,check=True,capture_output=True).stdout)
        wall = (time.perf_counter_ns()-start)/1e6
        assert response["backend"] == ("metal" if mode == "metal" else "cpu")
        folders = [folder] if count == 1 else [folder/str(j) for j in range(count)]
        assert all(len(list(o.glob("*.png"))) == 17 and
                   json.loads((o/"quality.json").read_text())["nonfinite"] == 0 for o in folders)
        row = dict(material=preset,size=size,backend=mode,count=count,elapsed_ms=response["elapsed_ms"],
                   wall_ms=round(wall,3),png_bytes=sum(p.stat().st_size for p in folder.rglob("*.png")))
        if mode == "metal":
            samples = [json.loads((o/"metal.json").read_text()) for o in folders]
            row.update(device=samples[0]["device"],helper_peak_bytes=max(s["helper_peak_bytes"] for s in samples))
            for metric in ("raster_ms","maps_ms","gpu_ms"):
                row[metric] = round(sum(s[metric] for s in samples),4)
        elif count == 1:
            row["raster_ms"] = int((folder/"raster-ns.txt").read_text()) / 1e6
        return row


def main():
    report = Path(sys.argv[1])
    report.parent.mkdir(parents=True,exist_ok=True)
    records = []
    with report.open("x") as f:
        for preset, size, count in ([("silver",n,1) for n in (256,512,1024,2048,4096,8192)]
                + [(p,2048,1) for p in ("skin_rose","dragon_scales","enchanted_steel")]
                + [("silver",256,100)]):
            modes = ["cpu","metal"]
            if size == 1024:
                modes.append("serial")
            for rep in range(3):
                for mode in modes[::1 if rep%2 == 0 else -1]:
                    row = sample(preset,size,mode,count)
                    row.update(repeat=rep+1,macos=platform.mac_ver()[0])
                    records.append(row)
                    print(json.dumps(row),file=f,flush=True)
            block = records[-3*len(modes):]
            medians = {m:round(statistics.median(r["wall_ms"] for r in block if r["backend"]==m),1) for m in modes}
            print(preset,size,count,medians,round(medians["cpu"]/medians["metal"],2),flush=True)


if __name__ == "__main__":
    main()
