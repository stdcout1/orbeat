#!/usr/bin/env bash
# Run from the project root. Never modifies project assets or installed templates.
set -euo pipefail
codec=${3:-qoa}
if (( $# < 2 || $# > 3 )) || [[ $codec != qoa && $codec != vorbis ]]; then
    echo "usage: $0 EMPTY_OUTPUT_DIR THREADED_TEMPLATE.zip [qoa|vorbis]" >&2
    exit 2
fi
out=$(realpath -m -- "$1")
if [[ -e $out && ( ! -d $out || -n $(ls -A -- "$out") ) ]]; then
    echo "Output must be a new or empty directory: $out" >&2
    exit 2
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export HOME="$work/home" XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config" XDG_CACHE_HOME="$work/cache"
mkdir -p "$HOME" "$work/project" "$work/site"
install -Dm644 "$2" "$XDG_DATA_HOME/godot/export_templates/4.7.2.stable/web_release.zip"
cp -R project.godot export_presets.cfg icon.svg models scenes scripts songs "$work/project/"
cd "$work/project"
chmod -R u+w .

# Compare sample counts in the same timebase. Don't trim silence, normalize,
# resample or rewrite chart metadata. Reuse the replaced resource's UID.
audio_shape() {
    ffprobe -v error -select_streams a:0 -show_entries stream=sample_rate,channels,time_base,duration_ts \
        -of csv=p=0 "$1"
}
if [[ $codec == vorbis ]]; then
    for wav in songs/*/package/audio.wav; do
        ogg=${wav%.wav}.ogg
        ffmpeg -nostdin -v error -i "$wav" -map_metadata -1 -c:a libvorbis -q:a 3 \
            -fflags +bitexact -flags:a +bitexact "$ogg"
        original=$(audio_shape "$wav")
        converted=$(audio_shape "$ogg")
        if [[ -z $original || $original != "$converted" ]]; then
            echo "$wav: stream shape changed: $original -> $converted" >&2
            exit 1
        fi
        echo "$ogg: $converted"
        {
            printf '[remap]\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\n'
            grep '^uid=' "$wav.import"
            printf '\n[params]\nloop=false\n'
        } > "$ogg.import"
        # Keep ResourceLoader.load(".../audio.wav") working without shipping both streams.
        printf '[remap]\npath="res://%s"\n' "$ogg" > "$wav.remap"
        rm "$wav" "$wav.import"
    done
fi

godot --headless --audio-driver Dummy --import
godot --headless --audio-driver Dummy --export-release Web "$work/site/index.html"
cd "$work/site"
for file in index.html index.js index.audio{,.position}.worklet.js index.wasm index.pck; do
    test -s "$file"
    brotli -q 11 "$file"
done
wc -c index.*
mkdir -p "$out"
cp index.* "$out/"
