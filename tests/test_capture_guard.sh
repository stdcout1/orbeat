#!/usr/bin/env bash
set -euo pipefail

guard=$1
frames=$(mktemp -d)
trap 'rm -rf -- "$frames"' EXIT

fixture() {
    local name=$1 red=$2 green=$3 blue=${4:-4}
    mkdir "$frames/$name"
    ffmpeg -hide_banner -loglevel error -filter_threads 2 -f lavfi \
        -i "nullsrc=s=32x32:r=30,format=gbrp,geq=r='$red':g='$green':b='$blue'" \
        -frames:v 9 -threads:v 1 -start_number 0 "$frames/$name/f%08d.png"
}

fixture clean '120+N*2' 7
fixture spike '120+N*2+65*eq(N,4)' 7
fixture blowout '120+N*2' 60 55
fixture gold '120+N*2' 110 10

bash "$guard" "$frames/clean/f%08d.png" 9
bash "$guard" "$frames/gold/f%08d.png" 9
if bash "$guard" "$frames/spike/f%08d.png" 9 > "$frames/spike.log" 2>&1; then
    echo 'Expected the frame-difference pulse to fail' >&2
    exit 1
fi
grep 'Luma spike at frame 4' "$frames/spike.log"
if bash "$guard" "$frames/blowout/f%08d.png" 9 > "$frames/blowout.log" 2>&1; then
    echo 'Expected a whited-out frame to fail' >&2
    exit 1
fi
grep 'White bloom blowout at frame 0' "$frames/blowout.log"
