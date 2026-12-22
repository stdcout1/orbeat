#!/usr/bin/env bash
set -euo pipefail
if (( $# != 2 )); then
    echo "usage: $0 EMPTY_OUTPUT_DIR THREADED_TEMPLATE.zip" >&2
    exit 2
fi
out=$(realpath -m -- "$1")
template=$(realpath -- "$2")
mkdir -p "$out"
if [[ -n $(ls -A -- "$out") ]]; then
    echo "Output must be a new or empty directory: $out" >&2
    exit 2
fi
work=$(mktemp -d "$out/work.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export HOME="$work/home" XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
mkdir -p "$HOME" "$work/project"
cd "$(dirname "$0")/../../.."
commit=$(git rev-parse HEAD)
echo "$commit" | tee "$out/commit.txt"
git archive "$commit" | tar -xC "$work/project"
cp tools/web/parity/parity.{gd,gd.uid,tscn} "$work/project/scripts/"
mkdir -p "$work/project/tools/web/parity"
cp tools/web/parity/compare.cjs "$work/project/tools/web/parity/"
cd "$work/project"
sed -i 's@^run/main_scene=.*@run/main_scene="res://scripts/parity.tscn"@' project.godot
godot --headless --audio-driver Dummy --import > "$out/import.log" 2>&1
godot --headless --audio-driver Dummy --quit-after 2 > "$out/desktop.log" 2>&1
TMPDIR="$work" bash tools/web/export.sh "$work/site" "$template" vorbis > "$out/export.log" 2>&1
if grep -E 'ERROR:|SCRIPT ERROR|SHADER ERROR' "$out/"{import,desktop,export}.log >&2; then
    exit 1
fi
node tools/web/parity/compare.cjs "$work/site" "$out" | tee "$out/report.json"
