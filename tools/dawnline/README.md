# Dawnline

An original instrumental composed for Orbeat. The score, drum sounds, strings,
formant lead, delay and room are generated here; there are no recording, MIDI,
model, or sample-pack inputs. `vocals` is the wordless lead synth and `guitar`
is the plucked arpeggiator in the game's instrument vocabulary.

## Rebuild

The game plays the committed master. Python is **not** needed to run it.
To regenerate the WAV and m2m 1.2.0 documents, run from the repository root
with Python 3.14.10, NumPy 2.5.4 and SciPy 1.18.1 (the Linux x86-64 render
environment):

```sh
python3 -B tools/dawnline/render.py
git diff --exit-code -- songs/dawnline/package
```

This overwrites the generated files, not the Godot `.import` sidecar or
`world.cfg`. Keep the sidecar: its UID and lossless import settings matter.
The noise and oscillator variations use a fixed seed. Other numerical library
builds or architectures may round the final PCM differently. For a clean-room
check, copy just these Python files to `tools/dawnline/` under an empty root
and run the same command there. The generated `songs/dawnline/package/` should
match the tracked WAV and JSON byte for byte on the render platform.

## How the chart fits the music

- `score.py` sets the harmony, melody, dynamics, drum breaks and pedal tones.
  There are 72 bars at 120 BPM. The first kick is at frame 6000 (125 ms).
  Alternate sixteenths swing 600 frames late. All times include that swing.
- `synth.py` renders the events into 48 kHz stereo, including a kick-ducked
  low end, moving combs, dotted-eighth tape returns and a diffuse plate.
  Two quieter passages precede the last double refrain. The final chord
  decays over one bar.
- `render.py` uses those same attack frames and gate ends for the instrument
  maps. One press can hit several lanes. Easy follows the pulse; Normal adds
  eighth-note answers; Hard picks up syncopations; Expert includes ghost
  notes. Every race note links to its source event. Instrument holds describe
  the score, not extra race inputs. The lead's descending legato answers
  start on the preceding release.

After Godot import, the unit tests verify the PCM against the manifest, the
sample/beat relationship including half-even rounding, the four press counts,
chord masses, the world fingerprint and the selected flight phrases:

```sh
godot --headless --audio-driver Dummy --import
godot --headless --audio-driver Dummy -s res://tests/run_tests.gd
```
