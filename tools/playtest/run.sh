#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
commit=$(git rev-parse HEAD)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export HOME="$work/home" XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
mkdir "$HOME" "$work/game"
echo "Dawnline solo at $commit (committed files only)" >&2
git archive "$commit" project.godot icon.svg icon.svg.import models songs/dawnline scenes scripts tools/playtest | tar -xC "$work/game"
cd "$work/game"
run() {
    if ! godot --headless --audio-driver Dummy "$@" >"$work/log" 2>&1 ||
        grep -Eq 'ERROR:|SCRIPT ERROR|SHADER ERROR' "$work/log"; then
        tail -80 "$work/log" >&2
        exit 1
    fi
}
run --import
run --quit-after 2 -s res://tools/playtest/playtest.gd -- "$@"
grep -q '^tier profile ' "$work/log" || { tail -20 "$work/log" >&2; exit 1; }
awk '/^tier profile / { show = 1 } show' "$work/log"
