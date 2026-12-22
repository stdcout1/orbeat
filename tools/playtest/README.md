# Playtest the solo race

Can a pilot keep the beat while choosing where to steer? Run this check
after each gameplay change. It never runs in the game, CI or the usual test
suite. Check the real controls and visuals too: the pilot can’t see the screen.

Use Bash, Git, tar and Godot 4.7.2. With Nix, prefix any command with
`nix shell .#godot -c`. The script tests **committed HEAD**, not local edits.
It imports a temporary copy of Dawnline and the game, with no speaker output
or access to your song library.

```sh
tools/playtest/run.sh normal one
tools/playtest/run.sh normal one practice
tools/playtest/run.sh normal two
tools/playtest/run.sh all one
tools/playtest/run.sh
```

The first two commands compare Start and Practice on the same route. The
third argument defaults to `race`. Easy and Normal use Flow, which leaves
room to steer. Practice keeps the main beats on any tier. Both use the
game’s boost and chord rules. The last command uses `auto` for all tiers. It assigns one decision at a time
to Easy, Normal and Hard. Expert gets two decisions and a shorter delay.
Use `all one` to compare the charts without changing pilots.

| Second argument | Pending decisions | New task delay |
| --- | --- | ---: |
| one | tap or steer | 250 ms |
| two | tap and steer | 250 ms |
| slow | tap or steer | 320 ms |
| fast | tap or steer | 180 ms |
| expert | tap and steer | 180 ms |
| taps | tap only | 250 ms |
| steer | steer only | 250 ms |

## Read the five runs

The five seeds vary the pilot’s aim and delay, not the course. Compare
matching seeds. If `one` misses more than `two`, look for turns
that compete with taps. Compare `fast` with `one` to isolate reaction delay.
Check `taps` and `steer` too. A player should not win by ignoring half the
game. A shorter chart can raise hit rate just by cutting hard notes.

- **hits/targets** counts awarded taps, including perfects. A chord takes
  one press. **misses** counts unplayed targets and **stray** counts presses
  outside the window. Both can happen on one late attempt, even when you
  lose speed only once.
- **other** counts hits credited to a different target than the one the
  pilot aimed for. These are already in hits.
- **crashes/gates** includes solid obstacles and openings. **best** is the
  longest streak. **meters** decides the race.

The command fails on incomplete runs, engine errors, overlapping decisions
that violate the profile or a required task the pilot never attempts.
There is no pass mark for a human player.

## Timing option on hold

Keep the ordinary hit window at ±110 ms and Perfect at ±45 ms. A wider
±125 ms window could help players who tap late. On dense charts the same
change can credit a neighboring note. Before widening it, compare intended
hits and **other** on Hard with the same inputs. Check timing with players
as well as the pilot.

## What the pilot sees

The driver gets the next approach warning at most 2.1 seconds ahead and
the current charge cue, not the full route. It plans a direction near 1.55
seconds out and a correction near 0.65 seconds. If both decisions are
available, a one-focus pilot plans steering first. A two-focus pilot can
plan both. A key held for a planned duration can stay down while it decides
to tap. It aims for an opening, flies over twins and estimates where to
pass a planet, with noisy, rounded positions.

A tap cue seen less than 350 ms after the last press can use 63% of the
usual delay, unless the same attention slot switched to steering. Each
decision delay then varies by up to 25 ms. The pilot aims within 60 ms of
the indicated beat but never presses before its decision is ready. It gets
one attempt per target. Inputs land on 5 ms steps.

The script uses the game's solo course, collision checks, chord weights,
judgements and movement. It reads cue times from game state, not pixels or
sound. These settings model divided attention. They do not measure human
reaction times, display lag, readability or motion sickness.
