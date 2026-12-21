#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")/.." && pwd)
out=${1:-"$root/models"}
mkdir -p -- "$out"

for source in "$root"/models/src/*.sculta; do
    name=$(basename -- "$source" .sculta)
    sculta eval --strict --scene --out "$out/$name.glb" "$source"
done
