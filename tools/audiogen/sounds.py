"""Builds the game's sounds from a preset (19 §4):

  python -m tools.audiogen.sounds --preset <audio.json> --sources <dir> --out <dir> [--only <id>,...]

Writes <out>/<id>_<n>.wav, mono, 16 bit. A preset has "rate" and "sounds"; a
sound has "level_db" and either

- "takes": one-shots. Each take is a list of layers that sound together, or
  one layer. "with": layers added to every take. "speeds": every take once
  per speed. "max_s": cut and faded there; or
- "loop_s": a seamless bed of its "layers".

A layer is one of
- {"file", "from", "to"}: a piece of a recording; a one-shot starts where
  the sound does,
- {"noise": [low_hz, high_hz]}: steady noise, for loops,
- {"grains": [low_hz, high_hz], "per_s", "len_s": [a, b]}: many short bursts
  at random moments: drops, crackle, leaves,
- {"chirps": hz, "pulses", "pulse_s", "every_s", "voices"}: insects,
- {"thump": hz, "len_s"}: a falling low tone, the weight in a step or a blow,
- {"whoosh": [low_hz, high_hz], "len_s"}: a burst that swells and fades,
and takes "db", "at" (seconds), "speed", "high_hz" and "low_hz" (what is
below or above is taken away), "sway": [depth 0..1, slowest period in s].

The level is that of the loudest 50 ms of a one-shot and of the whole of a
loop. Every number that comes from chance is drawn from the sound's name, so
a preset always gives the same files.
"""
import argparse
import json
import os
import sys
import wave
import zlib

import numpy as np

FADE_S = 0.004
WINDOW_S = 0.05
PEAK = 0.89  # -1 dB
ONSET = 0.1  # share of the peak at which a recording is taken to begin
SEAM_S = 0.5  # recordings: length of the blend where a loop closes


def db(x):
    return 10.0 ** (x / 20.0)


def read(path, rate):
    """Mono samples of a recording at `rate`."""
    import soundfile  # only recordings need it

    x, sr = soundfile.read(path, always_2d=True)
    x = x.mean(1)
    return x if sr == rate else resampled(x, sr / rate)


def resampled(x, speed):
    """`x` played `speed` times as fast (and as much higher)."""
    if speed == 1.0 or len(x) < 2:
        return x
    if speed > 1.0:  # nothing above the new top may fold back
        x = band(x, 0.0, 0.45 / speed, 1.0)
    n = max(int(len(x) / speed), 2)
    return np.interp(np.arange(n) * speed, np.arange(len(x)), x)


def band(x, low, high, rate):
    """`x` without what lies below `low` and above `high` Hz (0: no limit)."""
    f = np.fft.rfftfreq(len(x), 1.0 / rate)
    gain = np.ones(len(f))
    if low > 0.0:
        gain *= f**2 / (f**2 + low**2)
    if high > 0.0:
        gain *= 1.0 / (1.0 + (f / high) ** 4)
    return np.fft.irfft(np.fft.rfft(x) * gain, len(x))


def noise(n, low, high, rate, rng):
    """Noise that closes on itself after `n` samples."""
    return unit(band(rng.standard_normal(n), low, high, rate))


def unit(x):
    return x / max(np.sqrt(np.mean(x**2)), 1e-9)


def sway(n, rate, depth, period_s, rng):
    """A slow, irregular swell 1-depth..1 that closes on itself."""
    t = np.arange(n) / n
    turns = max(int(round(n / rate / period_s)), 1)
    wave_sum = sum(np.sin(2 * np.pi * (k * t + rng.random())) / np.sqrt(k) for k in (turns, turns + 1, 2 * turns + 1))
    low, high = wave_sum.min(), wave_sum.max()
    return 1.0 - depth * (wave_sum - low) / max(high - low, 1e-9)


def add(out, x, at, wrap):
    """Adds `x` from sample `at`; past the end it is cut or comes round."""
    if wrap:
        np.add.at(out, (at + np.arange(len(x))) % len(out), x)
    elif at < len(out):
        x = x[: len(out) - at]
        out[at : at + len(x)] += x


def grains(n, spec, rate, rng, wrap):
    low, high = spec["grains"]
    out = np.zeros(n)
    count = int(round(spec["per_s"] * n / rate))
    for at in np.sort(rng.integers(0, n, count)):
        length = int(rng.uniform(*spec["len_s"]) * rate) + 8
        fade = np.exp(-np.linspace(0.0, 6.0, length))
        tone = rng.uniform(low, high)
        burst = band(rng.standard_normal(length) * fade, tone * 0.6, tone * 1.6, rate)
        add(out, unit(burst) * rng.random() ** 2, at, wrap)
    return out


def chirps(n, spec, rate, rng):
    out = np.zeros(n)
    pulse = int(spec["pulse_s"] * rate)
    shape = np.sin(np.linspace(0.0, np.pi, pulse)) ** 2
    for _ in range(int(spec["voices"])):
        hz = spec["chirps"] * rng.uniform(0.94, 1.06)
        loud = rng.uniform(0.3, 1.0)
        songs = max(int(round(n / rate / (spec["every_s"] * rng.uniform(0.85, 1.2)))), 1)
        start = rng.random()
        for k in range(songs):
            at = int((start + k / songs) * n + rng.normal(0.0, 0.01) * rate)
            for p in range(int(spec["pulses"])):
                t = np.arange(pulse) / rate
                add(out, loud * shape * np.sin(2 * np.pi * hz * t), at + int(p * pulse * 1.9), True)
    return out


def thump(spec, rate):
    n = int(spec["len_s"] * rate)
    t = np.arange(n) / rate
    fall = np.exp(-5.0 * t / spec["len_s"])
    turns = np.cumsum(spec["thump"] * (0.6 + 0.8 * fall)) / rate
    return np.sin(2 * np.pi * turns) * fall


def whoosh(spec, rate, rng):
    n = int(spec["len_s"] * rate)
    t = np.linspace(0.0, 1.0, n)
    rise = np.where(t < 0.55, (t / 0.55) ** 2, ((1.0 - t) / 0.45) ** 1.5)
    low, high = spec["whoosh"]
    dull = noise(n, low, (low + high) * 0.5, rate, rng)
    return (dull * (1.0 - rise) * 0.6 + noise(n, low, high, rate, rng) * rise) * rise


def piece(spec, rate, sources):
    x = read(os.path.join(sources, spec["file"]), rate)
    start = int(spec.get("from", 0.0) * rate)
    x = x[start : int(spec["to"] * rate) if "to" in spec else None].copy()
    if len(x) < 2:
        raise ValueError(f"{spec['file']}: nothing between 'from' and 'to'")
    return x


def begun(x, rate):
    """`x` from shortly before its first loud moment on."""
    loud = np.nonzero(np.abs(x) > ONSET * np.abs(x).max())[0]
    return x[max(int(loud[0]) - int(FADE_S * rate), 0) :] if len(loud) else x


def layer(spec, rate, sources, rng, n=0):
    """One layer; `n` samples that close on themselves when n > 0."""
    if "file" in spec:
        x = piece(spec, rate, sources)
        x = resampled(x, float(spec.get("speed", 1.0)))
        x = closed(x, n, int(SEAM_S * rate)) if n else begun(x, rate)
        x = unit(x) if n else x / max(np.abs(x).max(), 1e-9)
    elif "noise" in spec:
        x = noise(n, *spec["noise"], rate, rng)
    elif "grains" in spec:
        length = n or int(spec.get("over_s", 0.3) * rate)
        x = grains(length, spec, rate, rng, bool(n))
        x = unit(x) if n else x / max(np.abs(x).max(), 1e-9)
    elif "chirps" in spec:
        x = unit(chirps(n, spec, rate, rng))
    elif "thump" in spec:
        x = thump(spec, rate)
    elif "whoosh" in spec:
        x = whoosh(spec, rate, rng)
        x = x / np.abs(x).max()
    else:
        raise ValueError(f"unknown layer {sorted(spec)}")
    if "high_hz" in spec or "low_hz" in spec:
        x = band(x, float(spec.get("high_hz", 0.0)), float(spec.get("low_hz", 0.0)), rate)
    if "sway" in spec:
        x = x * sway(len(x), rate, *spec["sway"], rng)
    return x * db(float(spec.get("db", 0.0)))


def closed(x, n, seam):
    """`n` samples of `x`, repeated as needed, every joint blended."""
    seam = min(seam, len(x) // 3)
    step = len(x) - seam
    ramp = np.sin(np.linspace(0.0, np.pi / 2, seam))
    part = x.copy()
    part[:seam] *= ramp
    part[-seam:] *= ramp[::-1]
    times = max(int(round(n / step)), 1)
    out = np.zeros(times * step)
    for k in range(times):
        add(out, part, k * step, True)
    return out if len(out) == n else np.interp(np.arange(n) * len(out) / n, np.arange(len(out)), out, period=len(out))


def one_shot(layers, speed, spec, rate, sources, rng):
    parts = [(int(l.get("at", 0.0) * rate), layer(l, rate, sources, rng)) for l in layers]
    out = np.zeros(max(at + len(x) for at, x in parts))
    for at, x in parts:
        add(out, x, at, False)
    out = resampled(out, speed)
    if "max_s" in spec:
        out = out[: int(spec["max_s"] * rate)]
    fade = int(FADE_S * rate)
    tail = min(max(len(out) // 4, fade), len(out))
    out[: min(fade, len(out))] *= np.linspace(0.0, 1.0, min(fade, len(out)))
    out[-tail:] *= np.linspace(1.0, 0.0, tail) ** 2
    return out


def loudness(x, rate, whole):
    """dB of all of `x`, or of its loudest WINDOW_S."""
    if whole:
        return 10 * np.log10(np.mean(x**2) + 1e-12)
    w = min(int(WINDOW_S * rate), len(x))
    sums = np.cumsum(np.concatenate([[0.0], x**2]))
    return 10 * np.log10((sums[w:] - sums[:-w]).max() / w + 1e-12)


def levelled(x, level_db, rate, whole):
    x = x * db(level_db - loudness(x, rate, whole))
    top = np.abs(x).max()
    return np.tanh(x / PEAK) * PEAK if top > PEAK else x


def build(name, spec, rate, sources):
    """All variations of one sound, as float arrays."""
    if "loop_s" in spec:
        n = int(spec["loop_s"] * rate)
        rng = np.random.default_rng(zlib.crc32(name.encode()))
        out = sum(layer(l, rate, sources, rng, n) for l in spec["layers"])
        return [levelled(out, spec["level_db"], rate, True)]
    out = []
    for i, take in enumerate(spec["takes"]):
        layers = (take if isinstance(take, list) else [take]) + spec.get("with", [])
        for k, speed in enumerate(spec.get("speeds", [1.0])):
            rng = np.random.default_rng(zlib.crc32(f"{name}/{i}/{k}".encode()))
            x = one_shot(layers, speed, spec, rate, sources, rng)
            out.append(levelled(x, spec["level_db"], rate, False))
    return out


def write(path, x, rate):
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(rate)
        f.writeframes((np.clip(x, -1.0, 1.0) * 32767.0).round().astype("<i2").tobytes())


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    p.add_argument("--preset", required=True)
    p.add_argument("--sources", default=".")
    p.add_argument("--out", required=True)
    p.add_argument("--only", default="")
    a = p.parse_args(argv)
    with open(a.preset, encoding="utf-8") as f:
        preset = json.load(f)
    only = set(filter(None, a.only.split(",")))
    unknown = only - set(preset["sounds"])
    if unknown:
        print(f"not in the preset: {', '.join(sorted(unknown))}", file=sys.stderr)
        return 1
    os.makedirs(a.out, exist_ok=True)
    rate = int(preset["rate"])
    for name, spec in preset["sounds"].items():
        if only and name not in only:
            continue
        takes = build(name, spec, rate, a.sources)
        for i, x in enumerate(takes):
            write(os.path.join(a.out, f"{name}_{i + 1}.wav"), x, rate)
        print(f"{name}: {len(takes)} x {len(takes[0]) / rate:.2f} s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
