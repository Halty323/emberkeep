#!/usr/bin/env python3
"""Makes every sound in the Roblox game: one sheet of effects and five loops
of music, all original apart from the recorded impacts (Kenney, CC0).

    pip install numpy        (and ffmpeg on the path)
    python3 tools/sounds.py  (from the roblox/ folder)

It writes assets/audio/*.ogg and src/shared/SoundSheet.luau, which says where
in the sheet each effect is. Roblox limits how many audio files an account
may upload in a month, so the effects share one file and the game plays a
region of it. The spell sounds are the Godot game's recipes
(scripts/spell_audio.gd), rendered at twice the rate.
"""
import pathlib
import subprocess
import sys

import numpy as np

RATE = 44100
HERE = pathlib.Path(__file__).resolve().parent.parent
IMPACTS = HERE.parent / "assets" / "audio" / "impacts"
OUT = HERE / "assets" / "audio"
TAU = 2 * np.pi


def times(duration):
    return np.arange(int(RATE * duration)) / RATE


# The Godot game's voices --------------------------------------------------------


def envelope(t, attack, decay):
    return (np.minimum(t / attack, 1.0) if attack > 0 else 1.0) * np.exp(-t * decay)


def glide(t, duration, start, end):
    """The phase of a pitch that slides from one frequency to another."""
    return np.cumsum(TAU * (start + (end - start) * t / duration) / RATE)


def sweep(duration, start, end, level, attack, decay):
    t = times(duration)
    return np.sin(glide(t, duration, start, end)) * level * envelope(t, attack, decay)


def wobble(duration, start, end, level, rate, depth):
    t = times(duration)
    pitch = (start + (end - start) * t / duration) * (1 + depth * np.sin(TAU * rate * t))
    return np.sin(np.cumsum(TAU * pitch / RATE)) * level * envelope(t, 0.006, 8.0)


def buzz(duration, start, end, level, attack, decay, harmonics):
    t = times(duration)
    phase = glide(t, duration, start, end)
    wave = sum(np.sin(phase * k) / k for k in range(1, harmonics + 1))
    return wave * 0.55 * level * envelope(t, attack, decay)


def onepole(signal, bright):
    """A low-pass whose cutoff moves; `bright` is the filter's step at 22050 Hz."""
    step = 1 - np.sqrt(1 - np.clip(bright, 0.005, 1.0))
    out = np.empty_like(signal)
    low = 0.0
    for i, (x, a) in enumerate(zip(signal.tolist(), np.broadcast_to(step, signal.shape).tolist())):
        low += (x - low) * a
        out[i] = low
    return out


def noise(duration, level, bright_start, bright_end, attack, decay, seed):
    t = times(duration)
    bright = np.clip(bright_start + (bright_end - bright_start) * t / duration, 0.005, 1.0)
    raw = np.random.default_rng(seed).uniform(-1, 1, len(t)) * 1.3
    return onepole(raw, bright) * level * (1 + (1 - bright) * 2) * envelope(t, attack, decay)


def crackle(duration, count, level, seed):
    rng = np.random.default_rng(seed)
    out = np.zeros(int(RATE * duration))
    for _ in range(count):
        at = rng.integers(0, max(1, len(out) - 400))
        n = min(280, len(out) - at)
        out[at : at + n] += rng.uniform(-1, 1, n) * rng.uniform(0.3, 1) * level * np.exp(-np.arange(n) / 36)
    return out


def ping(duration, pitch, level, delay, decay):
    t = times(duration) - delay
    wave = (np.sin(TAU * pitch * t) + 0.3 * np.sin(TAU * pitch * 2.76 * t)) * level * envelope(np.maximum(t, 0), 0.002, decay)
    return np.where(t < 0, 0, wave)


def pings(duration, count, low, high, level, seed):
    rng = np.random.default_rng(seed)
    out = np.zeros(int(RATE * duration))
    for _ in range(count):
        one = ping(duration, rng.uniform(low, high), rng.uniform(0.4, 1) * level, rng.uniform(0, duration * 0.7), 22)
        out += one
    return out


def bubbles(duration, count, low, high, level, seed):
    rng = np.random.default_rng(seed)
    out = np.zeros(int(RATE * duration))
    for c in range(count):
        at = int((duration * 0.8 * c / count + rng.uniform(0, 0.04)) * RATE)
        pitch = (low + (high - low) * c / count) * rng.uniform(0.9, 1.1)
        t = times(0.09)[: len(out) - at]
        out[at : at + len(t)] += np.sin(np.cumsum(TAU * pitch * (1 + t * 9) / RATE)) * level * envelope(t, 0.004, 30)
    return out


def chord(duration, pitches, level, attack, decay):
    t = times(duration)
    wave = sum(np.sin(TAU * p * t * (1 + 0.002 * np.sin(t * 5))) for p in pitches)
    return wave * level * envelope(t, attack, decay)


def swell(signal, power):
    n = len(signal)
    shape = (np.arange(n) / n) ** power
    shape[-120:] *= np.linspace(1, 0, 120)
    return signal * shape


def tone(start, end, duration, level):
    t = times(duration) / duration
    return np.sin(glide(times(duration), duration, start, end)) * (1 - t) ** 2 * np.minimum(t * 25, 1) * level


def mix(*layers):
    out = np.zeros(max(len(layer) for layer in layers))
    for layer in layers:
        out[: len(layer)] += layer
    return out


def later(signal, delay):
    return np.concatenate([np.zeros(int(RATE * delay)), signal])


# New voices -------------------------------------------------------------------------


def bell(duration, pitch, level, delay=0.0, decay=3.0):
    """A struck bell: partials that are not quite in tune with each other."""
    t = times(duration - delay)
    wave = np.zeros(len(t))
    for ratio, weight, fall in ((0.5, 0.35, 0.7), (1, 1, 1), (2.0, 0.55, 1.6), (2.76, 0.35, 2.4), (5.4, 0.15, 4.5)):
        wave += np.sin(TAU * pitch * ratio * t) * weight * np.exp(-t * decay * fall)
    return later(wave * level * np.minimum(t / 0.003, 1), delay)


def gong(duration, pitch, level):
    t = times(duration)
    wave = np.zeros(len(t))
    rng = np.random.default_rng(71)
    for i in range(14):
        ratio = 1 + i * 0.61 + rng.uniform(-0.08, 0.08)
        rise = 0.004 + 0.05 * i  # the high partials bloom after the blow
        wave += np.sin(TAU * pitch * ratio * t + rng.uniform(0, TAU)) * np.minimum(t / rise, 1) * np.exp(-t * (0.9 + i * 0.22)) / (1 + i * 0.35)
    return wave * level


def impact(name):
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(IMPACTS / f"{name}.ogg"), "-f", "f32le", "-ac", "1", "-ar", str(RATE), "-"],
        check=True,
        capture_output=True,
    ).stdout
    wave = np.frombuffer(raw, dtype="<f4").astype(float)
    loud = np.nonzero(np.abs(wave) > 0.004)[0]
    return wave[max(0, loud[0] - 40) : loud[-1] + 1]


def effects():
    """Every effect, by name. A name ending in _1, _2... is one take of several."""
    e = {
        # A flying spell's cast, by element.
        "cast_ember": mix(sweep(0.24, 520, 600, 0.35, 0.004, 9), noise(0.24, 0.45, 0.25, 0.05, 0.01, 10, 11), crackle(0.24, 14, 0.35, 12)),
        "cast_frost": mix(sweep(0.28, 1180, 1260, 0.3, 0.003, 8), sweep(0.28, 1771, 1890, 0.14, 0.003, 11), sweep(0.28, 2360, 2400, 0.08, 0.002, 14)),
        "cast_storm": mix(buzz(0.2, 1200, 380, 0.32, 0.002, 10, 5), crackle(0.2, 22, 0.4, 13)),
        "cast_venom": mix(wobble(0.24, 260, 520, 0.45, 18, 0.03), noise(0.24, 0.18, 0.08, 0.02, 0.01, 12, 14)),
        "cast_radiance": mix(sweep(0.34, 880, 900, 0.28, 0.02, 6), sweep(0.34, 1320, 1350, 0.18, 0.03, 6.5), sweep(0.34, 1760, 1800, 0.08, 0.04, 7)),
        "cast_glass": mix(ping(0.24, 1600, 0.3, 0, 16), ping(0.24, 2410, 0.22, 0.03, 18), ping(0.24, 3200, 0.1, 0.055, 22)),
        "cast_wax": mix(sweep(0.22, 240, 140, 0.5, 0.004, 9), noise(0.22, 0.25, 0.06, 0.02, 0.005, 14, 15)),
        "cast_tide": mix(wobble(0.26, 420, 260, 0.3, 26, 0.05), noise(0.26, 0.35, 0.3, 0.04, 0.01, 9, 16)),
        # A ray, and lightning: the crack, then the rumble after it.
        "ray": mix(buzz(0.34, 180, 170, 0.32, 0.006, 4, 6), sweep(0.34, 1400, 2300, 0.12, 0.01, 5), noise(0.34, 0.12, 0.5, 0.3, 0.005, 6, 21)),
        "crack": mix(noise(0.42, 0.45, 0.4, 0.08, 0.004, 16, 32), sweep(0.42, 85, 50, 0.45, 0.004, 7), crackle(0.42, 12, 0.22, 33)),
        # An eruption: a breath as the rune is drawn, then what rises.
        "conjure": swell(noise(0.2, 0.3, 0.08, 0.3, 0, 0, 41), 1.6),
        "rise_ember": mix(noise(0.55, 0.55, 0.35, 0.04, 0.008, 6, 51), sweep(0.55, 95, 48, 0.55, 0.004, 5), crackle(0.55, 26, 0.35, 52)),
        "rise_frost": mix(crackle(0.5, 40, 0.55, 53), ping(0.5, 1520, 0.25, 0, 9), ping(0.5, 2280, 0.18, 0.05, 11), noise(0.5, 0.25, 0.8, 0.4, 0.002, 12, 54)),
        "rise_storm": mix(noise(0.8, 0.4, 0.35, 0.05, 0.006, 9, 55), sweep(0.8, 60, 32, 0.5, 0.01, 3.5), crackle(0.8, 12, 0.2, 56)),
        "rise_venom": bubbles(0.65, 7, 280, 640, 0.4, 57),
        "rise_radiance": mix(chord(0.9, [440.0, 554.4, 659.3, 880.0], 0.16, 0.12, 2.6), sweep(0.9, 1760, 1790, 0.05, 0.2, 3)),
        "rise_glass": mix(pings(0.55, 16, 1800, 4200, 0.25, 58), noise(0.55, 0.35, 0.9, 0.5, 0.001, 16, 59)),
        "rise_wax": mix(noise(0.6, 0.7, 0.2, 0.03, 0.01, 5, 60), bubbles(0.6, 5, 160, 320, 0.3, 61)),
        "rise_tide": mix(noise(0.6, 0.75, 0.45, 0.05, 0.004, 6, 62), pings(0.6, 6, 700, 1400, 0.15, 63)),
        "blast": mix(noise(0.9, 0.6, 0.4, 0.03, 0.006, 5, 64), sweep(0.9, 75, 34, 0.7, 0.003, 3.2), crackle(0.9, 30, 0.35, 65)),
        # Fighting.
        "hit": mix(tone(170, 65, 0.1, 0.8), noise(0.07, 0.4, 0.25, 0.05, 0.001, 40, 22)),
        "crit": mix(tone(200, 60, 0.14, 0.8), ping(0.22, 1240, 0.25, 0.0, 16), noise(0.07, 0.5, 0.5, 0.1, 0.001, 40, 23)),
        "kill": mix(tone(230, 55, 0.24, 0.7), noise(0.24, 0.5, 0.3, 0.03, 0.002, 14, 24)),
        "hurt": mix(tone(190, 70, 0.3, 0.8), noise(0.16, 0.5, 0.1, 0.02, 0.002, 18, 25)),
        "dash": mix(tone(150, 660, 0.2, 0.25), swell(noise(0.24, 0.7, 0.05, 0.4, 0, 3, 26), 0.6)),
        "reaction": mix(sweep(0.6, 120, 42, 0.7, 0.003, 6), noise(0.5, 0.4, 0.5, 0.05, 0.002, 9, 27), bell(0.9, 784, 0.16, 0.02, 5), bell(0.9, 1174.7, 0.12, 0.06, 5)),
        "boss": mix(gong(3.4, 73.4, 0.42), sweep(1.2, 62, 38, 0.6, 0.004, 3)),
        "fallen": mix(gong(2.6, 98, 0.3), sweep(1.6, 90, 28, 0.7, 0.004, 2.4), noise(1.4, 0.5, 0.35, 0.02, 0.004, 3, 28), crackle(1.2, 40, 0.3, 29)),
        "down": mix(sweep(1.3, 330, 110, 0.35, 0.02, 2.4), sweep(1.3, 262, 87, 0.25, 0.02, 2.4), noise(0.5, 0.3, 0.1, 0.01, 0.01, 8, 30)),
        "relight": mix(swell(noise(0.35, 0.5, 0.05, 0.5, 0, 0, 31), 1.4), later(bell(1.2, 523.3, 0.3, 0, 3.2), 0.28), later(bell(1.1, 784, 0.22, 0, 3.4), 0.38), later(bell(1.0, 1046.5, 0.18, 0, 3.6), 0.48)),
        # The tower.
        "coin": mix(ping(0.24, 1320, 0.35, 0, 18), ping(0.24, 1980, 0.25, 0.045, 18)),
        "lantern": mix(noise(0.4, 0.45, 0.05, 0.3, 0.05, 8, 34), later(bell(0.8, 659.3, 0.25, 0, 5), 0.06)),
        "door": mix(tone(260, 520, 0.25, 0.3), noise(0.3, 0.3, 0.04, 0.02, 0.02, 9, 35)),
        "gate": mix(sweep(1.2, 55, 40, 0.6, 0.05, 2.2), noise(1.2, 0.6, 0.03, 0.02, 0.08, 2.4, 36), crackle(1.0, 16, 0.2, 37)),
        "relic": mix(bell(1.3, 440, 0.3, 0, 3.2), bell(1.3, 659.3, 0.26, 0.09, 3.2), bell(1.3, 880, 0.24, 0.18, 3.2)),
        "stair": mix(*[bell(2.0, p, 0.24, i * 0.11, 2.4) for i, p in enumerate((293.7, 370, 440, 587.3))]),
        "curse": mix(chord(1.1, [146.8, 155.6, 220.0], 0.28, 0.04, 2.6), noise(1.0, 0.3, 0.06, 0.02, 0.1, 3, 38)),
        # The Hearth and the screens.
        "click": mix(ping(0.06, 880, 0.3, 0, 60), noise(0.03, 0.35, 0.3, 0.1, 0.0005, 120, 39)),
        "tab": mix(ping(0.07, 1175, 0.25, 0, 55), noise(0.025, 0.25, 0.4, 0.1, 0.0005, 120, 40)),
        "open": swell(noise(0.13, 0.5, 0.1, 0.35, 0, 0, 43), 0.7),
        "close": swell(noise(0.11, 0.4, 0.35, 0.08, 0, 6, 44), 0.4),
        "ember": ping(0.3, 1568, 0.35, 0, 13),
        "call": mix(ping(0.35, 988, 0.35, 0, 12), ping(0.35, 1319, 0.3, 0.09, 12)),
        "notice": mix(bell(0.9, 587.3, 0.28, 0, 4.5), bell(0.9, 880, 0.22, 0.1, 4.5)),
        "quest": mix(*[bell(1.4, p, 0.26, i * 0.1, 3.4) for i, p in enumerate((587.3, 740, 880))]),
        "levelup": mix(*[bell(2.4, p, 0.24, i * 0.09, 2.2) for i, p in enumerate((293.7, 440, 587.3, 740, 880, 1174.7))]),
        "bought": mix(ping(0.5, 1320, 0.28, 0, 12), ping(0.5, 1760, 0.24, 0.06, 12), ping(0.5, 2637, 0.16, 0.12, 11)),
        "gift": mix(pings(1.2, 14, 1400, 3500, 0.16, 45), *[bell(1.6, p, 0.2, i * 0.12, 3) for i, p in enumerate((523.3, 659.3, 784, 1046.5))]),
        "victory": mix(
            *[bell(4.0, p, 0.2, i * 0.14, 1.5) for i, p in enumerate((293.7, 370, 440, 587.3, 740, 880))],
            later(chord(3.0, [146.8, 220.0, 293.7, 370.0], 0.13, 0.25, 1.1), 0.84),
            later(gong(3.0, 146.8, 0.12), 0.84),
        ),
        "defeat": mix(
            *[bell(3.6, p, 0.2, i * 0.32, 1.6) for i, p in enumerate((440, 349.2, 293.7, 220))],
            later(chord(2.6, [110.0, 146.8, 174.6], 0.16, 0.4, 1.3), 0.96),
        ),
    }
    for group, takes in {
        "break_wood": ["impact_wood_heavy_000", "impact_wood_heavy_001", "impact_wood_heavy_002"],
        "door_slam": ["impact_wood_heavy_003", "impact_wood_heavy_004"],
        "door_lock": ["impact_metal_heavy_001", "impact_metal_heavy_003"],
    }.items():
        for i, take in enumerate(takes):
            e[f"{group}_{i + 1}"] = impact(take)
    # The small animals.
    e["mouse"] = mix(sweep(0.09, 3100, 3900, 0.3, 0.004, 14), later(sweep(0.1, 3500, 2900, 0.22, 0.004, 14), 0.1))
    t = times(1.8)
    e["purr"] = mix(noise(1.8, 0.6, 0.05, 0.04, 0.12, 0.2, 70), sweep(1.8, 52, 48, 0.5, 0.1, 0.3)) * (0.35 + 0.65 * np.abs(np.sin(np.pi * 24 * t))) * np.sin(np.pi * t / 1.8) ** 0.5
    return e


def tidy(wave, peak=0.8):
    """Fades the last few milliseconds, so nothing ends in a click, and sets the level."""
    wave = wave - np.mean(wave)
    n = min(len(wave) // 4, int(RATE * 0.02))
    wave[-n:] *= np.linspace(1, 0, n)
    wave[:44] *= np.linspace(0, 1, 44)
    return wave * peak / np.max(np.abs(wave))


GAP = 0.12  # silence between two effects, so a region never hears its neighbour


def sheet():
    parts, regions, at = [np.zeros(int(RATE * GAP))], [], GAP
    for name, wave in effects().items():
        wave = tidy(wave)
        parts += [wave, np.zeros(int(RATE * GAP))]
        regions.append((name, at, len(wave) / RATE))
        at = sum(len(p) for p in parts) / RATE
    return np.concatenate(parts), regions


# Music --------------------------------------------------------------------------------


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


NOTES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def midi(name):
    """'F#4' as a MIDI number."""
    shift = name.count("#") - name.count("b")
    return 12 * (int(name[-1]) + 1) + NOTES[name[0]] + shift


def held(t, length, attack, release):
    """Up over `attack`, held, and down over `release` once the note ends."""
    return np.minimum(t / attack, 1) * np.clip(1 - (t - length) / release, 0, 1)


def pluck(pitch, length, seed):
    """A string plucked with a soft finger (Karplus and Strong)."""
    period = int(RATE / pitch)
    count = int(RATE * min(3.2, length + 1.6))
    rng = np.random.default_rng(seed)
    block = rng.uniform(-1, 1, period)
    for _ in range(3):  # a duller finger
        block = (block + np.roll(block, 1)) / 2
    keep = 0.994 ** (1 + (pitch / 330))
    out = [block]
    for _ in range(count // period):
        block = (block + np.roll(block, 1)) * 0.5 * keep
        out.append(block)
    wave = np.concatenate(out)
    # The period is a whole number of samples; stretch the string into tune.
    ratio = pitch / (RATE / period)
    at = np.arange(int(len(wave) / ratio) - 2) * ratio
    wave = np.interp(at, np.arange(len(wave)), wave)[:count]
    t = np.arange(len(wave)) / RATE
    return wave * np.minimum(t / 0.002, 1) * np.clip((len(wave) / RATE - t) / 0.3, 0, 1)


def pad(pitch, length, seed):
    t = times(length + 1.4)
    rng = np.random.default_rng(seed)
    wave = np.zeros(len(t))
    for detune in (-0.0035, 0.0, 0.004):
        for k in range(1, 8):
            wave += np.sin(TAU * pitch * (1 + detune) * k * t + rng.uniform(0, TAU)) / k**1.9
    return wave * held(t, length, 0.7, 1.4) * 0.3


def choir(pitch, length, seed):
    t = times(length + 1.0)
    rng = np.random.default_rng(seed)
    wave = np.zeros(len(t))
    for voice in range(4):
        depth = 0.004 * np.minimum(t / 0.6, 1)
        rate = rng.uniform(4.6, 5.6)
        phase = np.cumsum(TAU * pitch * (1 + rng.uniform(-0.004, 0.004) + depth * np.sin(TAU * rate * t + rng.uniform(0, TAU))) / RATE)
        for k in range(1, 15):
            f = pitch * k
            if f > 5000:
                break
            # "Aah": what the mouth lets through.
            shape = np.exp(-(((f - 700) / 260) ** 2)) + 0.55 * np.exp(-(((f - 1150) / 260) ** 2)) + 0.14 * np.exp(-(((f - 2700) / 500) ** 2)) + 0.12
            wave += np.sin(phase * k + rng.uniform(0, TAU)) * shape / k**0.6
    return wave * held(t, length, 0.45, 1.0) * 0.14


def flute(pitch, length, seed):
    t = times(length + 0.3)
    vibrato = 0.006 * np.clip((t - 0.25) / 0.4, 0, 1) * np.sin(TAU * 5.1 * t)
    phase = np.cumsum(TAU * pitch * (1 + vibrato) / RATE)
    wave = np.sin(phase) + 0.28 * np.sin(phase * 2) + 0.1 * np.sin(phase * 3)
    breath = onepole(np.random.default_rng(seed).uniform(-1, 1, len(t)), 0.25) * 0.1
    return (wave + breath) * held(t, length, 0.07, 0.25) * 0.5


def celesta(pitch, length, seed):
    t = times(min(3.0, length + 2.0))
    wave = np.sin(TAU * pitch * t + 1.6 * np.exp(-t * 6) * np.sin(TAU * pitch * 4 * t)) + 0.3 * np.sin(TAU * pitch * 2 * t)
    return wave * envelope(t, 0.002, 2.4) * 0.5


def bass(pitch, length, seed):
    t = times(length + 0.25)
    wave = np.sin(TAU * pitch * t) + 0.4 * np.sin(TAU * pitch * 2 * t) + 0.12 * np.sin(TAU * pitch * 3 * t)
    return wave * held(t, length, 0.02, 0.25) * np.exp(-t * 0.9) * 0.7


def strings(pitch, length, seed):
    """Low strings, bowed short."""
    t = times(length + 0.12)
    rng = np.random.default_rng(seed)
    wave = np.zeros(len(t))
    for detune in (-0.003, 0.0025):
        for k in range(1, 13):
            wave += np.sin(TAU * pitch * (1 + detune) * k * t + rng.uniform(0, TAU)) / k * np.exp(-t * k * 0.7)
    return wave * held(t, length * 0.8, 0.018, 0.12) * np.exp(-t * 2.2) * 0.42


def brass(pitch, length, seed):
    t = times(length + 0.25)
    bright = np.minimum(t / 0.12, 1) * (0.75 + 0.25 * np.exp(-t * 2))
    wave = np.zeros(len(t))
    for detune in (-0.002, 0.002):
        for k in range(1, 10):
            wave += np.sin(TAU * pitch * (1 + detune) * k * t) / k * bright ** (k * 0.8)
    return wave * held(t, length, 0.05, 0.22) * 0.36


def organ(pitch, length, seed):
    t = times(length + 0.5)
    wave = sum(np.sin(TAU * pitch * r * t) * w for r, w in ((0.5, 0.6), (1, 1), (2, 0.55), (3, 0.3), (4, 0.25), (6, 0.1), (8, 0.08)))
    return wave * held(t, length, 0.06, 0.5) * (1 + 0.04 * np.sin(TAU * 5.5 * t)) * 0.3


def drum(kind, seed):
    if kind == "frame":
        return mix(sweep(0.5, 128, 78, 0.8, 0.002, 9), noise(0.06, 0.5, 0.3, 0.05, 0.001, 50, seed))
    if kind == "low":
        return mix(sweep(1.2, 86, 44, 1.0, 0.003, 4.2), noise(0.12, 0.6, 0.2, 0.02, 0.001, 30, seed))
    if kind == "rim":
        return mix(ping(0.08, 1050, 0.4, 0, 60), noise(0.04, 0.4, 0.8, 0.4, 0.0005, 90, seed))
    if kind == "shaker":
        t = times(0.09)
        raw = np.random.default_rng(seed).uniform(-1, 1, len(t))
        return (raw - onepole(raw, 0.75)) * np.sin(np.pi * t / 0.09) ** 2 * 0.5
    if kind == "crash":
        t = times(2.6)
        raw = np.random.default_rng(seed).uniform(-1, 1, len(t))
        return (raw - onepole(raw, 0.5)) * envelope(t, 0.004, 1.9) * 0.55
    raise ValueError(kind)


class Song:
    """A loop: what rings past the end is folded back onto the start."""

    def __init__(self, bpm, beats, seed):
        self.beat = 60 / bpm
        self.length = int(round(beats * self.beat * RATE))
        self.beats = beats
        self.dry = np.zeros((2, self.length))
        self.wet = np.zeros((2, self.length))
        self.rng = np.random.default_rng(seed)
        self.count = 0

    def add(self, wave, at, level, pan=0.0, wet=0.3):
        start = int(round((at % self.beats) * self.beat * RATE))
        sides = (np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4))
        where = (start + np.arange(len(wave))) % self.length
        for side in (0, 1):
            np.add.at(self.dry[side], where, wave * level * sides[side])
            np.add.at(self.wet[side], where, wave * level * sides[side] * wet)

    def note(self, voice, pitch, at, beats, level, pan=0.0, wet=0.3):
        self.count += 1
        # Nobody plays exactly on the beat, or exactly as loud.
        human = self.rng.normal(0, 0.006) / self.beat
        level *= self.rng.uniform(0.88, 1.06)
        pitch = midi(pitch) if isinstance(pitch, str) else pitch
        self.add(voice(hz(pitch), beats * self.beat, self.count), at + human, level, pan, wet)

    def hit(self, kind, at, level, pan=0.0, wet=0.2):
        self.count += 1
        self.add(drum(kind, self.count), at + self.rng.normal(0, 0.004) / self.beat, level * self.rng.uniform(0.85, 1.05), pan, wet)

    def line(self, voice, tune, at, level, pan=0.0, wet=0.35):
        """'F#5:2 E5:1 -:1' is notes and rests with their beats."""
        for word in tune.split():
            name, beats = word.split(":")
            beats = float(beats)
            if name != "-":
                self.note(voice, name, at, beats * 0.96, level, pan, wet)
            at += beats
        return at

    def finish(self, seconds=2.4, loud=-19.0):
        # A stone room, made of noise that dies away. Convolved round the loop.
        t = times(seconds)
        rng = np.random.default_rng(5)
        out = np.empty_like(self.dry)
        for side in (0, 1):
            tail = onepole(rng.normal(0, 1, len(t)), 0.35) * np.exp(-t * 6.9 / seconds) * np.minimum(t / 0.012, 1)
            tail /= np.sqrt(np.sum(tail**2))
            room = np.zeros(self.length)
            room[: len(tail)] = tail
            out[side] = self.dry[side] + np.fft.irfft(np.fft.rfft(self.wet[side]) * np.fft.rfft(room), self.length)
        # Phones have no bass to speak of: less of it, and a little more air.
        f = np.fft.rfftfreq(self.length, 1 / RATE)
        tilt = 10 ** ((-6 / (1 + (f / 130) ** 2) + 5 / (1 + (1400 / np.maximum(f, 1)) ** 2)) / 20)
        out = np.fft.irfft(np.fft.rfft(out) * tilt, self.length)
        out -= out.mean(axis=1, keepdims=True)
        out *= 10 ** (loud / 20) / np.sqrt(np.mean(out**2))
        return np.tanh(out * 1.05) / 1.05  # rounds off the rare peak


def triad(name):
    """'Am', 'F', 'Bb', 'Dm' as three notes round middle C."""
    minor = name.endswith("m")
    root = midi((name[:-1] if minor else name) + "3")
    return [root, root + (3 if minor else 4), root + 7]


def hearth():
    """Home: a slow waltz for harp and flute in D."""
    a = "D D Bm Bm G A D A".split()
    b = "G A F#m Bm Em G A A".split()
    form = [a, a, b, a, b, a]
    s = Song(92, 6 * 24, 101)
    tune_a = "F#5:2 E5:1 D5:2 A4:1 B4:1 D5:1 F#5:1 E5:2 D5:1 G5:2 F#5:1 E5:2 C#5:1 D5:3 -:3"
    tune_a2 = "F#5:1 G5:1 A5:1 F#5:2 D5:1 B4:1 D5:1 F#5:1 B5:2 A5:1 G5:2 E5:1 C#5:1 E5:1 A5:1 F#5:3 -:3"
    tune_b = "B5:2 A5:1 A5:2 G5:1 F#5:2 A5:1 B5:3 G5:2 F#5:1 E5:2 D5:1 E5:3 C#5:2 -:1"
    for section, chords in enumerate(form):
        for bar, name in enumerate(chords):
            at = section * 24 + bar * 3
            low, mid, high = triad(name)
            if low > 57:
                low, mid, high = low - 12, mid - 12, high - 12
            s.note(bass, low - 12, at, 2.6, 0.34, 0, 0.15)
            shape = [low, high, mid + 12, high + 12, mid + 12, high] if bar % 2 == 0 else [low, high, low + 12, mid + 12, high, mid + 12]
            for i, n in enumerate(shape):
                s.note(pluck, n, at + i * 0.5, 0.6, 0.34 if i == 0 else 0.24, -0.35 + i * 0.05, 0.4)
            if bar % 2 == 0:
                for n in (low, mid, high):
                    s.note(pad, n, at, 5.8, 0.075, 0.2, 0.6)
        if section == 1 or section == 3:
            s.line(flute, tune_a if section == 1 else tune_a2, section * 24, 0.2, 0.25, 0.5)
        elif section == 2:
            s.line(flute, tune_b, section * 24, 0.2, 0.25, 0.5)
        elif section == 4:
            s.line(celesta, tune_b, section * 24, 0.23, 0.35, 0.6)
        elif section == 5:
            s.line(celesta, tune_a, section * 24, 0.2, 0.4, 0.6)
    return s.finish(2.6, -21)


def climb():
    """The lower tower: careful feet, a lute and a small drum in A minor."""
    chords = "Am F C G Am F Dm E".split()
    s = Song(88, 32 * 4, 102)
    tune = "E5:3 D5:1 C5:2 A4:2 G4:3 C5:1 B4:4 C5:3 D5:1 E5:2 C5:2 F5:3 D5:1 E5:4"
    answer = "A5:2 G5:1 E5:1 F5:3 -:1 E5:2 D5:1 C5:1 D5:3 -:1 C5:2 D5:1 E5:1 A4:3 -:1 F5:1 E5:1 D5:1 A4:1 G#4:4"
    for section in range(4):
        for bar, name in enumerate(chords):
            at = section * 32 + bar * 4
            low, mid, high = triad(name)
            if low > 57:
                low, mid, high = low - 12, mid - 12, high - 12
            for i, n in enumerate([low, high, low + 12, mid + 12, high, low + 12, mid + 12, high]):
                s.note(pluck, n, at + i * 0.5, 0.5, 0.32 if i in (0, 5) else 0.21, 0.3 - i * 0.05, 0.35)
            s.note(bass, low - 12, at, 1.4, 0.4, 0, 0.15)
            s.note(bass, low - 12 if bar % 2 else high - 12, at + 2.5, 1.2, 0.3, 0, 0.15)
            for n in (low, mid, high):
                s.note(pad, n, at, 3.7, 0.06, -0.2, 0.6)
            if section > 0:
                s.hit("frame", at, 0.34)
                s.hit("frame", at + 2.5, 0.22, 0.1)
                s.hit("rim", at + 1, 0.09, 0.35)
                s.hit("rim", at + 3, 0.11, 0.35)
            if section == 3:
                for i in range(8):
                    s.hit("shaker", at + i * 0.5, 0.12 if i % 2 else 0.07, -0.4)
        if section == 1:
            s.line(celesta, tune, 32, 0.24, -0.3, 0.6)
        elif section == 2:
            s.line(flute, answer, 64, 0.16, 0.2, 0.55)
        elif section == 3:
            s.line(flute, tune, 96, 0.14, 0.2, 0.55)
            s.line(celesta, answer, 96, 0.09, -0.35, 0.6)
    return s.finish(2.6, -21)


def summit():
    """The upper tower: colder, faster, a choir somewhere above, in D minor."""
    chords = "Dm Eb Dm C Bb Gm A A".split()
    s = Song(100, 32 * 4, 103)
    tune = "D5:3 F5:1 Eb5:3 D5:1 A4:4 G4:3 C5:1 D5:3 Bb4:1 Bb4:2 G4:2 A4:4 C#5:4"
    for section in range(4):
        for bar, name in enumerate(chords):
            at = section * 32 + bar * 4
            low, mid, high = triad(name)
            if low > 57:
                low, mid, high = low - 12, mid - 12, high - 12
            for i in range(8):
                n = [low, low, high, low, low + 12, low, high, mid][i]
                s.note(strings, n - 12 if i % 4 == 0 else n, at + i * 0.5, 0.45, 0.3 if i in (0, 3, 6) else 0.17, -0.25, 0.25)
            s.note(bass, low - 12, at, 3.4, 0.34, 0, 0.15)
            for n in (low, mid, high):
                s.note(pad, n + 12, at, 3.7, 0.035, 0.3, 0.7)
            if section > 0:
                s.hit("low", at, 0.42, 0, 0.35)
                s.hit("frame", at + 1.5, 0.26, 0.2)
                s.hit("low", at + 2.5, 0.28, 0, 0.35)
                s.hit("frame", at + 3.5, 0.2, 0.2)
            if section >= 2:
                for i in range(8):
                    s.hit("shaker", at + i * 0.5, 0.13 if i % 2 else 0.07, 0.4)
        if section == 1 or section == 3:
            s.line(choir, tune, section * 32, 0.2, 0.05, 0.7)
        if section == 2:
            s.line(celesta, tune, 64, 0.2, 0.35, 0.6)
    return s.finish(3.0, -20.5)


def boss():
    """A warden stands up: low strings, big drums and horns in C minor."""
    s = Song(138, 40 * 4, 104)
    riff = [0, 0, 3, 0, 5, 0, 6, 5]
    roots = "C3 C3 G#2 A#2 C3 C3 F3 G3".split()
    horns = "C4:3 D#4:1 G4:4 G#4:3 G4:1 F4:4 D#4:3 F4:1 G4:2 C4:2 F4:2 D4:2 D4:4"
    high = "G4:2 C5:2 D#5:4 D5:2 C5:2 A#4:4 G4:2 C5:2 F5:2 D#5:2 D5:4 B4:4"
    for section in range(5):
        for bar in range(8):
            at = section * 32 + bar * 4
            root = midi(roots[bar])
            for i in range(8):
                shift = riff[i] if bar % 2 == 0 or i < 5 else riff[i] - 1
                s.note(strings, root + (shift if bar < 6 else [0, 7][i % 2]) - 12, at + i * 0.5, 0.42, 0.34 if i % 3 == 0 else 0.22, -0.2, 0.2)
                s.note(strings, root + (shift if bar < 6 else [0, 7][i % 2]), at + i * 0.5, 0.42, 0.14, 0.25, 0.25)
            s.note(bass, root - 12, at, 3.6, 0.36, 0, 0.1)
            quiet = section == 3 and bar < 6
            if not quiet:
                for beat, level in ((0, 0.5), (1.5, 0.34), (2, 0.42), (3.5, 0.3)):
                    s.hit("low", at + beat, level, 0, 0.3)
                for beat in (1, 3):
                    s.hit("frame", at + beat, 0.36, 0.25)
                for i in range(8):
                    s.hit("shaker", at + i * 0.5, 0.13 if i % 2 else 0.08, -0.4)
            else:
                s.hit("low", at, 0.45, 0, 0.45)
            if bar == 7:
                for i in range(6):
                    s.hit("frame", at + 2.5 + i * 0.25, 0.16 + i * 0.05, 0.1 * i - 0.3)
        s.hit("crash", section * 32, 0.3 if section else 0.22, 0.2, 0.4)
        if section in (1, 4):
            s.line(brass, horns, section * 32, 0.26, -0.1, 0.45)
        if section in (2, 4):
            s.line(choir, high, section * 32, 0.2, 0.15, 0.6)
        if section == 3:
            s.line(choir, high, 96, 0.17, 0.0, 0.8)
    return s.finish(2.2, -18.5)


def raid():
    """The Hollow Crown's halls: an organ, a choir and one slow drum in E minor."""
    chords = "Em C Am B Em G F B".split()
    s = Song(66, 24 * 4, 105)
    tune = "B4:3 G4:1 E5:4 C5:3 E5:1 D#5:4 E5:3 F#5:1 D5:4 C5:2 A4:2 B4:4"
    for section in range(3):
        for bar, name in enumerate(chords):
            at = section * 32 + bar * 4
            low, mid, high = triad(name)
            if low > 57:
                low, mid, high = low - 12, mid - 12, high - 12
            for n in (low, mid, high):
                s.note(organ, n, at, 3.8, 0.1, -0.1, 0.6)
            s.note(organ, low - 12, at, 3.9, 0.2, 0, 0.5)
            s.hit("low", at, 0.5, 0, 0.6)
            s.hit("low", at + 0.5, 0.26, 0, 0.6)
            if section > 0:
                s.hit("low", at + 2.5, 0.26, 0, 0.6)
                for i in range(4):
                    s.note(pluck, [low, high, low + 12, mid + 12][i], at + i, 0.8, 0.16, 0.35, 0.5)
            if section == 2:
                for n in (low, mid):
                    s.note(choir, n + 12, at, 3.8, 0.06, 0.3, 0.8)
        if section == 1:
            s.line(choir, tune, 32, 0.22, 0.05, 0.8)
        elif section == 2:
            s.line(flute, tune, 64, 0.12, 0.25, 0.7)
            s.line(choir, tune, 64, 0.17, -0.1, 0.8)
    return s.finish(3.6, -20)


MUSIC = {"hearth": hearth, "climb": climb, "summit": summit, "boss": boss, "raid": raid}


# Files --------------------------------------------------------------------------------


def write(name, wave, quality):
    wave = np.atleast_2d(wave)
    path = OUT / f"{name}.ogg"
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", str(len(wave)), "-i", "-"]
        + ["-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", "-c:a", "libvorbis", "-q:a", str(quality), str(path)],
        input=wave.T.astype("<f4").tobytes(),
        check=True,
    )
    print(f"{path.name}: {wave.shape[1] / RATE:.1f} s, {path.stat().st_size // 1024} KB")


def write_sheet(regions, lengths):
    lines = [
        "--!strict",
        "-- Made by tools/sounds.py: where each effect is in the sheet",
        "-- (assets/audio/effects.ogg), as its start and length in seconds, and how",
        "-- long each piece of music is. Names ending in a number are takes of one",
        "-- sound. Do not edit by hand.",
        "",
        "local SoundSheet = {}",
        "",
        "SoundSheet.REGIONS = {",
    ]
    lines += [f"\t{name} = {{ {at:.4f}, {length:.4f} }}," for name, at, length in regions]
    lines += ["} :: { [string]: { number } }", "", "SoundSheet.MUSIC = {"]
    lines += [f"\t{name} = {length:.3f}," for name, length in lengths.items()]
    lines += ["} :: { [string]: number }", "", "return SoundSheet", ""]
    (HERE / "src" / "shared" / "SoundSheet.luau").write_text("\n".join(lines))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    only = sys.argv[1:]
    wave, regions = sheet()
    lengths = {}
    if not only or "effects" in only:
        write("effects", wave, 6)
    for name, piece in MUSIC.items():
        if only and name not in only:
            continue
        loop = piece()
        lengths[name] = loop.shape[1] / RATE
        write(name, loop, 4)
    if not only:
        write_sheet(regions, lengths)


if __name__ == "__main__":
    main()
