# Orbeat

[Play Orbeat in your browser](https://orbeat.nasirk.ca/) or
[download it for Windows and Linux](https://github.com/stdcout1/orbeat/releases/latest).

Race the length of a song. Steer with **WASD** or the **arrow keys**. Press
**K** or **L** when the four arcs close on your core. Alternate the keys for
fast sections. The arcs turn gold within
45 ms of the beat. The timing line, judgement and streak stay below the orb.
Catch a double or triple chord with one press. The larger pearl gives a bigger boost. The music never speeds
up. Whoever travels farthest before the track ends wins.

Watch for the next two pearls to brighten. A miss costs 2.5 m/s. If your
first stray tap arrives within 100 ms after a miss, it still counts as a
stray but costs no extra speed. Another judgement ends that grace period.

Fly through the dust around a planet. Keep your core clear of its bright
rim. In solo races, a close pass earns a short boost once you clear the
obstacle. At the low twin moons, fly high for safety or thread the center
for the boost. Green trails signal the reward. A red fracture means you
hit it and lost speed. Fly inside the bright rim of a glass gate. Its flared
reflections are safe to cross. In solo, look
for three light gates on a rise into the loudest section. On a miss, a
pink ripple contracts around the orb.

**Flashing lights and fast motion.** Press **X** to reduce movement on boosts,
impacts and misses. Use **V** for camera banking, **H** for horizon lights,
and **G** to switch between long and short trails. **Esc** leaves a race.

## Start a race

Choose **Play**, pick a map and difficulty, then **Start**. Press Enter
twice from the title to race the selected chart (initially **Dawnline · Normal**).
**Preview** plays up to 12 seconds. Stars and the curve show how fast the
original chart asks you to tap. The built-in song,
[Dawnline](tools/dawnline/README.md), has four difficulties.

On Easy and Normal, **Start** uses Flow. It drops offbeats from 1.65 seconds
before each crossing to 0.25 seconds after it. Hard and Expert keep the full
chart. For a gentler solo run, choose **Practice** next to Start on any tier.
You fly the same route and tap only the main beats. Flow and Practice give
50% more speed per main beat, up to the usual pace limit. The timing windows
and track speed stay the same.

Choose **Library** on the home screen to browse community maps. **Back**
or **Esc** returns home. Downloading a map opens **Play** with that song
and difficulty selected.

**Maps** lists local songs. **+ Import** saves a [WAV map ZIP](docs/import.md)
on this device. **Keep private** is the default. Choose **Share publicly**
only if you can distribute every map and the recording. Anyone on the server
can download a copy from **Library** when the operator enables it.

Choose **Multiplayer** for either of these modes.

- **Race a friend**. Choose the map and difficulty before hosting. Copy the
  six-character code and send it privately. Your friends enter the code under
  **Race a friend**. With 2–16 pilots including the host, launch once all are ready.
- If a friend needs your imported map, opt in to sharing **before** hosting.
  They choose **Download and save**. Check the pilot number and name before
  approving. A name is not proof of identity. Only share files you may distribute.
  For the built-in track or a matching local copy, nothing needs to transfer.
- **Find a rival** pairs two pilots with exactly the same local map and tier.
  No files are exchanged. Quit after the start and you forfeit.

Look at the top right for your place and a colored dot for each active pilot.
The rail projects the finish distance from the leader's pace. It can move.
A chevron marks a rival behind you. Look for the pennant as they pass.
Other pilots tug on your wake without steering your orb.
Distance is client-reported with server bounds, not cheat-proof.

## Browser quality

Start with the default. The game lowers the drawing resolution if frames
keep arriving late. It keeps the window size, controls and song timing.
Reload to try the full resolution again.

If the browser still stutters, add `?quality=fast` to the game URL. This
uses lighter effects and limits the drawing buffer to 640×360 at 16:9.
For software rendering, `?quality=180p` lowers the limit to 320×180. Text
will look softer. Use `?quality=full` for full effects at the browser’s
native drawing resolution, even on slow devices.

## Build

Use Godot 4.7.2 or Nix with flakes on x86-64 Linux.

```sh
nix run .                          # packaged Linux game
nix run .#race-server -- --help
nix build .#web                    # threaded web export in result/
nix flake check -L
```

With Git, Python 3.10+, curl and binutils on x86-64 Linux, build portable
desktop packages from **committed HEAD**:

```sh
nix shell .#godot -c python3 tools/native/export.py build/desktop dawnline
```

Extract the whole archive, then launch `orbeat` or `orbeat.exe` beside the
pack. Browser builds need HTTPS (or localhost for testing), cross-origin
isolation and WebGL 2. See [deployment](docs/deployment.md) for server setup
and [browser tests](tools/web/README.md) for replays and performance checks.

After gameplay changes, run the [solo playtest](tools/playtest/README.md)
on the new commit. Compare `tools/playtest/run.sh normal one` with
`tools/playtest/run.sh normal one practice`. The pilot makes one decision at
a time. This is a manual check, separate from the test suite.

## Notices

Godot [license](licenses/LICENSE.txt) and [third-party notices](licenses/COPYRIGHT.txt).
Barlow Condensed [font license](scripts/ui/OFL.txt).
The synthetic m2m conformance fixtures have their [own license](tests/fixtures/m2m/LICENSE).
