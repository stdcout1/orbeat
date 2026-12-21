"""Offline instruments, tape returns and stereo mix for Dawnline."""

from math import pi, sqrt

import numpy as np
from scipy import signal
from score import BAR, BEAT, CHORDS, FRAMES, HARMONY, RATE, frame

TAU = 2 * pi


def seconds(length):
    return np.arange(length) / RATE


def filt(audio, hz, mode="lowpass"):
    sos = signal.butter(2, hz, btype=mode, output="sos", fs=RATE)
    return signal.sosfilt(sos, audio, axis=0)


def hz(midi):
    return 440 * 2 ** ((midi - 69) / 12)


def envelope(t, attack, gate, release):
    return np.minimum(1, t / attack) * np.exp(-np.maximum(0, t - gate) / release)


def hit(note, rng):
    part = note.voice
    duration = (note.end - note.start) / RATE
    t = seconds(round(max(duration + 0.4, 0.7) * RATE))
    noise = rng.standard_normal(len(t))
    if part == "kick":
        phase = TAU * (
            49 * t + 2.55 * (1 - np.exp(-t * 51)) + 0.45 * (1 - np.exp(-t * 560))
        )
        body = np.sin(phase) + 0.16 * np.sin(2 * phase + 0.4)
        click = filt(noise, [1800, 7100], "bandpass") * np.exp(-t * 235)
        x = 0.51 * np.tanh(1.7 * body) * np.exp(-t * 10) + 0.24 * click
    elif part == "snare":
        skin = np.sin(TAU * (188 * t + 0.87 * (1 - np.exp(-t * 70))))
        skin += 0.46 * np.sin(TAU * 325 * t) * np.exp(-t * 12)
        wires = filt(noise, [950, 8800], "bandpass")
        slap = sum(
            np.where(t > d, np.exp(-(t - d) * 180), 0) for d in (0.008, 0.017, 0.026)
        )
        x = 0.245 * skin * np.exp(-t * 20) + 0.25 * wires * (
            0.67 * slap + np.exp(-t * 15)
        )
    else:
        metal = filt(noise, [5800, 15600], "bandpass")
        if part == "hihat":
            decay = 16 if note.step % 8 == 6 else 43
            x = 0.126 * metal * np.exp(-t * decay)
        elif part == "ride":
            rings = sum(np.sin(TAU * t * f) for f in (1567, 2311, 3749, 4411, 5994))
            x = 0.018 * rings * np.exp(-t * 7) + 0.093 * metal * np.exp(-t * 18)
        else:
            wash = filt(noise, [2450, 14000], "bandpass")
            x = (0.15 * wash + 0.042 * metal) * np.exp(-t * 1.28)
    return x * envelope(t, 0.00065, t[-1] - 0.06, 0.008)


def instrument(note, rng):
    length = note.end - note.start
    gate = length / RATE
    t = seconds(length + RATE)
    f = hz(note.pitch)
    if note.voice == "bass":
        phase = TAU * f * (t + 0.0012 * (1 - np.exp(-t * 95)))
        buzz = 0.35 * np.sin(2 * phase - 0.38) + 0.18 * np.sin(3 * phase + 0.74)
        x = np.tanh(1.35 * (np.sin(phase) + buzz * (0.54 + np.exp(-t * 11))))
        return 0.225 * x * envelope(t, 0.006, gate - 0.035, 0.046)
    if note.voice == "guitar":
        phase = (
            TAU * f * (t + 0.00022 * np.sin(t * 12) + 0.00028 * (1 - np.exp(-t * 88)))
        )
        pick = rng.uniform(0.16, 0.38)
        x = 0.45 * np.sin(phase * 1.004) * np.exp(-t * 5)
        for n in range(1, 10):
            decay = 3.7 + 0.66 * n + 0.16 * n * n
            color = np.sin(pi * n * pick) / (n**0.78)
            x += color * np.sin(phase * n * (1 + 0.00015 * n * n)) * np.exp(-t * decay)
        return 0.128 * x * envelope(t, 0.002, 0.85, 0.025)
    vibrato = np.sin(TAU * rng.uniform(4.7, 5.4) * t) * (1 - np.exp(-t * 4))
    phase = TAU * f * (t - 0.0028 * (1 - np.exp(-t * 36)) + 0.00022 * vibrato)
    x = np.sin(phase) + 0.35 * np.sin(phase * 0.997)
    for n in range(2, 11):
        vowel = np.exp(-(((f * n - 830) / 330) ** 2))
        air = np.exp(-(((f * n - 1930) / 470) ** 2))
        x += (0.43 * vowel + 0.24 * air + 0.4 / n) * np.sin(n * phase + 0.6) / sqrt(n)
    return 0.114 * x * envelope(t, 0.02, gate, 0.112)


def bed(bar, rng):
    t = seconds(frame((bar + 1) * BAR) - frame(bar * BAR) + RATE * 2)
    chord = CHORDS[HARMONY[bar]]
    pad = np.zeros((len(t), 2))
    for pitch in chord[1:5]:
        for side in (0, 1):
            drift = rng.uniform(-0.0035, 0.0035) * t + 0.00082 * np.sin(
                4 * t + rng.uniform(0, TAU)
            )
            phase = TAU * hz(pitch) * (t + drift) + rng.uniform(0, TAU)
            pad[:, side] += (
                np.sin(phase) + 0.31 * np.sin(2 * phase) + 0.15 * np.sin(3 * phase)
            )
    attack = 0.34 if bar < 40 else 0.54
    return 0.035 * pad * envelope(t, attack, 1.8, 0.46)[:, None]


def tape(strings):
    for channel in range(2):
        index = np.arange(FRAMES)
        motion = np.sin(index * (TAU / (RATE * 7.3)) + channel * pi)
        delay = 155 + 116 * motion + 9 * np.sin(index * (TAU * 1.81 / RATE))
        dry = strings[:, channel]
        dry += 0.47 * np.interp(index - delay, index, dry)
    echo = strings
    for repeat in range(1, 5):
        offset = repeat * BEAT * 3 // 4
        echo = filt(echo[:, ::-1], 3300)
        strings[offset:] += 0.47**repeat * echo[:-offset]


def render(notes):
    rng = np.random.default_rng(50321)
    mix = np.zeros((FRAMES, 2), dtype=np.float32)
    strings = np.zeros_like(mix)
    pad = np.zeros_like(mix)
    voice = np.zeros_like(mix)
    bass = np.zeros(FRAMES, dtype=np.float32)
    duck = np.ones(FRAMES, dtype=np.float32)
    for bar in range(len(HARMONY)):
        start = frame(bar * BAR)
        chord = bed(bar, rng)
        clip = pad[start : start + len(chord)]
        clip += chord[: len(clip)]
    for note in notes:
        part = note.voice
        start = note.start
        if part == "kick":
            t = seconds(BEAT)
            curve = 1 - np.minimum(t * 150, 1) * 0.79 * np.exp(-t * 9)
            tail = duck[start : start + BEAT]
            np.minimum(tail, curve[: len(tail)], out=tail)
        if part in ("bass", "guitar", "vocals"):
            x = instrument(note, rng)
        else:
            x = hit(note, rng)
        pan = {"ride": -0.46, "cymbal": 0.25, "hihat": 0.41, "snare": -0.06}.get(
            part, 0
        )
        if part == "guitar":
            pan = 0.63 * np.sin(0.32 * note.step + 0.67 * note.pitch)
        dest = {"guitar": strings, "vocals": voice}.get(part, mix)
        clip = dest[start : start + len(x)]
        x = x[: len(clip)] * note.strength
        if part == "bass":
            bass[start : start + len(x)] += x
            continue
        clip[:, 0] += x * sqrt(1 - pan)
        clip[:, 1] += x * sqrt(1 + pan)

    mix += (bass * duck)[:, None]
    tape(strings)
    for bar in (4, 12, 24, 32, 52, 60, 68):
        end = frame(bar * BAR)
        t = seconds(3 * BEAT)
        for side in range(2):
            air = filt(rng.standard_normal(len(t)), [1100, 6400], "bandpass")
            pad[end - len(t) : end, side] += 0.061 * (t / t[-1]) ** 3 * air
    t = seconds(RATE * 2)
    for side in range(2):
        room = rng.standard_normal(len(t)) * np.exp(-t * 3.6) * np.minimum(t * 40, 1)
        room = filt(filt(room, 5200), 270, "highpass") / 84
        send = voice[:, side] + 0.64 * strings[:, side] + 0.22 * mix[:, side]
        pad[:, side] += signal.oaconvolve(send, room)[:FRAMES] * 0.38
    offset = BEAT * 3 // 4
    strings[offset:, 1] += 0.26 * voice[:-offset, 0]
    strings[offset * 2 :, 0] += 0.15 * voice[: -2 * offset, 1]
    mix += (pad + strings) * (0.38 + 0.62 * duck[:, None]) + voice
    mix = filt(mix, 28, "highpass")
    tape_bars = [19.9, 20.25, 22.9, 24, 39.9, 40.25, 43.75, 47, 48, 67.9, 69, 71]
    tape_gains = [1, 0.62, 0.65, 1, 1, 0.5, 0.55, 0.72, 1, 1, 0.74, 0.93]
    mix *= np.interp(np.arange(FRAMES), np.array(tape_bars) * RATE * 2 + frame(0), tape_gains)[
        :, None
    ]
    mix = np.tanh(1.27 * mix)
    mix[-RATE * 2 :] *= np.cos(np.linspace(0, pi / 2, RATE * 2))[:, None] ** 2
    mix *= 0.79 / np.abs(mix).max()
    return np.rint(mix * 32767).astype("<i2")
