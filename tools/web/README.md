# Browser checks

Use the shipped export, a local race server, Node.js, Playwright Core, Chromium
and Python 3. Run from the repository root. Set `PLAYWRIGHT_CORE` and
`CHROMIUM` if Node or the shell cannot find them. Use a short `TMPDIR` such as
`/tmp` for Chromium sockets. No public server or additional music is needed.

```sh
web=$(nix build .#web --no-link --print-out-paths)
host=$(nix build .#race-server --no-link --print-out-paths)/bin/orbeat-server
out=$(mktemp -d)
mkdir "$out/solo" "$out/pair" "$out/library"
python3 tools/web/test_song.py "$out/Daybreak.zip"
node tools/web/smoke.cjs "$web" "$out/flight.png"
node tools/web/solo.cjs "$web" "$out/Daybreak.zip" "$out/solo"
node tools/web/community.cjs "$web" "$host" "$out/Daybreak.zip" "$out/library"
node tools/web/playtest.cjs "$web" "$host" "$out/Daybreak.zip" "$out/pair"
```

The real browser tests use a silent Web Audio sink. They exercise the menu,
difficulty selection, bad and good imports, search, reload, solo controls
(including K and L taps and the H horizon lights toggle), restart, results,
private sharing, a public rematch and a forfeit. Check the
screenshots alongside the assertions. The community test starts its own
library, holds a pending file read open, checks the private default, confirms
publication and an exact duplicate, then downloads and reuses the map in a
second profile. The separate [desktop and WebAssembly
replay](parity/README.md) compares song-time simulation events and movement,
not rendered pixels or speaker latency.

## Measure the map transfer

Use the same test scripts and full ZIP for both builds. Set `base_web` and
`base_host` to a previous export and server executable. Run each pair in a
new directory. The short ZIP above tests a full race. In benchmark mode the
test stops once both clients load the long map. Set `SHARE_BENCH=1` for
one fresh trial. The script refuses to overwrite a recorded trial.

```sh
python3 tools/web/test_song.py "$out/full.zip" --full
for i in 1 2 3 4 5; do
  order="base window"
  if [ $((i % 2)) = 0 ]; then order="window base"; fi
  for variant in $order; do
    dir="$out/target-$variant-$i"
    mkdir "$dir"
    if [ "$variant" = base ]; then
      client=$base_web; server=$base_host
    else
      client=$web; server=$host
    fi
    SHARE_BENCH=1 SHARE_RTT_MS=60 SHARE_MBPS=100 \
      node tools/web/playtest.cjs "$client" "$server" "$out/full.zip" "$dir" || exit 1
  done
done
node tools/web/compare-sharing.cjs "$out" target
```

The loopback relay delays each direction by half the round trip and limits
each direction of each socket separately. Zero disables a limit. It does not
simulate Internet loss, TCP congestion or competing clients. Measure uploads
from the first host binary send to the final server acknowledgement. Measure
time to ready from the host approval click to the host receiving both loaded
flags. Download measures the first to last incoming data message, excluding
the first chunk's flight. The `install` field spans that last message to the
guest sending its loaded flag. This includes verification, installation and
preparing the race, not just disk writes. The host's initial import and packing
happen before approval. Each summary lists minimum, median and maximum milliseconds.
The observed minimum speedup divides the fastest old time by the slowest new
time. It describes only those samples.

## Measure race pacing

```sh
WEB_GPU=1 node tools/web/pacing.cjs "$web" "$out/pace.json" 1920 24
WEB_GPU=0 node tools/web/pacing.cjs "$web" "$out/cpu.json" 320 24
WEB_GPU=0 WEB_QUALITY=180p node tools/web/pacing.cjs "$web" "$out/scaled.json" 1920 24
```

Use a new output path per trial. Repeat at width 3840. For a pre-split
title that starts solo on the first Enter, set `OLD_MENU=1`. Each run starts
a fresh Chromium process, measures two seconds on the home screen, then
steers and alternates K and L taps on Dawnline Normal. The race interval
starts three seconds after the start log. Check the input delays and
actual drawing buffer, not just the requested width. Compare at least
five pairs with alternating order. Use up to 144 seconds for a longer run.

`race` counts draw batches per second and intervals between the ends of
successive batches, including gaps across either boundary. Compare p99,
maximum, gaps over 25 and 50 ms, and the separate `callbacks` cadence.
The target is at least 59.5 batches/s and **no** gap above 25 ms in every
trial. Averages can hide a visible hitch. These measurements include
browser scheduling, not monitor presentation or actual speaker latency.

The CPU command uses Chromium’s SwiftShader. Check `device` to confirm.
The last command requests a 1920×1080 window with a 320×180 drawing
buffer. That is not a native 1080p test. The 16:9 limits below are pixel
budgets. Other aspect ratios keep their shape.

| URL parameter or `WEB_QUALITY` value | Effects | Drawing buffer |
| --- | --- | --- |
| Omitted | Automatic | Adaptive |
| `native` | Automatic | Uncapped |
| `full` | Full | Uncapped |
| `fast` | Light | Up to 640×360 |
| `180p` | Light | Up to 320×180 |

Automatic effects use light shaders on SwiftShader, llvmpipe and softpipe.
If the browser hides its renderer, they default to full. That choice lasts
until reload. Adaptive sizing watches visible WebGL commits. When more than
half the gaps in a 1.5 s sample are slow, it drops one step through 1080p,
720p, 450p and 360p. It counts gaps of at least 25 ms above 720p or 40 ms
at 720p and below. Each gap contributes at most 250 ms to the sample.
It never steps back up during the session or picks 180p on its own.

The custom Nix template keeps Godot's explicit frame commits. It tracks
scissor and framebuffer bindings per context instead of reading GL state
back twice per blit. This assumes Godot owns the context. Don't inject
third-party draws into it. The build checks the complete original JS hash,
template anchors and mocked GL transitions before patching. For an engine
update, audit every framebuffer and scissor writer before changing the pin
in `present.cjs`. The shader fallback still queries its state.

The same patch reuses deleted numeric names for buffers, vertex arrays
and fences. Each type has its own list. Emscripten otherwise grows three
lookup tables as the game creates and deletes objects throughout a race.
WebGL still creates a new object for each request. Audit object creation
and deletion together before changing the template.

## Measure rendering

```sh
WEB_GPU=1 WEB_DRAW_TIMERS=1 node tools/web/frames.cjs "$web" "$out/draw.json" 1920 10
WEB_GPU=1 node tools/web/frames.cjs "$web" "$out/frame.json" 1920 10
```

The arguments select a 16:9 viewport width and seconds of Dawnline Normal
after audio starts. The player coasts without steering or hitting notes.
Confirm the reported device, drawing buffer size, audio activity and sample
counts. Use the same GPU and alternate builds. With draw timers the GPU
measurement sums completed WebGL draw queries, excluding waits between
draws. It is not total frame time. Without draw timers the probe uses one
query per submission batch. Both modes add overhead. FPS counts submitted
batches, not display refreshes. Compare `gpu.n` and `draws.n` for each scene.
A lower GPU count means some frames lacked complete query results. An empty
GPU sample means no usable timer, not zero cost.
