"""Synthesises the fun sounds that are not recordings. Called by tools/make_media.sh.

Usage: python tools/make_sfx.py <out-folder>
Writes <id>.wav (44.1 kHz, mono, 16 bit, peak about -2 dBFS) for:
whoosh, pop, tada, sparkle, bell, kiss, boing. Needs numpy. Fixed seed: the same sound every run.
"""
from __future__ import annotations

import sys
import wave
from pathlib import Path

import numpy as np

SR = 44100
PEAK = 10 ** (-2.0 / 20)
rng = np.random.default_rng(7)


def t_axis(seconds: float) -> np.ndarray:
    return np.arange(int(SR * seconds)) / SR


def fade_out(x: np.ndarray, seconds: float) -> np.ndarray:
    n = min(len(x), int(SR * seconds))
    y = x.copy()
    y[-n:] *= np.linspace(1.0, 0.0, n) ** 2
    return y


def fade_in(x: np.ndarray, seconds: float) -> np.ndarray:
    n = min(len(x), int(SR * seconds))
    y = x.copy()
    y[:n] *= np.linspace(0.0, 1.0, n)
    return y


def sweep_phase(freq: np.ndarray) -> np.ndarray:
    return 2 * np.pi * np.cumsum(freq) / SR


def bandpass_sweep(noise: np.ndarray, centre: np.ndarray, q: float) -> np.ndarray:
    """State-variable band-pass whose centre frequency moves sample by sample."""
    low = band = 0.0
    out = np.empty_like(noise)
    f = 2 * np.sin(np.pi * np.minimum(centre, SR / 6.5) / SR)
    damp = 1.0 / q
    for i in range(len(noise)):
        low += f[i] * band
        high = noise[i] - low - damp * band
        band += f[i] * high
        out[i] = band
    return out


def echo(x: np.ndarray, delays: list[tuple[float, float]], tail: float) -> np.ndarray:
    y = np.concatenate([x, np.zeros(int(SR * tail))])
    base = y.copy()
    for seconds, gain in delays:
        n = int(SR * seconds)
        y[n:] += gain * base[:-n]
    return y


def whoosh() -> np.ndarray:
    t = t_axis(0.7)
    u = t / t[-1]
    centre = 350 + 3600 * np.sin(np.pi * u) ** 2
    body = bandpass_sweep(rng.standard_normal(len(t)), centre, q=1.6)
    env = np.sin(np.pi * u) ** 2.2
    return fade_out(body * env, 0.12)


def pop() -> np.ndarray:
    t = t_axis(0.2)
    freq = 380 * (1250 / 380) ** np.minimum(t / 0.035, 1.0)
    tone = np.sin(sweep_phase(freq)) * np.exp(-t / 0.028)
    click = rng.standard_normal(len(t)) * np.exp(-t / 0.002) * 0.25
    return fade_out(tone + click, 0.05)


def brass(freq: float, seconds: float, attack: float = 0.02) -> np.ndarray:
    t = t_axis(seconds)
    vib = 1 + 0.004 * np.sin(2 * np.pi * 5.5 * t) * np.minimum(t / 0.25, 1.0)
    phase = sweep_phase(freq * vib)
    x = sum(np.sin(k * phase) / k ** 1.15 for k in range(1, 9) if k * freq < 9000)
    env = np.minimum(t / attack, 1.0) * (0.75 + 0.25 * np.exp(-t / 0.12))
    return x * env


def tada() -> np.ndarray:
    c4 = 261.63
    ta = sum(brass(c4 * r, 0.16) for r in (1.498, 2.0, 2.52))          # G4 C5 E5
    daa = sum(brass(c4 * r, 1.25) for r in (2.0, 2.52, 2.997, 4.0))    # C5 E5 G5 C6
    ta = fade_out(ta, 0.04)
    daa = fade_out(daa, 0.55)
    gap = np.zeros(int(SR * 0.035))
    x = np.concatenate([ta * 0.75, gap, daa])
    t = np.arange(len(daa)) / SR
    shimmer = sum(np.sin(2 * np.pi * f * t) * np.exp(-t / 0.35) for f in (2093.0, 3136.0, 4186.0)) * 0.18
    x[len(ta) + len(gap):] += shimmer
    return fade_out(echo(x, [(0.071, 0.22), (0.113, 0.16), (0.187, 0.10)], 0.25), 0.3)


def sparkle() -> np.ndarray:
    total = 1.7
    x = np.zeros(int(SR * total))
    scale = [1568.0, 1760.0, 2093.0, 2349.3, 2637.0, 3136.0, 3520.0, 4186.0, 4698.6, 5274.0]
    onset = 0.0
    for i in range(14):
        f = scale[min(len(scale) - 1, i * 2 // 3 + int(rng.integers(0, 3)))]
        n0 = int(SR * onset)
        t = np.arange(len(x) - n0) / SR
        note = (np.sin(2 * np.pi * f * t) + 0.35 * np.sin(2 * np.pi * 2.76 * f * t) * np.exp(-t / 0.05))
        x[n0:] += note * np.exp(-t / 0.22) * np.minimum(t / 0.002, 1.0) * (0.6 + 0.4 * rng.random())
        onset += 0.05 + 0.035 * rng.random()
    return fade_out(x, 0.35)


def bell() -> np.ndarray:
    """A hanging temple bell: inharmonic partials, the low ones ring longest, slow beating."""
    t = t_axis(4.6)
    f0 = 523.25
    partials = [  # ratio, level, decay seconds
        (0.5, 0.55, 3.2), (1.0, 1.0, 2.6), (1.183, 0.7, 2.0), (1.506, 0.5, 1.5), (2.0, 0.65, 1.3),
        (2.514, 0.4, 0.9), (2.662, 0.3, 0.8), (3.011, 0.3, 0.6), (4.166, 0.22, 0.4), (5.433, 0.15, 0.28),
    ]
    x = np.zeros(len(t))
    for ratio, level, decay in partials:
        f = f0 * ratio
        x += level * np.exp(-t / decay) * (np.sin(2 * np.pi * f * t) + 0.6 * np.sin(2 * np.pi * (f + 0.9) * t + 1.0))
    strike = rng.standard_normal(len(t)) * np.exp(-t / 0.004) * 0.6
    x = (x + strike) * np.minimum(t / 0.0015, 1.0)
    return fade_out(x, 1.2)


def kiss() -> np.ndarray:
    """A 'mwah': a quick rising lip squeak, then a small smack."""
    t = t_axis(0.16)
    u = t / t[-1]
    freq = 900 * (3400 / 900) ** (u ** 1.4)
    phase = sweep_phase(freq)
    squeak = (np.sin(phase) + 0.4 * np.sin(2 * phase)) * np.sin(np.pi * u) ** 0.8
    squeak *= 1 + 0.5 * np.sin(2 * np.pi * 70 * t)
    hiss = bandpass_sweep(rng.standard_normal(len(t)), freq * 1.5, q=4.0) * np.sin(np.pi * u) * 0.25
    t2 = t_axis(0.16)
    smack_freq = 500 * (1500 / 500) ** np.minimum(t2 / 0.03, 1.0)
    smack = np.sin(sweep_phase(smack_freq)) * np.exp(-t2 / 0.03)
    smack += rng.standard_normal(len(t2)) * np.exp(-t2 / 0.003) * 0.4
    x = np.concatenate([fade_in(squeak + hiss, 0.01), np.zeros(int(SR * 0.012)), smack * 1.1])
    return fade_out(x, 0.06)


def boing() -> np.ndarray:
    """A cartoon spring: a note that wobbles hard and settles while it climbs."""
    t = t_axis(0.95)
    wobble = np.exp(-t / 0.28) * np.sin(2 * np.pi * 21 * t)
    freq = (170 + 130 * (1 - np.exp(-t / 0.3))) * (1 + 0.38 * wobble)
    phase = sweep_phase(freq)
    x = np.sin(phase) + 0.5 * np.sin(2 * phase) + 0.3 * np.sin(3 * phase) + 0.15 * np.sin(5 * phase)
    twang = rng.standard_normal(len(t)) * np.exp(-t / 0.003) * 0.5
    x = (x + twang) * np.exp(-t / 0.33) * np.minimum(t / 0.002, 1.0)
    return fade_out(x, 0.2)


def save(path: Path, x: np.ndarray) -> None:
    x = x - np.mean(x)
    x = x / np.max(np.abs(x)) * PEAK
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for name, make in (("whoosh", whoosh), ("pop", pop), ("tada", tada), ("sparkle", sparkle),
                       ("bell", bell), ("kiss", kiss), ("boing", boing)):
        save(out / f"{name}.wav", make())


if __name__ == "__main__":
    main()
