# Browser checks

Use the shipped export, a local race server, Node.js, Playwright Core, Chromium
and Python 3. Run from the repository root. Set `PLAYWRIGHT_CORE` and
`CHROMIUM` if Node or the shell cannot find them. Use a short `TMPDIR` such as
`/tmp` for Chromium sockets. No public server or additional music is needed.

```sh
web=$(nix build .#web --no-link --print-out-paths)
host=$(nix build .#race-server --no-link --print-out-paths)/bin/orbeat-server
out=$(mktemp -d)
mkdir "$out/solo" "$out/pair"
python3 tools/web/test_song.py "$out/Daybreak.zip"
node tools/web/smoke.cjs "$web" "$out/flight.png"
node tools/web/solo.cjs "$web" "$out/Daybreak.zip" "$out/solo"
node tools/web/playtest.cjs "$web" "$host" "$out/Daybreak.zip" "$out/pair"
```

The real browser tests use a silent Web Audio sink. They exercise the menu,
difficulty selection, bad and good imports, search, reload, solo controls,
restart, results, private sharing, a public rematch and a forfeit. Check the
screenshots alongside the assertions. The separate [desktop and WebAssembly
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
  for variant in base window; do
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
