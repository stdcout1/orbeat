# Dawnline simulation parity

Run from the repository root with Godot 4.7.2, FFmpeg/ffprobe, Brotli, Node.js,
Playwright Core and Chromium. Set `TEMPLATE` to the path of the threaded Godot
Web release template ZIP.
`PLAYWRIGHT_CORE` and `CHROMIUM` can point to a local module and executable when
those aren't available by name. Keep `TMPDIR` short enough for Chromium's Unix
socket path.

```sh
bash tools/web/parity/run.sh /tmp/orbeat-parity "$TEMPLATE"
```

Use a new or empty output directory each time. The runner archives the current
commit (not uncommitted game edits), installs this test scene as the main scene
only in that copy, and runs it both headlessly with Dummy audio and via the
Vorbis Web release exporter. Chromium runs on loopback with a silent audio sink.
The temporary project and Web build are removed on exit. `commit.txt`, the
import/export and desktop logs, `desktop.json`, `wasm.json` and `report.json`
remain in the output directory.

The same fixed inputs drive Dawnline `full.expert` from countdown to finish.
The opening checks inclusive ±45 and ±110 ms judgements, quarter-millisecond
overshoots, a nearest-note tie and out-of-order catches of notes spaced 113 ms
apart. The rest uses a regular tap grid and repeating steering, not a pilot
derived from the course. Each runtime must resolve every expected target and
chord mass from the source chart, earn a triple-chord surge, miss, crash and skim.

A separate Normal check compares Flow and Practice. It taps each retained
target on time, without steering, chord surge or skim boost. It checks the
first boost, the first steering window, the retained targets and main beats,
and the distance with those inputs.

Event order, timestamps, judgements, crossing kinds and counters must match
exactly. Maximum absolute differences are `1e-5` per geometry, steering, pull
or path component and `1e-6` for distance (m), speed and surge (m/s). The test
compares the two newly generated courses, not a frozen route or finish score.
If an intentional course change removes all skims from this replay, change the
steering fixture rather than dropping skim coverage. This does not test audio
timing, rendering, real-time input delivery or performance.
