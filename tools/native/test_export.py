"""python3 -B -m unittest discover -s tools/native -v"""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from tools.native import export


class DesktopProjectTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which("godot"), "requires Godot on PATH")
    def test_packaged_dawnline_project_imports(self):
        with tempfile.TemporaryDirectory() as tmp:
            project = Path(tmp) / "project"
            export.stage(project, "dawnline")
            paths = subprocess.check_output(
                ["git", "ls-tree", "-rz", "--name-only", "HEAD", "--", "scripts", "scenes", "models"]
            )
            for name in os.fsdecode(paths).split("\0")[:-1]:
                if name.startswith("scripts/notes/demo/") or name.endswith((".sh", ".sculta")):
                    continue
                self.assertTrue((project / name).is_file(), f"Not staged for desktop: {name}")
            export.godot("godot", project, "--import")


class NativeExportTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(tmp.name)
        subprocess.run(["git", "init", "-q"], check=True)
        self.project = Path("staging")
        self.package = Path("songs/demo/package")
        self.chart = self.package / "maps/full.normal.json"
        self.manifest = self.package / "manifest.json"
        self.runtime = [
            Path("scripts/audio/orbit_sound.gd"),
            Path("scripts/ui/visor/glint.png.import"),
            Path("models/notes/smash.glb"),
            Path("scenes/main.tscn"),
            self.package / "song.json",
            self.package / "audio.wav",
            self.package / "audio.wav.import",
            self.chart,
            self.manifest,
        ]
        for path in self.runtime:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("tracked")
        self.manifest.write_text(
            json.dumps(
                {"song": {"title": "Demo"}, "maps": [{"file": "maps/full.normal.json"}]}
            )
        )

    def commit(self):
        subprocess.run(["git", "add", "."], check=True)
        subprocess.run(
            [
                "git",
                "-c",
                "user.name=Fixture",
                "-c",
                "user.email=test@example.invalid",
                "commit",
                "-qm",
                "fixture",
            ],
            check=True,
        )

    def test_only_selected_runtime_blobs_from_head(self):
        for extra in [
            "songs/demo/source.mp3",
            "songs/demo/package/source.mp3",
            "songs/demo/package/preview.html",
            "songs/demo/package/maps/unlisted.json",
            "songs/other/package/audio.wav",
            "tests/unit/test.gd",
            "scripts/notes/demo/test.gd",
            "models/drafts/unused.glb",
            "scripts/ui/private.txt",
            "tools/import.gd",
        ]:
            path = Path(extra)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("excluded")
        self.commit()
        self.chart.write_text("working tree change")
        Path("scripts/audio/untracked.gd").write_text("excluded")
        self.assertEqual(export.stage(self.project, "demo"), "Demo")
        files = {
            p.relative_to(self.project) for p in self.project.rglob("*") if p.is_file()
        }
        self.assertEqual(files, set(self.runtime))
        self.assertEqual((self.project / self.chart).read_text(), "tracked")

    def test_symlink_cannot_supply_required_file(self):
        self.chart.unlink()
        self.chart.symlink_to("../audio.wav")
        self.commit()
        with self.assertRaisesRegex(SystemExit, "Missing regular file"):
            export.stage(self.project, "demo")

    def test_no_path_traversal(self):
        self.manifest.write_text(
            json.dumps({"maps": [{"file": "maps/../../other.json"}]})
        )
        self.commit()
        with self.assertRaisesRegex(SystemExit, "slug"):
            export.stage(self.project, "../demo")
        with self.assertRaisesRegex(SystemExit, "map path"):
            export.stage(self.project, "demo")

    def test_cached_download_is_still_verified(self):
        Path(export.TEMPLATES).write_bytes(b"corrupt")
        with self.assertRaisesRegex(SystemExit, "SHA-256 mismatch"):
            url = f"{export.RELEASE}/{export.TEMPLATES}"
            export.fetch(Path.cwd(), url, export.TEMPLATE_SHA256, 1024)
