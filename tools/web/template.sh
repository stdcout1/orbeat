#!/usr/bin/env bash
# Build the threaded Web release template. Supplying the tarball keeps this offline.
set -euo pipefail
if (( $# < 1 || $# > 2 )); then
    echo "usage: $0 OUTPUT.zip [godot-4.7.2-stable.tar.xz]" >&2
    exit 2
fi
out=$(realpath -m -- "$1")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
source=${2:-$work/godot.tar.xz}
if (( $# == 1 )); then
    curl -fLSs --retry 3 -o "$source" \
        https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/godot-4.7.2-stable.tar.xz
fi
echo "a18ce0ccec3ecc40b0dd6c4f5132ca934e9fb7c2979717940ff32aee1eb35481  $source" | sha256sum -c -
tar -xJf "$source" -C "$work"
cd "$work/godot-4.7.2-stable"
export HOME="$work/home" EM_CACHE="$work/emcache"
mkdir -p "$HOME"
cores=${NIX_BUILD_CORES:-12}
if (( cores < 1 || cores > 12 )); then cores=12; fi
export EMCC_CORES=$cores BINARYEN_CORES=$cores
# Keep 3D, the advanced GUI (OptionButton), native audio mixing and the
# chart loader. GLBs are imported by the editor, not parsed at runtime.
scons -j"$cores" platform=web target=template_release production=yes \
    optimize=size_extra lto=full threads=yes deprecated=no disable_xr=yes \
    disable_physics_2d=yes disable_physics_3d=yes \
    disable_navigation_2d=yes disable_navigation_3d=yes \
    modules_enabled_by_default=no module_gdscript_enabled=yes module_regex_enabled=yes \
    module_freetype_enabled=yes module_text_server_fb_enabled=yes module_webp_enabled=yes \
    module_websocket_enabled=yes module_zip_enabled=yes module_mbedtls_enabled=yes \
    module_ogg_enabled=yes module_vorbis_enabled=yes
install -Dm644 bin/godot.web.template_release.wasm32.zip "$out"
