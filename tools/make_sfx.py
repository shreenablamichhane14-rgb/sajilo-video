"""Synthesises the fun sounds that are not recordings. Called by tools/make_media.sh.

Usage: python tools/make_sfx.py <out-folder> [id ...]
Writes <id>.wav (44.1 kHz, mono, 16 bit, peak about -2 dBFS) for:
whoosh, pop, tada, sparkle, bell, kiss, boing, and since 1.6 also
ding, harp, rimshot, sadhorn, fanfare, heartbeat, ticktock, slideup, slidedown, levelup.
With ids after the folder only those files are written. Needs numpy. Fixed seeds: the same sound every
run. Prints one line of facts for each file it writes, read back from the file.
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


# ---------- the ten sounds added in 1.6 ----------
# Each is built from plain parts: sine waves with overtones and envelopes, and filtered noise. Their
# noise has seeds of its own, so adding or changing one of them never changes another sound. All of
# them start and end at exactly zero (settle), so there is no click at either end, and all of them
# begin with one AAC frame of silence (lead_in).

LEAD = 1024   # samples of silence in front of each of the ten: one AAC frame, 23 ms


def seeded_noise(n: int, seed: int) -> np.ndarray:
    return np.random.default_rng(seed).standard_normal(n)


def band_noise(n: int, seed: int, low: float, high: float, sharp: int = 2) -> np.ndarray:
    """Noise kept between two frequencies, at level 1 (RMS). The edges are soft: they fall by 6 dB an
    octave for each step of `sharp`."""
    spectrum = np.fft.rfft(seeded_noise(n, seed))
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 1e-6)
    x = np.fft.irfft(spectrum / np.sqrt((1 + (low / f) ** (2 * sharp)) * (1 + (f / high) ** (2 * sharp))), n)
    return x / np.sqrt(np.mean(x ** 2))


def settle(x: np.ndarray, attack: float, release: float) -> np.ndarray:
    """A very short fade in and a fade out that leave both ends at exactly zero and the sound without
    any constant offset. save() then moves neither end: no click at the start and none at the end."""
    w = np.ones(len(x))
    a = max(2, int(SR * attack))
    w[:a] = np.arange(a) / a
    r = max(2, int(SR * release))
    w[-r:] *= np.linspace(1.0, 0.0, r) ** 2
    return (x - np.sum(x * w) / np.sum(w)) * w


def place(x: np.ndarray, piece: np.ndarray, seconds: float, level: float = 1.0) -> None:
    """Adds `piece` to `x` from `seconds` on. What does not fit any more is left out."""
    n0 = int(round(SR * seconds))
    n = min(len(piece), len(x) - n0)
    if n > 0:
        x[n0:n0 + n] += level * piece[:n]


def lead_in(x: np.ndarray) -> np.ndarray:
    """Puts LEAD samples of silence in front of a finished sound. The AAC encoder of ffmpeg codes the
    first frame of a file badly: with a sound that starts at the first sample, what the coding changed
    in its first 40 ms lay only 12 to 30 dB under the sound (measured on these ten; in the first beat
    of the heart single samples were off by half of full scale). With one silent frame in front it
    lies 26 to 57 dB under it."""
    return np.concatenate([np.zeros(LEAD), x])


def ding() -> np.ndarray:
    """The bright bell of a right answer: one clear struck note, its high partials die away first."""
    t = t_axis(1.2)
    f0 = 1318.51  # E6
    partials = [  # ratio, level, decay seconds (2.756 and 5.404: the overtones of a struck metal bar)
        (1.0, 1.0, 0.38), (2.0, 0.35, 0.20), (2.756, 0.45, 0.06), (4.0, 0.10, 0.09), (5.404, 0.20, 0.02),
    ]
    x = np.zeros(len(t))
    for ratio, level, decay in partials:
        x += level * np.exp(-t / decay) * np.sin(2 * np.pi * f0 * ratio * t)
    x += 0.25 * np.exp(-t / 0.38) * np.sin(2 * np.pi * (f0 + 1.3) * t)   # a slow beat, as a real bell has
    return lead_in(settle(x, 0.001, 0.3))


def pluck(freq: float, seconds: float) -> np.ndarray:
    """One harp string, plucked well away from its end: a warm note whose overtones die away first."""
    t = t_axis(seconds)
    ring = 1.3 * (261.63 / freq) ** 0.45      # seconds; the low strings ring longer
    x = np.zeros(len(t))
    k = 1
    while k * freq < 6500 and k <= 10:
        level = np.sin(k * np.pi * 0.38) / k ** 1.3
        x += level * np.exp(-t * (1 + 0.5 * (k - 1)) / ring) * np.sin(2 * np.pi * k * freq * t)
        k += 1
    return x * np.minimum(t / 0.003, 1.0)


def harp() -> np.ndarray:
    """A rising magic glissando: sixteen strings of a five-note scale over three octaves, left ringing."""
    total = 2.2
    x = np.zeros(int(SR * total))
    c4 = 261.63
    strings = [c4 * 2 ** (octave + step / 12) for octave in range(3) for step in (0, 2, 4, 7, 9)] + [c4 * 8]
    for i, freq in enumerate(strings):
        place(x, pluck(freq, total), 0.055 * i, 0.55 + 0.45 * i / (len(strings) - 1))
    return lead_in(settle(x, 0.002, 0.6))


def drum(freq: float, ring: float, wires: float, seed: int) -> np.ndarray:
    """One drum hit: a skin whose notes drop as it is struck, the stick, and the wires of a snare. The
    upper notes of the skin and the stick are what the small speaker of a phone can play."""
    t = t_axis(ring * 5)
    phase = sweep_phase(freq * (1 + 0.6 * np.exp(-t / 0.015)))
    skin_notes = (  # ratio to the lowest note of a round skin, level, how many times faster it dies away
        (1.0, 0.8, 1.0), (1.59, 0.6, 1.4), (2.14, 0.5, 1.9), (2.65, 0.4, 2.5), (3.16, 0.3, 3.2),
    )
    skin = np.zeros(len(t))
    for ratio, level, speed in skin_notes:
        skin += level * np.sin(ratio * phase) * np.exp(-t * speed / ring)
    stick = band_noise(len(t), seed, 600, 5000) * np.exp(-t / 0.01) * 0.5
    rattle = band_noise(len(t), seed + 1, 1500, 7000) * np.exp(-t / 0.08) * wires
    return fade_out((skin + stick + rattle) * np.minimum(t / 0.001, 1.0), ring)


def cymbal(seconds: float, seed: int) -> np.ndarray:
    """A crash cymbal: bright noise that starts with a splash and thins out as it rings. Little of it
    lies above 8 kHz, so it does not hiss."""
    t = t_axis(seconds)
    splash = band_noise(len(t), seed, 700, 7500, 4) * np.exp(-t / 0.09) * 0.8
    ring = band_noise(len(t), seed + 1, 3200, 8000, 4) * np.exp(-t / 0.38)
    return (splash + ring) * np.minimum(t / 0.002, 1.0)


def rimshot() -> np.ndarray:
    """Ba-dum-tss, the drummer's answer to a joke: a snare, a low tom, then a cymbal over the bass drum."""
    total = 1.8
    x = np.zeros(int(SR * total))
    place(x, drum(200.0, 0.09, 0.45, 31), 0.0, 0.9)
    place(x, drum(140.0, 0.14, 0.15, 33), 0.17, 1.0)
    place(x, drum(70.0, 0.16, 0.0, 35), 0.48, 0.5)
    place(x, cymbal(total - 0.48, 37), 0.48, 0.6)
    return lead_in(settle(x, 0.001, 0.5))


def wah(freq: float, seconds: float, fall: float, wobble: float, close: float) -> np.ndarray:
    """One "wah" of a trombone with a plunger mute. The mute works as a mouth does when it says "wah":
    two resonances that start low ("oo") and move up fast ("ah") as it opens. It closes again by the
    share `close` while the note sags by `fall` semitones. The overtones peak together, as the pulses
    of a player's lips do."""
    t = t_axis(seconds)
    u = t / t[-1]
    f = freq * 2 ** (-fall / 12 * u ** 2) * (1 + wobble * np.sin(2 * np.pi * 5.0 * t) * u)
    phase = sweep_phase(f)
    opening = np.minimum(t / 0.1, 1.0) ** 0.8 * (1 - close * u ** 2)
    first = 320 + 480 * opening
    second = 650 + 600 * opening
    x = np.zeros(len(t))
    k = 1
    while k * freq < 6000:
        r1 = k * f / first
        r2 = k * f / second
        mouth = 1 / np.sqrt(((1 - r1 ** 2) ** 2 + (r1 / 5.0) ** 2) * ((1 - r2 ** 2) ** 2 + (r2 / 7.0) ** 2))
        x += np.cos(k * phase) / k * (mouth + 0.05)      # 0.05: a little of the horn's own buzz stays
        k += 1
    return x * (0.35 + 0.65 * opening) * np.minimum(t / 0.03, 1.0) * np.minimum((t[-1] - t) / 0.08, 1.0)


def sadhorn() -> np.ndarray:
    """The falling "wah wah wah waaah" of a muted trombone: three short notes and a long sagging one."""
    x = np.zeros(int(SR * 2.6))
    place(x, wah(293.66, 0.36, 0.4, 0.0, 0.4), 0.00)      # D4
    place(x, wah(277.18, 0.36, 0.4, 0.0, 0.4), 0.42)      # C sharp 4
    place(x, wah(261.63, 0.36, 0.4, 0.0, 0.4), 0.84)      # C4
    place(x, wah(246.94, 1.30, 2.0, 0.012, 0.8), 1.26)    # B3, long
    return lead_in(settle(x, 0.002, 0.05))


def trumpet(freq: float, seconds: float) -> np.ndarray:
    """One tongued trumpet note: bright, and brighter the louder it is."""
    t = t_axis(seconds)
    vib = 1 + 0.005 * np.sin(2 * np.pi * 5.5 * t) * np.clip((t - 0.2) / 0.2, 0.0, 1.0)
    phase = sweep_phase(freq * vib * (1 - 0.012 * np.exp(-t / 0.012)))
    env = np.minimum(t / 0.018, 1.0) * (0.8 + 0.2 * np.exp(-t / 0.08)) * np.minimum((t[-1] - t) / 0.035, 1.0)
    x = np.zeros(len(t))
    k = 1
    while k * freq < 8000:
        x += np.sin(k * phase) / (1 + (k * freq / 1500) ** 3) * env ** (1 + 0.3 * (k - 1))
        k += 1
    return x


def fanfare() -> np.ndarray:
    """A short bright trumpet call, written for this app: three quick notes, then up the chord to a
    long held one. Two trumpets, a third joins for the last chord."""
    c4 = 261.63
    step = 0.105
    calls = [  # start in steps, seconds, level, semitones above C4 for the first and the second trumpet
        (0, 0.085, 0.8, 7, 4), (1, 0.085, 0.8, 7, 4), (2, 0.085, 0.8, 7, 4),     # G4 over E4, three times
        (3, 0.30, 0.9, 12, 7),                                                    # C5 over G4
        (6, 0.10, 0.9, 16, 12),                                                   # E5 over C5
        (7, 0.95, 1.0, 19, 16),                                                   # G5 over E5, held
    ]
    x = np.zeros(int(SR * 1.7))
    for start, seconds, level, first, second in calls:
        place(x, trumpet(c4 * 2 ** (first / 12), seconds), start * step, level)
        place(x, trumpet(c4 * 2 ** (second / 12), seconds), start * step, level * 0.6)
    place(x, trumpet(c4 * 2, 0.95), 7 * step, 0.5)                                # C5 fills the last chord
    return lead_in(settle(echo(x, [(0.083, 0.18), (0.131, 0.12), (0.197, 0.08)], 0.3), 0.002, 0.3))


def thump(parts: list[tuple[float, float, float]]) -> np.ndarray:
    """One heart sound: a soft low knock, every part of it a little high at first and dropping as it
    lands. The parts above 250 Hz are what the small speaker of a phone can play."""
    t = t_axis(0.34)
    drop = sweep_phase(1 + 0.5 * np.exp(-t / 0.02))
    x = np.zeros(len(t))
    for freq, level, decay in parts:
        x += level * np.exp(-t / decay) * np.sin(freq * drop)
    return fade_out(x * np.minimum(t / 0.008, 1.0), 0.1)


def heartbeat() -> np.ndarray:
    """Two soft low thumps, twice: lub-dub, lub-dub. One beat a second and, with its silence in front,
    exactly 2 seconds long, so copies placed 2 seconds apart are a steady heart."""
    x = np.zeros(int(SR * 2.0) - LEAD)
    lub = thump([(62.0, 0.7, 0.07), (140.0, 1.0, 0.055), (235.0, 1.0, 0.045), (340.0, 0.9, 0.038),
                 (470.0, 0.55, 0.03), (620.0, 0.25, 0.022)])
    dub = thump([(80.0, 0.7, 0.05), (175.0, 1.0, 0.04), (290.0, 1.0, 0.034), (420.0, 0.9, 0.028),
                 (570.0, 0.55, 0.022), (740.0, 0.25, 0.016)])
    for beat in (0.0, 1.0):
        place(x, lub, beat, 1.0)
        place(x, dub, beat + 0.30, 0.8)
    return lead_in(settle(x, 0.002, 0.05))


def tick(modes: list[tuple[float, float, float]], seed: int) -> np.ndarray:
    """One tick of a clock: a tiny click that rings for a moment in the metal and in the wooden case."""
    t = t_axis(0.2)
    x = np.zeros(len(t))
    for freq, level, decay in modes:
        x += level * np.exp(-t / decay) * np.sin(2 * np.pi * freq * t)
    click = band_noise(len(t), seed, 1200, 6000) * np.exp(-t / 0.0012) * 0.6
    return fade_out((x + click) * np.minimum(t / 0.0004, 1.0), 0.03)


def ticktock() -> np.ndarray:
    """Four ticks of a clock, tick tock tick tock, two a second. With its silence in front exactly
    2 seconds long, so copies placed 2 seconds apart are a clock that keeps going."""
    x = np.zeros(int(SR * 2.0) - LEAD)
    high = tick([(2500.0, 1.0, 0.008), (4100.0, 0.4, 0.004), (1150.0, 0.6, 0.02), (430.0, 0.4, 0.04)], 51)
    low = tick([(1850.0, 1.0, 0.011), (3050.0, 0.35, 0.005), (840.0, 0.65, 0.025), (330.0, 0.45, 0.045)], 53)
    for i in range(4):
        place(x, high if i % 2 == 0 else low, 0.5 * i, 1.0 if i % 2 == 0 else 0.9)
    return lead_in(settle(x, 0.0005, 0.05))


def slide_whistle(start: float, end: float, seconds: float, loud: tuple[float, float], seed: int) -> np.ndarray:
    """A slide whistle: an almost pure note with a little breath in it that slides from one pitch to
    another, slowly at first and then faster, while its loudness goes from loud[0] to loud[1]. A steady
    pure note at full level would be far louder than the other sounds, hence the swell."""
    t = t_axis(seconds)
    u = t / t[-1]
    freq = start * (end / start) ** (u ** 1.4) * (1 + 0.007 * np.sin(2 * np.pi * 6.5 * t))
    phase = sweep_phase(freq)
    tone = np.cos(phase) + 0.3 * np.cos(2 * phase) + 0.12 * np.cos(3 * phase)
    breath = bandpass_sweep(seeded_noise(len(t), seed), freq, q=5.0)
    breath = breath / np.sqrt(np.mean(breath ** 2)) * 0.05 * (1 + 3 * np.exp(-t / 0.02))
    return (tone + breath) * loud[0] * (loud[1] / loud[0]) ** u * np.minimum(t / 0.03, 1.0)


def slideup() -> np.ndarray:
    """A slide whistle going up almost two octaves and getting louder."""
    return lead_in(settle(slide_whistle(520.0, 1900.0, 0.85, (0.2, 1.0), 61), 0.002, 0.07))


def slidedown() -> np.ndarray:
    """A slide whistle going down two octaves and dying away."""
    return lead_in(settle(slide_whistle(1800.0, 450.0, 1.1, (1.0, 0.18), 63), 0.002, 0.12))


def chip(freq: float, seconds: float, ring: float) -> np.ndarray:
    """One note of an old video game, softened: a square wave without its harsh top."""
    t = t_axis(seconds)
    x = np.zeros(len(t))
    k = 1
    while k * freq < 6000:
        x += np.sin(2 * np.pi * k * freq * t) / k ** 1.5
        k += 2
    return fade_out(x * np.minimum(t / 0.004, 1.0) * np.exp(-t / ring), 0.012)


def levelup() -> np.ndarray:
    """The "well done" of a video game: a quick run up a major chord that lands on the whole chord."""
    total = 1.3
    x = np.zeros(int(SR * total))
    c5 = 523.25
    for i, semitones in enumerate((0, 4, 7, 12, 16, 19)):                    # C5 E5 G5 C6 E6 G6
        place(x, chip(c5 * 2 ** (semitones / 12), 0.085, 0.12), 0.075 * i, 0.8)
    for semitones, level in ((12, 0.35), (16, 0.4), (19, 0.45), (24, 0.5)):  # C6 E6 G6 C7 together
        place(x, chip(c5 * 2 ** (semitones / 12), total - 0.45, 0.33), 0.45, level)
    return lead_in(settle(echo(x, [(0.09, 0.22), (0.18, 0.10)], 0.2), 0.002, 0.3))


def save(path: Path, x: np.ndarray) -> None:
    x = x - np.mean(x)
    x = x / np.max(np.abs(x)) * PEAK
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def facts(path: Path) -> str:
    """One line about a written file, read back from it: length, level, both ends, where the energy is."""
    with wave.open(str(path), "rb") as w:
        x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(float)
    power = np.abs(np.fft.rfft(x)) ** 2
    f = np.fft.rfftfreq(len(x), 1 / SR)
    edges = (0, 250, 1000, 4000, 8000, SR)
    share = [100 * power[(f >= low) & (f < high)].sum() / power.sum() for low, high in zip(edges, edges[1:])]
    bands = "  ".join(f"{name} {part:3.0f}%" for name, part in
                      zip(("under 250 Hz", "to 1 kHz", "to 4 kHz", "to 8 kHz", "above"), share))
    return (f"{path.stem:10s} {len(x) / SR:5.2f} s  peak {20 * np.log10(np.max(np.abs(x)) / 32767):5.1f} dBFS  "
            f"rms {10 * np.log10(np.mean((x / 32767) ** 2)):5.1f} dBFS  first {int(x[0])} last {int(x[-1])}  "
            f"energy: {bands}")


SOUNDS = (
    ("whoosh", whoosh), ("pop", pop), ("tada", tada), ("sparkle", sparkle), ("bell", bell), ("kiss", kiss),
    ("boing", boing),
    ("ding", ding), ("harp", harp), ("rimshot", rimshot), ("sadhorn", sadhorn), ("fanfare", fanfare),
    ("heartbeat", heartbeat), ("ticktock", ticktock), ("slideup", slideup), ("slidedown", slidedown),
    ("levelup", levelup),
)


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    out = Path(sys.argv[1])
    wanted = sys.argv[2:]
    unknown = [name for name in wanted if name not in dict(SOUNDS)]
    if unknown:
        raise SystemExit("No such sound: " + ", ".join(unknown))
    out.mkdir(parents=True, exist_ok=True)
    for name, make in SOUNDS:
        x = make()   # every sound is made, in this order: the first seven take their noise from one source
        if wanted and name not in wanted:
            continue
        save(out / f"{name}.wav", x)
        print(facts(out / f"{name}.wav"))


if __name__ == "__main__":
    main()
