#!/usr/bin/env python3
"""Build Linux and Windows releases from committed HEAD, not working-tree files.

Run at the checkout root on x86_64 Linux with Python 3.10+, git, curl, binutils
and the flake's Godot 4.7.2 editor in PATH. The optional cache holds only verified
upstream downloads; sharing it avoids fetching the 1.3 GB archive again.
"""

import argparse
import filecmp
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

VERSION = "4.7.2.stable"
RELEASE = "https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable"
SOURCE = "https://raw.githubusercontent.com/godotengine/godot/4.7.2-stable"
# SHA-256 digest from the official godot-builds release asset metadata.
TEMPLATES = "Godot_v4.7.2-stable_export_templates.tpz"
TEMPLATE_SHA256 = "f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011"
NOTICES = {
    "LICENSE.txt": "b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80",
    "COPYRIGHT.txt": "cb1980c88089573bcacd7221d777c689bb8bbd778799f24c27fca0fe5f774d6d",
}
TARGETS = {
    "Linux": ("linux_release.x86_64", "orbeat"),
    "Windows": ("windows_release_x86_64.exe", "orbeat.exe"),
}


def fetch(cache, url, digest, limit):
    name = url.rsplit("/", 1)[1]
    target = cache / name
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        path = target if target.exists() else Path(tmp) / name
        if path != target:
            subprocess.run(
                [
                    "curl",
                    "-q",
                    "--fail",
                    "--silent",
                    "--show-error",
                    "--location",
                    "--proto",
                    "=https",
                    "--max-redirs",
                    "5",
                    "--connect-timeout",
                    "15",
                    "--max-time",
                    "900",
                    "--retry",
                    "2",
                    "--retry-max-time",
                    "900",
                    "--max-filesize",
                    str(limit),
                    "--output",
                    path,
                    url,
                ],
                check=True,
                timeout=1200,
            )
        if path.is_symlink() or not path.is_file() or path.stat().st_size > limit:
            raise SystemExit(f"Invalid download or cache entry: {name}")
        sha = hashlib.sha256()
        with path.open("rb") as src:
            for block in iter(lambda: src.read(1024 * 1024), b""):
                sha.update(block)
        if sha.hexdigest() != digest:
            raise SystemExit(f"SHA-256 mismatch: {name}")
        if path != target:
            path.replace(target)
    print(f"Verified {name}: {digest}", flush=True)
    return target


RUNTIME = re.compile(
    r"project\.godot|export_presets\.cfg|icon\.svg(?:\.import)?|"
    r"scenes/(?:orb/)?\w+\.(?:tscn|tres)|models/(?:notes/)?\w+\.glb(?:\.import)?|"
    r"scripts/(?:main|debug/tuning_panel|(?:audio|chart|library|network|notes|play|(?:orb|stage)(?:/fast)?|"
    r"race(?:/course|/flight|/gates|/phrases|/pack|/updraft)?|ui(?:/community|/library|/room)?|"
    r"world(?:/profile|/route|/sky)?)"
    r"/\w+)\.(?:gd|gdshader|gdshaderinc)(?:\.uid)?|"
    r"scripts/ui/(?:community/|library/|visor/)?[\w-]+\.(?:svg|ttf|png)(?:\.import)?|scripts/ui/OFL\.txt"
)


def stage(project, slug):
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", slug):
        raise SystemExit("Expected one demo song slug")
    song = f"songs/{slug}"
    package = f"{song}/package"
    tree = subprocess.check_output(
        [
            "git",
            "ls-tree",
            "-rz",
            "HEAD",
            "--",
            "project.godot",
            "export_presets.cfg",
            "icon.svg",
            "icon.svg.import",
            "scenes",
            "models",
            "scripts",
            song,
        ]
    )
    blobs = {}
    for row in tree.split(b"\0")[:-1]:
        metadata, path = row.split(b"\t", 1)
        mode, _, oid = metadata.split()
        if mode in (b"100644", b"100755"):
            blobs[os.fsdecode(path)] = oid

    def copy(name):
        if name not in blobs:
            raise SystemExit(f"Missing regular file in HEAD: {name}")
        dest = project / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        with dest.open("wb") as out:
            subprocess.run(
                ["git", "cat-file", "blob", blobs[name]], stdout=out, check=True
            )
        return dest

    for path in blobs:
        if RUNTIME.fullmatch(path) or path == f"{song}/world.cfg":
            copy(path)
    manifest = json.loads(copy(f"{package}/manifest.json").read_bytes())
    for path in ("audio.wav", "audio.wav.import", "song.json"):
        copy(f"{package}/{path}")
    for entry in manifest["maps"]:
        path = entry["file"]
        if not re.fullmatch(r"maps/[a-z0-9][a-z0-9_.-]{0,79}\.json", path):
            raise SystemExit(f"Unexpected map path: {path}")
        copy(f"{package}/{path}")
    return manifest["song"]["title"]


def godot(binary, cwd, *args):
    run = subprocess.run(
        [binary, "--headless", "--audio-driver", "Dummy", *args],
        cwd=cwd,
        check=False,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=180,
    )
    print(run.stdout, flush=True)
    if run.returncode or "ERROR:" in run.stdout:
        raise SystemExit(f"Godot reported errors: {args}")
    return run.stdout


def build(work, cache, slug, out):
    project = work / "project"
    title = stage(project, slug)
    version = godot("godot", project, "--version").strip()
    if not version.startswith(VERSION + "."):
        raise SystemExit(f"Expected Godot {VERSION}, got {version}")
    archive = fetch(cache, f"{RELEASE}/{TEMPLATES}", TEMPLATE_SHA256, 1281349702)
    templates = work / "data" / "godot" / "export_templates" / VERSION
    templates.mkdir(parents=True)
    with zipfile.ZipFile(archive) as z:
        for name, _ in TARGETS.values():
            with (
                z.open(f"templates/{name}") as src,
                (templates / name).open("wb") as dest,
            ):
                shutil.copyfileobj(src, dest)
    notices = {"OFL.txt": project / "scripts/ui/OFL.txt"}
    for name, digest in NOTICES.items():
        notices[f"GODOT-{name}"] = fetch(cache, f"{SOURCE}/{name}", digest, 200000)

    godot("godot", project, "--import")
    releases = []
    for preset, (template, exe) in TARGETS.items():
        folder = work / f"orbeat-{preset.lower()}-x86_64"
        folder.mkdir()
        binary = folder / exe
        godot("godot", project, "--export-release", preset, binary)
        if not filecmp.cmp(binary, templates / template, shallow=False):
            raise SystemExit(f"Not the unmodified official template: {exe}")
        binary.chmod(0o755)
        if preset == "Linux":
            headers = subprocess.check_output(["readelf", "-l", binary])
            if (
                b"/lib64/ld-linux-x86-64.so.2" not in headers
                or b"/nix/store" in headers
            ):
                raise SystemExit("Not a portable Linux executable")
        elif b"pei-x86-64" not in subprocess.check_output(["objdump", "-f", binary]):
            raise SystemExit("Not an x86_64 PE executable")
        # Release templates cannot use --main-pack. Temporarily put a Linux
        # runtime next to the Windows data pack to exercise it on the CI host.
        linux = folder / "orbeat"
        if preset == "Windows":
            shutil.copyfile(templates / TARGETS["Linux"][0], linux)
            linux.chmod(0o755)
        log = godot(linux, folder, "--quit-after", "10")
        if preset == "Windows":
            linux.unlink()
        if f"Ready: {title} (full.normal)" not in log:
            raise SystemExit(f"{preset} pack failed to load the selected demo")
        for name, path in notices.items():
            shutil.copyfile(path, folder / name)
        if {p.name for p in folder.iterdir()} != {exe, "orbeat.pck", *notices}:
            raise SystemExit(f"Unexpected files in {preset} release")
        fmt = "gztar" if preset == "Linux" else "zip"
        releases.append(
            shutil.make_archive(
                str(folder), fmt, work, folder.name, owner="root", group="root"
            )
        )
    out.mkdir(parents=True, exist_ok=True)
    for release in releases:
        print(shutil.copy(release, out))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new or empty output directory")
    parser.add_argument("slug", help="one permitted demo in songs/<slug>")
    parser.add_argument(
        "--cache", type=Path, help="reusable upstream downloads directory"
    )
    args = parser.parse_args()
    if args.output.exists() and (
        not args.output.is_dir() or any(args.output.iterdir())
    ):
        parser.error("Output must be a new or empty directory")
    if args.cache and args.cache.resolve().is_relative_to(args.output.resolve()):
        parser.error("Keep the download cache outside the output directory")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp).resolve()
        cache = args.cache or work / "downloads"
        cache.mkdir(parents=True, exist_ok=True)
        for var, name in (
            ("HOME", "home"),
            ("XDG_DATA_HOME", "data"),
            ("XDG_CONFIG_HOME", "config"),
            ("XDG_CACHE_HOME", "cache"),
        ):
            os.environ[var] = str(work / name)
            (work / name).mkdir()
        build(work, cache, args.slug, args.output)


if __name__ == "__main__":
    main()
