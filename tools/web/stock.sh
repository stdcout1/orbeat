#!/usr/bin/env bash
set -euo pipefail
if (( $# != 1 )); then
    echo "usage: $0 OUTPUT.zip" >&2
    exit 2
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Raw DEFLATE member templates/web_release.zip in the pinned 1.28 GB TPZ.
# Request just those bytes; verify the unwrapped, reusable template ZIP.
curl -fLSs --retry 3 --range 1063755717-1074019959 --max-filesize 10264243 \
    https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz \
    -o "$work/member"
python3 -c 'import sys, zlib; sys.stdout.buffer.write(zlib.decompress(sys.stdin.buffer.read(), -15))' \
    < "$work/member" > "$work/web_release.zip"
echo "02f0dca13ed3d8343fa68f8f88ac80295562408d71aa67157e8b96ddebaa67a3  $work/web_release.zip" | sha256sum -c -
install -Dm644 "$work/web_release.zip" "$1"
