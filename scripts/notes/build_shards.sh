#!/usr/bin/env bash
set -euo pipefail

models=$(cd -- "$(dirname -- "$0")/../../models/notes" && pwd)
out=$models
if [[ ${1:-} == --check ]]; then
    out=$(mktemp -d)
    trap 'rm -rf -- "$out"' EXIT
fi

for source in "$models"/src/*.sculta; do
    name=$(basename -- "$source" .sculta)
    sculta eval --strict --scene --out "$out/$name.glb" "$source"
    if [[ $out != "$models" ]]; then
        cmp "$out/$name.glb" "$models/$name.glb"
    fi
done
