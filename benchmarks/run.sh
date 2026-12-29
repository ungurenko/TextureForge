#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
dest="${1:-work/tf-perf-$(date +%s)}"
mkdir -p "$dest"
run(){
 label=$1
 shift
 /usr/bin/time -lp bin/textureforge "$@" --out "$dest/$label" > "$dest/$label.json" 2> "$dest/$label.time"
 cat "$dest/$label.json"
 grep -E 'maximum resident|^user|^sys|^real' "$dest/$label.time"
 du -sk "$dest/$label"
}
run batch variations --material silver --size 256 --count 100 --seed 42000
for n in 256 512 1024 2048 4096 8192; do
 run "silver$n" benchmark --backend cpu --material silver --size "$n"
done
run serial benchmark --material silver --size 1024 --serial
run metal benchmark --material silver --size 1024 --backend metal
