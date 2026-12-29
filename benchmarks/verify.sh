#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest="${1:-work/tf-perf-$(date +%s)}"
mkdir -p "$dest"
benchmarks/run.sh "$dest" | tee "$dest/report.txt"
python3 tests/check.py --batch "$dest/batch" --metal | tee -a "$dest/report.txt"
blood --frozen build --dev -o "$dest/forge-dev"
/usr/bin/time -lp env TEXTUREFORGE_ROOT="$PWD" "$dest/forge-dev" benchmark --backend cpu --material silver --size 1024 --out "$dest/dev" > "$dest/dev.json" 2> "$dest/dev.time"
for label in serial silver1024 dev; do
 printf '%s raster_ns=%s normal_ns=%s\n' "$label" "$(cat "$dest/$label/raster-ns.txt")" "$(cat "$dest/$label/normal-ns.txt")" | tee -a "$dest/report.txt"
done
cat "$dest/metal/metal.json" "$dest/dev.json" |tee -a "$dest/report.txt"
for label in serial dev; do
 for file in "$dest/silver1024/"*.png; do cmp "$file" "$dest/$label/$(basename "$file")"; done
done
