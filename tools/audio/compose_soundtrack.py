#!/usr/bin/env python3
"""Compose Numberworks' original soundtrack from scratch.

Every note, drum and effect is synthesized here with numpy/scipy, so the three loops
are 100% original (no samples, no AI service, no third-party licences).

    python tools/audio/compose_soundtrack.py            # render all three + ogg
    python tools/audio/compose_soundtrack.py --only menu
    python tools/audio/compose_soundtrack.py --keep-wav  # also keep wav previews

Needs: python 3.10+, numpy, scipy, ffmpeg (libvorbis) on PATH.
"""

from __future__ import annotations

import argparse
import math
import re
import shutil
import subprocess
import sys
import tempfile
import time
from functools import lru_cache
from pathlib import Path

import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
TABLE = 4096
ROOT = Path(__file__).resolve().parents[2]
AUDIO_DIR = ROOT / "assets" / "audio"

# --------------------------------------------------------------------------- notes


_PC = {
    "C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6,
    "Gb": 6, "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11,
}


def m(note) -> int:
    """Note name ('E4', 'F#5', 'Bb3') or MIDI number -> MIDI number."""
    if isinstance(note, (int, np.integer)):
        return int(note)
    s = str(note).strip()
    if re.fullmatch(r"-?\d+", s):
        return int(s)
    mm = re.fullmatch(r"([A-Ga-g][#b]?)(-?\d+)", s)
    if not mm:
        raise ValueError(f"bad note: {note!r}")
    return 12 * (int(mm.group(2)) + 1) + _PC[mm.group(1).upper()]


def hz(midi: float) -> float:
    return 440.0 * (2.0 ** ((midi - 69.0) / 12.0))


# --------------------------------------------------------------------------- oscillators


@lru_cache(maxsize=None)
def _table(wave: str, midi: float, duty: float = 0.5, harmonics: int = 36) -> np.ndarray:
    """Band-limited single-cycle wavetable (additive, so no aliasing when pitched)."""
    f = hz(midi)
    k_max = max(1, min(harmonics, int(0.45 * SR / f)))
    ph = 2.0 * np.pi * np.arange(TABLE) / TABLE
    if wave == "sine":
        t = np.sin(ph)
    elif wave == "tri":
        t = np.zeros(TABLE)
        for k in range(1, k_max + 1, 2):
            t += ((-1) ** ((k - 1) // 2)) / (k * k) * np.sin(k * ph)
    elif wave == "saw":
        t = np.zeros(TABLE)
        for k in range(1, k_max + 1):
            t += (1.0 / k) * np.sin(k * ph)
    elif wave in ("square", "pulse"):
        d = 0.5 if wave == "square" else duty
        t = np.zeros(TABLE)
        for k in range(1, k_max + 1):
            t += (4.0 / (k * np.pi)) * math.sin(k * math.pi * d) * np.cos(k * ph)
    elif wave == "organ":
        amps = {1: 1.0, 2: 0.45, 3: 0.28, 4: 0.16, 6: 0.10, 8: 0.06}
        t = np.zeros(TABLE)
        for k, a in amps.items():
            if k <= k_max:
                t += a * np.sin(k * ph)
    else:
        raise ValueError(f"unknown wave {wave!r}")
    t = t - t.mean()
    peak = float(np.max(np.abs(t)))
    if peak > 1e-9:
        t = t / peak
    return t.astype(np.float64)


def _read_table(table: np.ndarray, freq: float, n: int, *, detune: float = 0.0,
                vib: float = 0.0, vib_rate: float = 5.6, vib_delay: float = 0.12,
                bend: float = 0.0, bend_time: float = 0.025, phase: float = 0.0) -> np.ndarray:
    t = np.arange(n, dtype=np.float64) / SR
    inc = np.full(n, freq * (2.0 ** (detune / 1200.0)) / SR, dtype=np.float64)
    if bend:
        inc *= 1.0 + bend * np.exp(-t / bend_time)
    if vib:
        ramp = np.clip((t - vib_delay) / 0.09, 0.0, 1.0)
        inc *= 1.0 + vib * np.sin(2.0 * np.pi * vib_rate * t) * ramp
    pos = (phase + np.cumsum(inc)) % 1.0
    x = pos * TABLE
    i0 = x.astype(np.int64)
    np.clip(i0, 0, TABLE - 1, out=i0)
    frac = x - i0
    i1 = (i0 + 1) % TABLE
    return table[i0] * (1.0 - frac) + table[i1] * frac


# --------------------------------------------------------------------------- filters


@lru_cache(maxsize=None)
def _rbj(kind: str, fc: float, q: float):
    fc = float(np.clip(fc, 20.0, SR * 0.45))
    w0 = 2.0 * math.pi * fc / SR
    cw, sw = math.cos(w0), math.sin(w0)
    alpha = sw / (2.0 * q)
    if kind == "lp":
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "hp":
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "bp":
        b = [alpha, 0.0, -alpha]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    else:
        raise ValueError(kind)
    a0 = a[0]
    return np.array(b) / a0, np.array(a) / a0


def _lp(x, fc, q=0.8):
    b, a = _rbj("lp", round(float(fc), 2), round(float(q), 3))
    return signal.lfilter(b, a, x, axis=0)


def _hp(x, fc, q=0.7):
    b, a = _rbj("hp", round(float(fc), 2), round(float(q), 3))
    return signal.lfilter(b, a, x, axis=0)


def _bp(x, fc, q=1.0):
    b, a = _rbj("bp", round(float(fc), 2), round(float(q), 3))
    return signal.lfilter(b, a, x, axis=0)


def _lp_sweep(x, hi: float, lo: float, q: float = 1.0, tau: float = 0.07):
    """Resonant low-pass that snaps open at note start and closes (pluck/bass envelope)."""
    t = np.arange(len(x), dtype=np.float64) / SR
    w = np.exp(-t / tau)
    return _lp(x, hi, q) * w + _lp(x, lo, q) * (1.0 - w)


# --------------------------------------------------------------------------- envelopes & basic tone


def _env(gate_n: int, rel_n: int, attack: float, decay: float, sustain: float) -> np.ndarray:
    a = max(1, int(round(attack * SR)))
    tau = max(1e-4, decay / 3.2)
    t = np.arange(gate_n, dtype=np.float64) / SR
    env = sustain + (1.0 - sustain) * np.exp(-(t - a / SR) / tau)
    env = np.where(t < a / SR, t / (a / SR), env)
    env[0] = 0.0
    if rel_n > 0:
        u = np.linspace(0.0, 1.0, rel_n, dtype=np.float64)
        rel = env[-1] * 0.5 * (1.0 + np.cos(np.pi * u))
        env = np.concatenate([env, rel])
    return env


def _sum(*xs: np.ndarray) -> np.ndarray:
    """Add signals that may differ by a few release samples (pads the shorter ones)."""
    n = max(len(x) for x in xs)
    out = np.zeros(n, dtype=np.float64)
    for x in xs:
        out[:len(x)] += x
    return out


def tone(midi, dur: float, wave: str = "saw", *, duty: float = 0.5, harmonics: int = 36,
         attack: float = 0.004, decay: float = 0.08, sustain: float = 0.75,
         release: float = 0.08, gain: float = 1.0, detune: float = 0.0,
         vib: float = 0.0, vib_rate: float = 5.6, vib_delay: float = 0.12,
         bend: float = 0.0, bend_time: float = 0.025, drive: float = 0.0) -> np.ndarray:
    """One band-limited synth note with ADSR. Returns mono."""
    midi = m(midi)
    gate_n = max(8, int(round(dur * SR)))
    rel_n = max(1, int(round(release * SR)))
    n = gate_n + rel_n
    tbl = _table(wave, round(float(midi), 2), round(float(duty), 3), int(harmonics))
    osc = _read_table(tbl, hz(midi), n, detune=detune, vib=vib, vib_rate=vib_rate,
                      vib_delay=vib_delay, bend=bend, bend_time=bend_time)
    env = _env(gate_n, rel_n, attack, decay, sustain)
    x = osc * env * gain
    if drive > 0.0:
        x = np.tanh(x * drive) / max(1e-9, math.tanh(drive))
    return x


# --------------------------------------------------------------------------- instruments


def i_chip(note, dur: float, *, gain: float = 1.0, duty: float = 0.25, octave: float = 0.0,
           bright: float = 1.0, **_) -> np.ndarray:
    """Numberworks chip lead: pulse + saw body (+ optional square octave)."""
    note = m(note)
    layers = [
        tone(note, dur, "pulse", duty=duty, harmonics=48, attack=0.003, decay=0.05,
             sustain=0.72, release=0.065, gain=1.0, vib=0.0048, vib_rate=5.7, vib_delay=0.11),
        tone(note, dur, "saw", harmonics=28, attack=0.003, decay=0.05, sustain=0.72,
             release=0.065, gain=0.34 * bright, detune=5.0, vib=0.0048, vib_rate=5.7, vib_delay=0.11),
    ]
    if octave > 0.0:
        layers.append(tone(note + 12, dur, "square", duty=0.5, harmonics=18, attack=0.003, decay=0.045,
                           sustain=0.62, release=0.065, gain=octave, vib=0.004, vib_rate=5.7, vib_delay=0.12))
    return _lp(_sum(*layers), 7800.0, 0.7) * gain * 0.68


def i_soft_chip(note, dur: float, *, gain: float = 1.0, octave: float = 0.0, **_) -> np.ndarray:
    """Rounder chip voice for gameplay: less bite, more body."""
    note = m(note)
    layers = [
        tone(note, dur, "pulse", duty=0.5, harmonics=36, attack=0.004, decay=0.055,
             sustain=0.64, release=0.075, gain=1.0, vib=0.0038, vib_rate=5.4, vib_delay=0.12),
        tone(note, dur, "saw", harmonics=24, attack=0.004, decay=0.055, sustain=0.64,
             release=0.075, gain=0.40, detune=4.0, vib=0.0038, vib_rate=5.4, vib_delay=0.12),
    ]
    if octave > 0.0:
        layers.append(tone(note + 12, dur, "tri", harmonics=20, attack=0.004, decay=0.05,
                           sustain=0.6, release=0.075, gain=octave, vib=0.0035, vib_rate=5.4, vib_delay=0.12))
    return _lp(_sum(*layers), 6200.0, 0.75) * gain * 0.72


def i_brass(note, dur: float, *, gain: float = 1.0, bright: float = 0.8, low_octave: float = 0.0, **_) -> np.ndarray:
    """Synth-brass power voice (anthem lead / stabs)."""
    note = m(note)
    layers = [
        tone(note, dur, "saw", harmonics=34, attack=0.016, decay=0.11, sustain=0.80,
             release=0.13, gain=1.0, vib=0.003, vib_rate=5.2, vib_delay=0.18),
        tone(note, dur, "square", duty=0.5, harmonics=24, attack=0.016, decay=0.11,
             sustain=0.80, release=0.13, gain=0.34, detune=6.0, vib=0.003, vib_rate=5.2, vib_delay=0.18),
    ]
    if low_octave > 0.0:
        layers.append(tone(note - 12, dur, "saw", harmonics=24, attack=0.018, decay=0.11, sustain=0.8,
                           release=0.13, gain=low_octave))
    x = _lp_sweep(_sum(*layers), 2400.0 + 2500.0 * bright, 900.0 + 850.0 * bright, q=0.95, tau=0.15)
    return x * gain * 0.62


def i_bass(note, dur: float, *, gain: float = 1.0, bright: float = 0.55, drive: float = 1.8,
           **_) -> np.ndarray:
    """Synth bass: saw+square through a snapping low-pass, plus clean sine sub."""
    note = m(note)
    dur = max(dur, 0.05)
    x = _sum(
        tone(note, dur, "saw", harmonics=30, attack=0.003, decay=0.07, sustain=0.62,
             release=0.035, gain=0.75),
        tone(note, dur, "square", duty=0.5, harmonics=22, attack=0.003, decay=0.07,
             sustain=0.62, release=0.035, gain=0.36, detune=4.0),
    )
    x = _lp_sweep(x, 1200.0 + 1500.0 * bright, 280.0 + 380.0 * bright, q=1.45, tau=0.055)
    sub = tone(note, dur, "sine", attack=0.003, decay=0.07, sustain=0.72, release=0.035, gain=0.60)
    x = np.tanh(_sum(x, sub) * drive) / drive
    return x * gain * 1.08


def i_clav(note, dur: float, *, gain: float = 1.0, bright: float = 0.75, **_) -> np.ndarray:
    """Funky clavi/pluck stab."""
    note = m(note)
    x = _sum(
        tone(note, dur, "pulse", duty=0.33, harmonics=40, attack=0.002, decay=0.065,
             sustain=0.20, release=0.055, gain=1.0, vib=0.002),
        tone(note, dur, "saw", harmonics=24, attack=0.002, decay=0.065, sustain=0.20,
             release=0.055, gain=0.36, detune=-4.0),
    )
    x = _lp_sweep(x, 2500.0 + 3000.0 * bright, 620.0 + 650.0 * bright, q=1.5, tau=0.06)
    return x * gain * 0.64


def i_pluck(note, dur: float, *, gain: float = 1.0, wave: str = "saw", bright: float = 0.75,
            **_) -> np.ndarray:
    """Bright arp pluck with filter snap."""
    note = m(note)
    if wave == "pulse":
        x = _sum(
            tone(note, dur, "pulse", duty=0.25, harmonics=40, attack=0.002, decay=0.075,
                 sustain=0.10, release=0.10, gain=1.0),
            tone(note, dur, "saw", harmonics=22, attack=0.002, decay=0.075, sustain=0.10,
                 release=0.10, gain=0.22, detune=5.0),
        )
    else:
        x = _sum(
            tone(note, dur, "saw", harmonics=32, attack=0.002, decay=0.085, sustain=0.10,
                 release=0.11, gain=1.0),
            tone(note, dur, "square", duty=0.5, harmonics=20, attack=0.002, decay=0.085,
                 sustain=0.08, release=0.11, gain=0.28, detune=5.0),
        )
    x = _lp_sweep(x, 1700.0 + 5000.0 * bright, 600.0 + 800.0 * bright, q=1.6, tau=0.065)
    return x * gain * 0.62


def i_pad(notes, dur: float, *, gain: float = 1.0, cutoff: float = 2200.0, attack: float = 0.09,
          release: float = 0.35, detune: float = 10.0, voices: int = 5, **_) -> np.ndarray:
    """Stereo supersaw pad for a chord (list of MIDI notes)."""
    midis = [m(n) for n in notes]
    gate_n = max(8, int(round(dur * SR)))
    rel_n = max(1, int(round(release * SR)))
    n = gate_n + rel_n
    out = np.zeros((n, 2))
    spreads = np.linspace(-0.62, 0.62, voices)
    dets = np.linspace(-detune, detune, voices)
    voice_gain = 0.95 / math.sqrt(voices * max(1, len(midis)))
    for note in midis:
        for cents, pan in zip(dets, spreads):
            tbl = _table("saw", round(float(note), 2), 0.5, 18)
            osc = _read_table(tbl, hz(note), n, detune=float(cents))
            env = _env(gate_n, rel_n, attack, 0.30, 0.86)
            sig = osc * env * voice_gain
            l = math.cos((pan + 1.0) * math.pi / 4.0)
            r = math.sin((pan + 1.0) * math.pi / 4.0)
            out[:, 0] += sig * l
            out[:, 1] += sig * r
    out = _lp(out, cutoff, 0.72)
    # peak-normalise, then soft-compress so the pad stays dense and lush without huge spikes
    pk = float(np.max(np.abs(out))) or 1.0
    out = np.tanh((out / pk) * 2.0) / math.tanh(2.0)
    return out * gain


def i_bell(note, dur: float = 0.9, *, gain: float = 1.0, bright: float = 1.0, **_) -> np.ndarray:
    """Additive glassy bell / sparkle."""
    note = m(note)
    f = hz(note)
    n = int(max(0.12, dur) * SR)
    t = np.arange(n, dtype=np.float64) / SR
    partials = [(1.0, 1.0, 0.55), (2.0, 0.45, 0.38), (3.01, 0.26, 0.26),
                (4.18, 0.18, 0.19), (5.43, 0.11, 0.14), (6.79, 0.07, 0.11)]
    x = np.zeros(n)
    for ratio, amp, dec in partials:
        fr = f * ratio
        if fr > SR * 0.42:
            continue
        x += amp * (bright if ratio > 2.5 else 1.0) * np.sin(2.0 * np.pi * fr * t) * np.exp(-t / (dec * max(0.35, dur)))
    attack = np.minimum(1.0, t / 0.003)
    x *= attack
    fade = np.minimum(1.0, (n - np.arange(n)) / (0.02 * SR))
    x *= fade
    peak = float(np.max(np.abs(x))) or 1.0
    return x / peak * gain * 0.55


def i_riser(dur: float, *, gain: float = 1.0, seed: int = 3, **_) -> np.ndarray:
    """Stereo noise riser that swells into the next section."""
    n = max(8, int(dur * SR))
    t = np.arange(n, dtype=np.float64) / SR
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal((n, 2))
    # opening filter via crossfade between three band-passed copies
    lo = _bp(noise, 900.0, 0.7)
    mid = _bp(noise, 2400.0, 0.8)
    hi = _hp(noise, 5200.0, 0.7)
    u = t / max(1e-6, t[-1])
    w_hi = np.clip((u - 0.55) / 0.45, 0.0, 1.0) ** 1.5
    w_mid = np.clip(u / 0.55, 0.0, 1.0) * (1.0 - w_hi)
    w_lo = 1.0 - w_mid - w_hi
    x = lo * w_lo[:, None] + mid * w_mid[:, None] + hi * w_hi[:, None]
    amp = (u ** 2.6)
    amp *= np.minimum(1.0, (n - np.arange(n)) / (0.04 * SR))
    x *= amp[:, None]
    peak = float(np.max(np.abs(x))) or 1.0
    return x / peak * gain * 0.5


# --------------------------------------------------------------------------- drums


def _norm(x: np.ndarray, peak: float = 1.0, fade: float = 0.006) -> np.ndarray:
    x = np.asarray(x, dtype=np.float64)
    n = len(x)
    f = min(n, max(1, int(fade * SR)))
    x = x.copy()
    x[n - f:] *= np.linspace(1.0, 0.0, f)
    p = float(np.max(np.abs(x)))
    if p > 1e-9:
        x *= peak / p
    return x


@lru_cache(maxsize=None)
def d_kick(freq: float = 48.0, punch: float = 118.0, decay: float = 0.125, click: float = 0.30) -> np.ndarray:
    n = int(0.36 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    f = freq + punch * np.exp(-t / 0.027) + 58.0 * np.exp(-t / 0.006)
    body = np.sin(2.0 * np.pi * np.cumsum(f) / SR) * np.exp(-t / decay)
    rng = np.random.default_rng(7)
    nz = rng.standard_normal(n)
    tick = _hp(nz, 2400.0, 0.7) * np.exp(-t / 0.004) * click
    x = np.tanh((body + tick) * 1.9)
    return _norm(x, 1.0, 0.012)


@lru_cache(maxsize=None)
def d_clap(seed: int = 11) -> np.ndarray:
    n = int(0.30 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n)
    env = np.zeros(n)
    for off in (0.0, 0.010, 0.021, 0.032):
        env += (t >= off) * np.exp(-np.maximum(0.0, t - off) / 0.0075) * 0.72
    env += (t >= 0.032) * np.exp(-np.maximum(0.0, t - 0.032) / 0.082) * 0.95
    x = noise * env
    x = _bp(x, 1550.0, 0.85) + 0.35 * _hp(x, 3200.0, 0.7)
    return _norm(np.tanh(x * 1.4), 0.95, 0.02)


@lru_cache(maxsize=None)
def d_snare(seed: int = 23) -> np.ndarray:
    n = int(0.26 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n)
    tone = np.sin(2.0 * np.pi * 188.0 * t) * np.exp(-t / 0.055) * 0.55
    tone += np.sin(2.0 * np.pi * 332.0 * t) * np.exp(-t / 0.032) * 0.22
    hiss = _hp(noise, 1700.0, 0.7) * np.exp(-t / 0.105) * 0.82
    hiss += _bp(noise, 3200.0, 1.0) * np.exp(-t / 0.045) * 0.25
    return _norm(np.tanh((tone + hiss) * 1.5), 0.95, 0.012)


@lru_cache(maxsize=None)
def d_hat(seed: int = 31, decay: float = 0.032) -> np.ndarray:
    n = int((decay * 5.5 + 0.02) * SR)
    t = np.arange(n, dtype=np.float64) / SR
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n)
    x = _hp(noise, 7600.0, 0.8) * np.exp(-t / decay)
    # a little inharmonic ring so it reads as a cymbal, not just white noise
    ring = np.zeros(n)
    for f in (8120.0, 9640.0, 11250.0, 13500.0):
        ring += np.sin(2.0 * np.pi * f * t + f) * np.exp(-t / (decay * 0.7))
    x += 0.10 * ring
    return _norm(x, 0.9, 0.008)


@lru_cache(maxsize=None)
def d_openhat(seed: int = 37) -> np.ndarray:
    return d_hat(seed, 0.19)


@lru_cache(maxsize=None)
def d_shaker(seed: int = 41) -> np.ndarray:
    n = int(0.11 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n)
    env = np.minimum(1.0, t / 0.012) * np.exp(-np.maximum(0.0, t - 0.012) / 0.032)
    x = _bp(noise, 6800.0, 1.9) * env
    return _norm(x, 0.85, 0.012)


@lru_cache(maxsize=None)
def d_cowbell(seed: int = 43) -> np.ndarray:
    n = int(0.22 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    a = _read_table(_table("square", 73.0, 0.5, 18), 545.0, n)
    b = _read_table(_table("square", 79.0, 0.5, 18), 812.0, n)
    x = (a + b) * 0.5
    x *= np.exp(-t / 0.075) * np.minimum(1.0, t / 0.002)
    x = _bp(x, 1050.0, 0.7) + 0.3 * _hp(x, 2600.0, 0.7)
    return _norm(np.tanh(x * 1.6), 0.9, 0.012)


@lru_cache(maxsize=None)
def d_clank(seed: int = 47) -> np.ndarray:
    """Inharmonic metallic 'factory' clank."""
    n = int(0.36 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    x = np.zeros(n)
    for f, amp, dec in [(743.0, 1.0, 0.11), (1187.0, 0.7, 0.085), (1783.0, 0.52, 0.07),
                        (2510.0, 0.36, 0.055), (3320.0, 0.25, 0.04), (4210.0, 0.16, 0.032)]:
        x += amp * np.sin(2.0 * np.pi * f * t + f * 0.13) * np.exp(-t / dec)
    rng = np.random.default_rng(seed)
    click = _hp(rng.standard_normal(n), 3000.0, 0.8) * np.exp(-t / 0.004) * 0.5
    x = np.tanh((x + click) * 1.3)
    return _norm(x, 0.9, 0.015)


@lru_cache(maxsize=None)
def d_tom(freq: float = 150.0, seed: int = 53) -> np.ndarray:
    n = int(0.30 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    f = freq * (0.70 + 0.30 * np.exp(-t / 0.055))
    x = np.sin(2.0 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.13)
    rng = np.random.default_rng(seed)
    x += _hp(rng.standard_normal(n), 1800.0, 0.7) * np.exp(-t / 0.02) * 0.18
    return _norm(np.tanh(x * 1.4), 0.92, 0.015)


@lru_cache(maxsize=None)
def d_crash(seed: int = 59) -> np.ndarray:
    n = int(1.7 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    rng = np.random.default_rng(seed)
    out = np.zeros((n, 2))
    for ch in range(2):
        noise = rng.standard_normal(n)
        x = _hp(noise, 4200.0, 0.7) * (np.exp(-t / 0.42) * 0.8 + np.exp(-t / 1.1) * 0.2)
        ring = np.zeros(n)
        for f in (5100.0, 6310.0, 7740.0, 9130.0, 10800.0):
            ring += np.sin(2.0 * np.pi * f * (1.0 + 0.003 * ch) * t + f) * np.exp(-t / 0.55)
        x += 0.10 * ring
        out[:, ch] = x
    f = int(0.06 * SR)
    out[n - f:] *= np.linspace(1.0, 0.0, f)[:, None]
    p = float(np.max(np.abs(out))) or 1.0
    return out * (0.9 / p)


# --------------------------------------------------------------------------- mixing


class Mix:
    """A fixed-length loop buffer; every write wraps around so tails stay seamless."""

    def __init__(self, bpm: float, bars: int):
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.bar = 4.0 * self.beat
        self.bars = bars
        self.n = int(round(bars * self.bar * SR))
        self.buses: dict[str, np.ndarray] = {}

    def bus(self, name: str) -> np.ndarray:
        if name not in self.buses:
            self.buses[name] = np.zeros((self.n, 2), dtype=np.float64)
        return self.buses[name]

    def add(self, bus: str, sig: np.ndarray, beat: float, *, gain: float = 1.0, pan: float = 0.0) -> None:
        buf = self.bus(bus)
        sig = np.asarray(sig, dtype=np.float64)
        if sig.ndim == 1:
            ang = (pan + 1.0) * math.pi / 4.0
            st = np.stack([sig * math.cos(ang) * gain, sig * math.sin(ang) * gain], axis=1)
        else:
            # stereo source: apply equal-power pan as a balance
            ang = (pan + 1.0) * math.pi / 4.0
            st = sig * gain
            st = st * np.array([math.cos(ang) * 1.41421356, math.sin(ang) * 1.41421356])
        n = self.n
        start = int(round(beat * self.beat * SR)) % n
        ln = len(st)
        if start + ln <= n:
            buf[start:start + ln] += st
        else:
            k = n - start
            buf[start:] += st[:k]
            rem = st[k:]
            while len(rem):
                take = min(n, len(rem))
                buf[:take] += rem[:take]
                rem = rem[take:]

    def duck(self, bus: str, kick_beats: list[float], depth: float = 0.35, tau_beats: float = 0.17) -> None:
        """Sidechain-style pumping: dip bus gain at each kick and let it bloom back."""
        buf = self.bus(bus)
        env = np.ones(self.n, dtype=np.float64)
        ln = int(self.beat * SR * 1.1)
        t = np.arange(ln, dtype=np.float64) / SR
        dip = (1.0 - depth) + depth * (1.0 - np.exp(-t / (tau_beats * self.beat)))
        for b in kick_beats:
            start = int(round(b * self.beat * SR)) % self.n
            idx = (start + np.arange(ln)) % self.n
            env[idx] = np.minimum(env[idx], dip)
        buf *= env[:, None]

    def finish(self, specs: dict) -> np.ndarray:
        out = np.zeros((self.n, 2), dtype=np.float64)
        for name, x in self.buses.items():
            spec = specs.get(name, {})
            g = float(spec.get("gain", 1.0))
            out += x * g
            if "delay" in spec:
                d_beats, fb, wet = spec["delay"]
                out += pingpong(x, int(round(d_beats * self.beat * SR)), fb, wet) * g
            if "reverb" in spec:
                wet, rt60, pre = spec["reverb"]
                out += reverb(x, rt60, wet, pre) * g
        # clean sub-rumble and DC
        out = signal.sosfilt(signal.butter(2, 28.0, "hp", fs=SR, output="sos"), out, axis=0)
        return out


def pingpong(x: np.ndarray, delay_samples: int, feedback: float, wet: float, taps: int = 5) -> np.ndarray:
    y = np.zeros_like(x)
    g = wet
    for k in range(1, taps + 1):
        if g < 0.01:
            break
        echo = np.roll(x, k * delay_samples, axis=0)
        if k % 2 == 1:
            echo = echo[:, ::-1]
        y += echo * g
        g *= feedback
    return y


@lru_cache(maxsize=None)
def _ir(rt60: float, seed: int = 101, predelay: float = 0.012) -> np.ndarray:
    n = int(rt60 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    rng = np.random.default_rng(seed)
    env = np.exp(-6.91 * t / rt60) * np.minimum(1.0, t / 0.005)
    ir = rng.standard_normal((n, 2)) * env[:, None]
    ir = _lp(ir, 5600.0, 0.65)
    pre = np.zeros((int(predelay * SR), 2))
    ir = np.concatenate([pre, ir], axis=0)
    ir /= math.sqrt(float(np.sum(ir[:, 0] ** 2)) or 1.0)
    return ir


def reverb(x: np.ndarray, rt60: float, wet: float, predelay: float = 0.012) -> np.ndarray:
    ir = _ir(rt60, 101, predelay)
    n = len(x)
    out = np.zeros_like(x)
    for ch in range(2):
        y = signal.fftconvolve(x[:, ch], ir[:, ch], mode="full")
        head = y[:n].copy()
        tail = y[n:]
        while len(tail):
            take = min(n, len(tail))
            head[:take] += tail[:take]
            tail = tail[take:]
        out[:, ch] = head
    return out * wet


def stem_report(mix: Mix, specs: dict) -> None:
    print("    stems (peak / rms dB):")
    for name, x in mix.buses.items():
        s = specs.get(name, {})
        g = float(s.get("gain", 1.0))
        y = x * g
        pk = float(np.max(np.abs(y))) or 1e-9
        rm = math.sqrt(float(np.mean(y ** 2))) or 1e-9
        print(f"      {name:<8} peak {20 * math.log10(pk):6.1f}   rms {20 * math.log10(rm):6.1f}   gain {g:.2f}")


# --------------------------------------------------------------------------- helpers for arranging


def chord_add(mix: Mix, bus: str, inst, chord, beat: float, dur: float, *, gain: float = 1.0,
              pan: float = 0.0, **kw) -> None:
    for note in chord:
        mix.add(bus, inst(note, dur, **kw), beat, gain=gain, pan=pan)


def play_phrase(mix: Mix, bus: str, inst, phrase, start_beat: float, *, gain: float = 1.0,
                pan: float = 0.0, gate: float = 0.92, **kw) -> None:
    """phrase = [(offset_beats, note, dur_beats, velocity), ...]."""
    for off, note, dur, vel in phrase:
        mix.add(bus, inst(note, dur * gate, **kw), start_beat + off, gain=gain * vel, pan=pan)


def snare_roll(mix: Mix, bus: str, start_beat: float, length_beats: float, steps: int = 8,
               *, gain: float = 0.35, g0: float = 0.35, g1: float = 1.0, pan: float = 0.0) -> None:
    for i in range(steps):
        u = i / max(1, steps - 1)
        mix.add(bus, d_snare(), start_beat + length_beats * i / steps,
                gain=gain * (g0 + (g1 - g0) * u), pan=pan)


def build_rise(mix: Mix, start_beat: float, dur_beats: float, *, gain: float = 0.5) -> None:
    mix.add("fx", i_riser(dur_beats * mix.beat), start_beat, gain=gain)


# =========================================================================== TRACK 1 — MENU
# "Press Start, Make It Count!" — E major, 128 BPM, 32 bars (60.0 s).
# Bright arcade-synthwave anthem: four-on-the-floor, pumping supersaw pad, funky synth bass,
# a pulse-wave hero hook, factory clanks and cowbell. Intro (4) A (8) B (8) A' (8) B' (4).

MENU_BPM = 128.0
MENU_BARS = 32

CH_E = {"E": [52, 56, 59, 64]}
MENU_CHORDS = {
    "E":   [52, 56, 59, 64],   # E3 G#3 B3 E4
    "B":   [47, 54, 59, 63],   # B2 F#3 B3 D#4
    "C#m": [49, 56, 61, 64],   # C#3 G#3 C#4 E4
    "A":   [45, 52, 57, 61],   # A2 E3 A3 C#4
    "F#m": [42, 49, 54, 57],   # F#2 C#3 F#3 A3
}
MENU_ROOTS = {"E": 40, "B": 35, "C#m": 37, "A": 33, "F#m": 42}  # E2 B1 C#2 A1 F#2

MENU_A_CHORDS = ["E", "B", "C#m", "A", "E", "B", "A", "B"]
MENU_B_CHORDS = ["C#m", "A", "E", "B", "C#m", "A", "F#m", "B"]
MENU_B2_CHORDS = ["C#m", "A", "F#m", "B"]
MENU_INTRO_CHORDS = ["E", "B", "C#m", "A"]

MENU_A_MELODY = [
    (0.0, "E5", .5, .95), (0.5, "G#5", .5, .9), (1.0, "B5", 1.0, 1.0), (2.5, "G#5", .5, .9),
    (3.0, "E5", .5, .9), (3.5, "F#5", .5, .85),
    (4.0, "D#5", .5, .95), (4.5, "F#5", .5, .9), (5.0, "B5", 1.0, 1.0), (6.5, "F#5", .5, .9),
    (7.0, "D#5", .5, .9), (7.5, "E5", .5, .85),
    (8.0, "C#5", 1.0, .95), (9.0, "E5", .5, .9), (9.5, "G#5", .5, 1.0), (10.5, "E5", .5, .9),
    (11.0, "C#5", .5, .9), (11.5, "B4", .5, .85),
    (12.0, "A4", .5, .95), (12.5, "C#5", .5, .9), (13.0, "E5", 1.0, 1.0), (14.5, "C#5", .5, .9),
    (15.0, "A4", .5, .85), (15.5, "B4", .5, .85),
    (16.0, "E5", .5, .95), (16.5, "G#5", .5, .9), (17.0, "B5", .5, 1.0), (17.5, "E6", .75, 1.0),
    (18.5, "B5", .5, .9), (19.0, "G#5", .5, .9), (19.5, "F#5", .5, .85),
    (20.0, "D#5", .5, .95), (20.5, "F#5", .5, .9), (21.0, "B5", .75, 1.0), (21.75, "F#5", .25, .85),
    (22.0, "D#5", .5, .9), (22.5, "F#5", .5, .9), (23.0, "B5", .5, .95), (23.5, "F#5", .5, .85),
    (24.0, "A4", .5, .95), (24.5, "C#5", .5, .9), (25.0, "E5", .5, .95), (25.5, "A5", .75, 1.0),
    (26.5, "E5", .5, .9), (27.0, "C#5", .5, .9), (27.5, "E5", .5, .85),
    (28.0, "B4", .5, .95), (28.5, "D#5", .5, .9), (29.0, "F#5", .5, .95), (29.5, "B5", .5, 1.0),
    (30.0, "F#5", .5, .9), (30.5, "D#5", .5, .9), (31.0, "B4", .5, .9), (31.5, "D#5", .5, .9),
]

MENU_B_MELODY = [
    (0.0, "G#5", 1.0, 1.0), (1.0, "E5", .5, .9), (1.5, "G#5", .5, .95), (2.0, "B5", 1.0, 1.0),
    (3.0, "G#5", .5, .9), (3.5, "B5", .5, .95),
    (4.0, "A5", 1.0, 1.0), (5.0, "E5", .5, .9), (5.5, "A5", .5, .95), (6.0, "C#6", 1.0, 1.0),
    (7.0, "B5", .5, .95), (7.5, "A5", .5, .9),
    (8.0, "G#5", 1.0, 1.0), (9.0, "B5", .5, .95), (9.5, "G#5", .5, .9), (10.0, "E5", 1.0, .95),
    (11.0, "F#5", .5, .9), (11.5, "G#5", .5, .95),
    (12.0, "B5", 1.5, 1.0), (13.5, "F#5", .5, .9), (14.0, "D#5", 1.0, .95),
    (15.0, "F#5", .5, .9), (15.5, "B5", .5, .95),
    (16.0, "G#5", .5, .95), (16.5, "G#5", .5, .9), (17.0, "B5", .5, .95), (17.5, "C#6", .5, 1.0),
    (18.0, "B5", 1.0, 1.0), (19.0, "G#5", .5, .9), (19.5, "E5", .5, .9),
    (20.0, "A5", 1.0, 1.0), (21.0, "C#6", .5, .95), (21.5, "A5", .5, .9), (22.0, "E5", 1.0, .95),
    (23.0, "C#5", .5, .9), (23.5, "E5", .5, .9),
    (24.0, "F#5", 1.0, .95), (25.0, "A5", 1.0, 1.0), (26.0, "C#6", .5, 1.0), (26.5, "B5", .5, .95),
    (27.0, "A5", .5, .95), (27.5, "F#5", .5, .9),
    (28.0, "F#5", .5, .95), (28.5, "B5", .5, .95), (29.0, "D#6", 1.0, 1.0), (30.0, "B5", .5, .95),
    (30.5, "F#5", .5, .9), (31.0, "D#5", .5, .9), (31.5, "F#5", .5, .9),
]

MENU_B2_MELODY = [
    (0.0, "G#5", .5, .95), (0.5, "B5", .5, .95), (1.0, "C#6", .75, 1.0), (1.75, "B5", .25, .9),
    (2.0, "G#5", .5, .95), (2.5, "E5", .5, .9), (3.0, "G#5", .5, .9), (3.5, "B5", .5, .95),
    (4.0, "A5", 1.0, 1.0), (5.0, "C#6", .5, .95), (5.5, "A5", .5, .9), (6.0, "E5", .5, .95),
    (6.5, "A5", .5, .95), (7.0, "C#6", .5, 1.0), (7.5, "B5", .5, .95),
    (8.0, "F#5", .5, .95), (8.5, "A5", .5, .95), (9.0, "C#6", .75, 1.0), (9.75, "B5", .25, .9),
    (10.0, "A5", .5, .95), (10.5, "F#5", .5, .9), (11.0, "A5", .5, .9), (11.5, "C#6", .5, 1.0),
    (12.0, "B5", .75, 1.0), (12.75, "A5", .25, .9), (13.0, "F#5", .5, .95), (13.5, "D#5", .5, .9),
    (14.0, "F#5", .5, .95), (14.5, "B5", .5, 1.0), (15.0, "D#6", .5, 1.0), (15.5, "B5", .5, .95),
]

MENU_BASS_PATTERN = [(0, "R", .42), (2, "R", .20), (3, "R", .20), (4, "O", .20), (6, "R", .20),
                     (8, "R", .42), (10, "R", .20), (11, "R", .20), (12, "O", .20), (13, "F", .20),
                     (14, "O", .20), (15, "R", .20)]


def _menu_bass_bar(mix: Mix, bar: int, chord: str, gain: float = 1.0, sparse: bool = False) -> None:
    root = MENU_ROOTS[chord]
    interval = {"R": 0, "O": 12, "F": 7}
    base = bar * 4.0
    pattern = [(0, "R", .80), (2, "R", .30), (4, "O", .35), (6, "R", .35), (8, "R", .80),
               (10, "R", .30), (12, "O", .35), (14, "F", .35)] if sparse else MENU_BASS_PATTERN
    for step, kind, dur in pattern:
        mix.add("bass", i_bass(root + interval[kind], dur * mix.beat, bright=0.6), base + step * 0.25,
                gain=gain * (1.0 if step in (0, 8) else 0.9))


def _menu_drums_bar(mix: Mix, bar: int, *, energy: float = 1.0, hats: bool = True,
                    cowbell: bool = True, clanks: bool = True, open_hat: float = 0.28,
                    fill: str = "", crash: bool = False) -> None:
    base = bar * 4.0
    for k in range(4):
        mix.add("drums", d_kick(), base + k, gain=0.92 * energy)
    for k in (1, 3):
        mix.add("drums", d_clap(), base + k, gain=0.58 * energy)
    if hats:
        for k in range(16):
            g = (0.26, 0.13, 0.36, 0.13)[k % 4] * energy
            mix.add("drums", d_hat(), base + k * 0.25, gain=g, pan=-0.18)
        for k in (0.5, 1.5, 2.5, 3.5):
            mix.add("drums", d_openhat(), base + k, gain=open_hat * energy, pan=-0.18)
    if cowbell:
        for k in (0.5, 1.5, 2.5, 3.5):
            mix.add("drums", d_cowbell(), base + k, gain=0.20 * energy, pan=0.28)
    if clanks:
        for k in (1.25, 3.25):
            mix.add("drums", d_clank(), base + k, gain=0.16 * energy, pan=0.45 if k < 2 else -0.4)
    if crash:
        mix.add("fx", d_crash(), base, gain=0.34)
    if fill == "roll":
        snare_roll(mix, "drums", base + 3.0, 1.0, steps=8, gain=0.42, g0=0.3, g1=1.0)
        for i, (note, gain) in enumerate([(40, .34), (35, .36), (30, .4)]):
            mix.add("drums", d_tom(note), base + 3.75 + i * 0.0833, gain=gain, pan=-0.3 + 0.3 * i)
    elif fill == "big":
        snare_roll(mix, "drums", base + 2.0, 1.5, steps=12, gain=0.44, g0=0.25, g1=1.0)
        for i in range(4):
            mix.add("drums", d_clap(), base + 3.5 + i * 0.125, gain=0.35 + 0.06 * i)
    elif fill == "short":
        mix.add("drums", d_snare(), base + 3.5, gain=0.34)
        mix.add("drums", d_snare(), base + 3.75, gain=0.42)


def _menu_arp_bar(mix: Mix, bar: int, chord: str, gain: float = 0.5, bright: float = 0.75,
                  pattern: str = "updown") -> None:
    notes = [n + 12 for n in MENU_CHORDS[chord]]  # 4 chord tones + octave
    seq_updown = [notes[0], notes[1], notes[2], notes[3], notes[2], notes[1], notes[0], notes[1],
                  notes[2], notes[3], notes[4 if len(notes) > 4 else 3], notes[2], notes[1], notes[2], notes[3], notes[2]]
    # build a full 16-step pattern spanning two octaves for movement
    top = notes[3] + 12
    seq = [notes[0], notes[1], notes[2], notes[3], top, notes[3], notes[2], notes[1],
           notes[0], notes[1], notes[2], notes[3], top, notes[3], notes[2], notes[1]]
    if pattern == "down":
        seq = list(reversed(seq))
    base = bar * 4.0
    for i, note in enumerate(seq):
        mix.add("arp", i_pluck(note, 0.22 * mix.beat, wave="saw", bright=bright + (0.1 if i % 4 == 3 else 0.0)),
                base + i * 0.25, gain=gain * (0.85 if i % 4 else 1.0), pan=0.35 * math.sin(i * 0.9))


def _menu_comp_bar(mix: Mix, bar: int, chord: str, gain: float = 1.0, pattern: int = 0) -> None:
    c = MENU_CHORDS[chord]
    hits = [(0.5, .7), (1.5, .55), (2.5, .7), (3.5, .6)] if pattern == 0 else \
           [(0.5, .7), (1.0, .45), (2.5, .7), (3.0, .5), (3.5, .6)]
    for beat, vel in hits:
        for note in (c[1], c[2], c[3]):
            mix.add("comp", i_clav(note, 0.17 * mix.beat, bright=0.85), bar * 4.0 + beat,
                    gain=gain * vel * 0.62, pan=-0.28 if (beat * 2) % 2 else 0.28)


def _menu_pad_bar(mix: Mix, bar: int, chord: str, cutoff: float = 2400.0, gain: float = 1.0) -> None:
    mix.add("pad", i_pad(MENU_CHORDS[chord], mix.bar * 0.98, cutoff=cutoff, attack=0.06, release=0.24,
                         gain=gain), bar * 4.0)


def _menu_sparkle_bar(mix: Mix, bar: int, chord: str, gain: float = 0.5) -> None:
    c = MENU_CHORDS[chord]
    top = [c[1] + 24, c[2] + 24, c[3] + 24]
    for beat, note, g in [(0.5, top[0], .5), (1.5, top[1], .4), (2.5, top[2], .55), (3.0, top[1], .35),
                          (3.5, top[0], .4)]:
        mix.add("sparkle", i_bell(note, 0.85, bright=0.9), bar * 4.0 + beat, gain=gain * g,
                pan=0.5 * math.sin(beat * 2.7 + bar))


def build_menu() -> tuple[Mix, dict]:
    mix = Mix(MENU_BPM, MENU_BARS)
    kicks: list[float] = []

    def kick_beat(b: float, gain: float = 0.92) -> None:
        mix.add("drums", d_kick(), b, gain=gain)
        kicks.append(b)

    # -------- Intro / turnaround: bars 0-3 (E B C#m A)
    for i, ch in enumerate(MENU_INTRO_CHORDS):
        bar = i
        base = bar * 4.0
        for k in range(4):
            kick_beat(base + k, 0.84)
        for k in (1, 3):
            mix.add("drums", d_clap(), base + k, gain=0.44)
        for k in range(8):
            mix.add("drums", d_hat(), base + k * 0.5, gain=(0.22 if k % 2 == 0 else 0.30), pan=-0.18)
        for k in (0.5, 1.5, 2.5, 3.5):
            mix.add("drums", d_openhat(), base + k, gain=0.20, pan=-0.18)
        for k in (1.25, 3.25):
            mix.add("drums", d_clank(), base + k, gain=0.18, pan=0.45 if k < 2 else -0.4)
        _menu_bass_bar(mix, bar, ch, gain=0.9, sparse=True)
        _menu_pad_bar(mix, bar, ch, cutoff=1500.0 + 250.0 * i, gain=0.9)
        _menu_arp_bar(mix, bar, ch, gain=0.30 + 0.04 * i, bright=0.55 + 0.07 * i)
        # little sparkle answer on the off-beats of the last intro bar
        if i == 3:
            for beat, note in [(2.5, "C#6"), (3.0, "E6"), (3.5, "C#6")]:
                mix.add("sparkle", i_bell(note, 0.7), base + beat, gain=0.34, pan=0.3)
    snare_roll(mix, "drums", 15.0, 1.0, steps=8, gain=0.34, g0=0.25, g1=1.0)
    build_rise(mix, 14.0, 2.0, gain=0.30)

    # -------- A: bars 4-11 (E B C#m A | E B A B) — the main hook
    for i, ch in enumerate(MENU_A_CHORDS):
        bar = 4 + i
        base = bar * 4.0
        _menu_drums_bar(mix, bar, energy=1.0, fill=("short" if i == 7 else ""),
                        crash=(i == 0))
        for k in range(4):
            kicks.append(base + k)
        _menu_bass_bar(mix, bar, ch)
        _menu_pad_bar(mix, bar, ch, cutoff=2400.0)
        _menu_arp_bar(mix, bar, ch, gain=0.34, bright=0.7)
        _menu_comp_bar(mix, bar, ch, gain=0.8, pattern=0)
        _menu_sparkle_bar(mix, bar, ch, gain=0.45)
    play_phrase(mix, "lead", i_chip, MENU_A_MELODY, 16.0, gain=0.86, duty=0.25)
    # brass power layer enters at the second half of A (bars 8-11) to lift into B
    play_phrase(mix, "brass", i_brass, [p for p in MENU_A_MELODY if p[0] >= 16.0], 16.0,
                gain=0.34, bright=0.75)

    # -------- B: bars 12-19 (C#m A E B | C#m A F#m B) — lift
    for i, ch in enumerate(MENU_B_CHORDS):
        bar = 12 + i
        base = bar * 4.0
        _menu_drums_bar(mix, bar, energy=1.04, open_hat=0.32, fill=("roll" if i == 7 else ""),
                        crash=(i == 0))
        for k in range(4):
            kicks.append(base + k)
        _menu_bass_bar(mix, bar, ch, gain=1.0)
        _menu_pad_bar(mix, bar, ch, cutoff=3000.0, gain=1.05)
        _menu_arp_bar(mix, bar, ch, gain=0.42, bright=0.85)
        _menu_comp_bar(mix, bar, ch, gain=0.9, pattern=1)
        _menu_sparkle_bar(mix, bar, ch, gain=0.6)
    play_phrase(mix, "lead", i_chip, MENU_B_MELODY, 48.0, gain=0.88, duty=0.25, octave=0.14)
    play_phrase(mix, "brass", i_brass, [(b + 12.0, n, d, v) for b, n, d, v in MENU_B_MELODY[::2]], 48.0,
                gain=0.32, bright=0.85)

    # -------- A': bars 20-27 — hook returns bigger
    for i, ch in enumerate(MENU_A_CHORDS):
        bar = 20 + i
        base = bar * 4.0
        _menu_drums_bar(mix, bar, energy=1.06, open_hat=0.32, fill=("roll" if i == 7 else ""),
                        crash=(i == 0))
        for k in range(4):
            kicks.append(base + k)
        _menu_bass_bar(mix, bar, ch, gain=1.0)
        _menu_pad_bar(mix, bar, ch, cutoff=2700.0, gain=1.05)
        _menu_arp_bar(mix, bar, ch, gain=0.38, bright=0.8)
        _menu_comp_bar(mix, bar, ch, gain=0.95, pattern=(0 if i % 2 == 0 else 1))
        _menu_sparkle_bar(mix, bar, ch, gain=0.65)
    play_phrase(mix, "lead", i_chip, MENU_A_MELODY, 80.0, gain=0.9, duty=0.25, octave=0.16)
    play_phrase(mix, "brass", i_brass, [(b + 80.0, n, d, v) for b, n, d, v in MENU_A_MELODY],
                80.0, gain=0.36, bright=0.85, low_octave=0.18)

    # -------- B': bars 28-31 (C#m A F#m B) — final sprint + turnaround into intro
    for i, ch in enumerate(MENU_B2_CHORDS):
        bar = 28 + i
        base = bar * 4.0
        _menu_drums_bar(mix, bar, energy=1.08, open_hat=0.32, fill=("big" if i == 3 else ""),
                        crash=(i == 0))
        for k in range(4):
            kicks.append(base + k)
        _menu_bass_bar(mix, bar, ch, gain=1.0)
        _menu_pad_bar(mix, bar, ch, cutoff=3000.0, gain=1.05)
        _menu_arp_bar(mix, bar, ch, gain=0.44, bright=0.9)
        _menu_comp_bar(mix, bar, ch, gain=0.95, pattern=1)
        _menu_sparkle_bar(mix, bar, ch, gain=0.65)
    play_phrase(mix, "lead", i_chip, MENU_B2_MELODY, 112.0, gain=0.9, duty=0.25, octave=0.18)
    play_phrase(mix, "brass", i_brass, [(b + 112.0, n, d, v) for b, n, d, v in MENU_B2_MELODY[::2]],
                112.0, gain=0.38, bright=0.9, low_octave=0.2)
    # bell arpeggio climbing into the loop point (last beat)
    for i, note in enumerate(["B5", "D#6", "F#6", "B6"]):
        mix.add("sparkle", i_bell(note, 0.6), 127.0 + i * 0.25, gain=0.32 + 0.03 * i, pan=-0.3 + 0.2 * i)

    mix.duck("pad", kicks, depth=0.34, tau_beats=0.16)
    mix.duck("arp", kicks, depth=0.18, tau_beats=0.13)
    mix.duck("brass", kicks, depth=0.14, tau_beats=0.13)

    specs = {
        "drums":   {"gain": 0.70},
        "bass":    {"gain": 0.72},
        "pad":     {"gain": 0.42, "reverb": (0.10, 1.4, 0.015)},
        "arp":     {"gain": 1.85, "delay": (0.375, 0.36, 0.22), "reverb": (0.10, 1.3, 0.015)},
        "comp":    {"gain": 1.95, "reverb": (0.06, 0.9, 0.01)},
        "lead":    {"gain": 0.62, "delay": (0.375, 0.30, 0.17), "reverb": (0.10, 1.5, 0.02)},
        "brass":   {"gain": 0.95, "delay": (0.5, 0.22, 0.10), "reverb": (0.12, 1.6, 0.02)},
        "sparkle": {"gain": 1.20, "delay": (0.5, 0.35, 0.24), "reverb": (0.18, 1.8, 0.025)},
        "fx":      {"gain": 0.55, "reverb": (0.08, 1.4, 0.01)},
    }
    return mix, specs


# =========================================================================== TRACK 2 — GAME
# "Conveyor Groove" — A minor / C major, 112 BPM, 32 bars (68.57 s).
# Bouncy factory-funk house: four-on-the-floor + claps, rubbery synth bass, clav stabs,
# factory clanks and cowbell, floor-arp, with a rounder chip lead. A1 (8) B1 (8) A2 (8) C (4) B2 (4).

GAME_BPM = 112.0
GAME_BARS = 32

GAME_CHORDS = {
    "Am": [57, 60, 64, 67],   # A3 C4 E4 G4 (Am7)
    "F":  [53, 57, 60, 64],   # F3 A3 C4 E4 (Fmaj7)
    "C":  [48, 52, 55, 59],   # C3 E3 G3 B3 (Cmaj7)
    "G":  [55, 59, 62, 67],   # G3 B3 D4 G4 (G)
}
GAME_ROOTS = {"Am": 33, "F": 29, "C": 36, "G": 31}  # A1 F1 C2 G1

GAME_A_CHORDS = ["Am", "F", "C", "G", "Am", "F", "C", "G"]
GAME_B2_CHORDS = ["F", "G", "Am", "G"]

GAME_PHRASE_1 = [
    (0.0, "E5", .5, .95), (0.5, "G5", .5, .9), (1.0, "A5", .75, 1.0), (1.75, "G5", .25, .85),
    (2.0, "E5", .5, .9), (2.5, "D5", .5, .85), (3.0, "E5", .5, .9), (3.5, "D5", .5, .85),
    (4.0, "C5", .5, .95), (4.5, "E5", .5, .9), (5.0, "F5", .5, .95), (5.5, "A5", .5, 1.0),
    (6.0, "G5", .75, 1.0), (6.75, "E5", .25, .85), (7.0, "C5", .5, .9), (7.5, "D5", .5, .85),
    (8.0, "E5", .5, .95), (8.5, "G5", .5, .9), (9.0, "B5", .5, 1.0), (9.5, "G5", .5, .9),
    (10.0, "E5", .5, .9), (10.5, "G5", .5, .9), (11.0, "A5", .75, 1.0), (11.75, "G5", .25, .85),
    (12.0, "D5", .5, .95), (12.5, "G5", .5, .9), (13.0, "B5", .5, 1.0), (13.5, "A5", .5, .9),
    (14.0, "G5", .5, .95), (14.5, "E5", .5, .9), (15.0, "D5", .5, .9), (15.5, "E5", .5, .9),
]

GAME_PHRASE_2 = [
    (0.0, "A5", .5, 1.0), (0.5, "G5", .5, .9), (1.0, "E5", .5, .95), (1.5, "G5", .5, .9),
    (2.0, "A5", .5, .95), (2.5, "C6", .75, 1.0), (3.25, "B5", .25, .85), (3.5, "A5", .5, .9),
    (4.0, "A5", .75, 1.0), (4.75, "G5", .25, .85), (5.0, "F5", .5, .95), (5.5, "E5", .5, .9),
    (6.0, "C5", .5, .9), (6.5, "E5", .5, .9), (7.0, "F5", .5, .9), (7.5, "G5", .5, .95),
    (8.0, "E5", 1.0, 1.0), (9.0, "G5", .5, .9), (9.5, "B5", .5, 1.0), (10.0, "C6", .75, 1.0),
    (10.75, "B5", .25, .85), (11.0, "G5", .5, .9), (11.5, "E5", .5, .9),
    (12.0, "D5", .5, .95), (12.5, "G5", .5, .9), (13.0, "B5", .5, 1.0), (13.5, "A5", .5, .9),
    (14.0, "G5", .5, .95), (14.5, "E5", .5, .9), (15.0, "D5", .75, .95), (15.75, "G5", .25, .85),
]

GAME_B2_MELODY = [
    (0.0, "A5", .5, 1.0), (0.5, "G5", .5, .9), (1.0, "F5", .5, .95), (1.5, "A5", .5, .9),
    (2.0, "C6", .75, 1.0), (2.75, "A5", .25, .85), (3.0, "G5", .5, .9), (3.5, "F5", .5, .9),
    (4.0, "G5", .5, .95), (4.5, "A5", .5, .9), (5.0, "B5", .5, 1.0), (5.5, "A5", .5, .9),
    (6.0, "B5", .75, 1.0), (6.75, "A5", .25, .85), (7.0, "G5", .5, .9), (7.5, "D5", .5, .85),
    (8.0, "E5", .5, .95), (8.5, "A5", .5, .9), (9.0, "C6", .5, 1.0), (9.5, "B5", .5, .9),
    (10.0, "A5", .5, .95), (10.5, "G5", .5, .9), (11.0, "E5", .5, .9), (11.5, "G5", .5, .9),
    (12.0, "D5", .5, .95), (12.5, "G5", .5, .9), (13.0, "B5", .5, 1.0), (13.5, "A5", .5, .9),
    (14.0, "G5", .5, .95), (14.5, "D5", .5, .9), (15.0, "E5", .5, .9), (15.5, "D5", .5, .85),
]

GAME_BASS_A = [(0, "R", .40), (1, "R", .16), (3, "R", .20), (6, "O", .20), (8, "R", .40),
               (10, "R", .20), (11, "O", .20), (13, "F", .20), (14, "O", .20)]
GAME_BASS_B = [(0, "R", .40), (2, "R", .20), (3, "R", .20), (4, "O", .20), (6, "R", .20),
               (7, "F", .20), (8, "R", .40), (10, "R", .20), (11, "R", .20), (12, "O", .20),
               (14, "F", .20), (15, "O", .20)]


def _game_bass_bar(mix: Mix, bar: int, chord: str, *, gain: float = 1.0, pattern: int = 0,
                   sparse: bool = False) -> None:
    root = GAME_ROOTS[chord]
    interval = {"R": 0, "O": 12, "F": 7}
    if sparse:
        pat = [(0, "R", .85), (1.5, "R", .3), (2.5, "O", .3), (4, "R", .85), (5.5, "R", .3),
               (6.5, "F", .3), (8, "R", .85), (9.5, "R", .3), (10.5, "O", .3), (12, "R", .85),
               (13.5, "O", .3), (14.5, "F", .3)]
    else:
        pat = GAME_BASS_A if pattern == 0 else GAME_BASS_B
    for step, kind, dur in pat:
        mix.add("bass", i_bass(root + interval[kind], dur * mix.beat, bright=0.68, drive=2.0),
                bar * 4.0 + step * 0.25, gain=gain * (1.0 if dur > 0.3 else 0.76))


def _game_drums_bar(mix: Mix, bar: int, *, energy: float = 1.0, open_hat: float = 0.25,
                    clank: bool = True, cowbell: bool = True, shaker: bool = True,
                    fill: str = "", crash: bool = False) -> None:
    base = bar * 4.0
    for k in range(4):
        mix.add("drums", d_kick(freq=47.0, decay=0.12), base + k, gain=0.90 * energy)
    for k in (1, 3):
        mix.add("drums", d_clap(), base + k, gain=0.56 * energy)
    for k in range(16):
        g = (0.25, 0.12, 0.35, 0.13)[k % 4] * energy
        mix.add("drums", d_hat(), base + k * 0.25, gain=g, pan=-0.2)
        if shaker and k % 2 == 1:
            mix.add("drums", d_shaker(), base + k * 0.25, gain=0.13 * energy, pan=0.42)
    for k in (0.5, 1.5, 2.5, 3.5):
        mix.add("drums", d_openhat(), base + k, gain=open_hat * energy, pan=-0.2)
    if cowbell:
        for k in (0.75, 1.5, 2.75, 3.5):
            mix.add("drums", d_cowbell(), base + k, gain=0.17 * energy, pan=0.3)
    if clank:
        for k in (1.25, 3.25):
            mix.add("drums", d_clank(), base + k, gain=0.15 * energy, pan=0.48 if k < 2 else -0.42)
    if crash:
        mix.add("fx", d_crash(), base, gain=0.30)
    if fill == "short":
        mix.add("drums", d_snare(), base + 3.5, gain=0.34)
        mix.add("drums", d_snare(), base + 3.75, gain=0.42)
    elif fill == "roll":
        snare_roll(mix, "drums", base + 3.0, 1.0, steps=8, gain=0.40, g0=0.3, g1=1.0)
        for i, (note, g) in enumerate([(150, .25), (120, .3), (100, .34)]):
            mix.add("drums", d_tom(note), base + 3.6 + i * 0.12, gain=g, pan=-0.3 + 0.3 * i)


def _game_comp_bar(mix: Mix, bar: int, chord: str, *, gain: float = 1.0, variation: int = 0) -> None:
    c = GAME_CHORDS[chord]
    hits_a = [(0.5, .62, .26), (0.75, .42, .15), (1.5, .66, .24), (2.5, .62, .24),
              (2.75, .42, .15), (3.5, .64, .24)]
    hits_b = [(0.0, .5, .18), (0.75, .5, .18), (1.5, .66, .22), (1.75, .4, .14),
              (2.5, .6, .22), (3.25, .46, .16), (3.75, .42, .14)]
    hits = hits_a if variation == 0 else hits_b
    for beat, vel, dur in hits:
        for j, note in enumerate((c[1], c[2], c[3])):
            mix.add("comp", i_clav(note, dur, bright=0.72), bar * 4.0 + beat,
                    gain=gain * vel * 0.55, pan=(-0.3, 0.3, 0.0)[j])


def _game_arp_bar(mix: Mix, bar: int, chord: str, *, gain: float = 0.45, bright: float = 0.65,
                  wave: str = "saw", pattern: int = 0) -> None:
    c = GAME_CHORDS[chord]
    notes = [n + 12 for n in c] + [c[0] + 24, c[1] + 24]
    # weaving 16th pattern (two octaves, up-and-over)
    seq = [notes[0], notes[1], notes[2], notes[3], notes[4], notes[3], notes[2], notes[1],
           notes[0], notes[2], notes[1], notes[3], notes[2], notes[4], notes[3], notes[2]]
    if pattern == 1:
        seq = [notes[0], notes[2], notes[1], notes[3], notes[2], notes[4], notes[3], notes[5],
               notes[4], notes[3], notes[2], notes[4], notes[3], notes[2], notes[1], notes[2]]
    base = bar * 4.0
    for i, note in enumerate(seq):
        mix.add("arp", i_pluck(note, 0.21 * mix.beat, wave=wave, bright=bright + (0.12 if i % 4 == 2 else 0.0)),
                base + i * 0.25, gain=gain * (0.9 if i % 4 else 1.0), pan=0.38 * math.sin(i * 1.1 + bar))


def _game_pad_bar(mix: Mix, bar: int, chord: str, *, cutoff: float = 1800.0, gain: float = 1.0) -> None:
    mix.add("pad", i_pad(GAME_CHORDS[chord], mix.bar * 0.98, cutoff=cutoff, attack=0.07, release=0.26,
                         gain=gain), bar * 4.0)


def _game_stabs_bar(mix: Mix, bar: int, chord: str, *, gain: float = 1.0, pattern: int = 0) -> None:
    c = GAME_CHORDS[chord]
    hits = [(0.0, .85), (2.5, .7)] if pattern == 0 else [(0.75, .65), (1.5, .75), (3.25, .6)]
    for beat, vel in hits:
        for j, note in enumerate((c[1] + 12, c[2] + 12, c[3] + 12)):
            mix.add("stabs", i_brass(note, 0.20 * mix.beat, bright=0.8), bar * 4.0 + beat,
                    gain=gain * vel * 0.45, pan=(-0.32, 0.0, 0.32)[j])


def build_game() -> tuple[Mix, dict]:
    mix = Mix(GAME_BPM, GAME_BARS)
    kicks: list[float] = []

    def drums(bar: int, **kw) -> None:
        _game_drums_bar(mix, bar, **kw)
        for k in range(4):
            kicks.append(bar * 4.0 + k)

    # -------- A1: bars 0-7 — groove establishes, full hook at a relaxed level
    for i, ch in enumerate(GAME_A_CHORDS):
        bar = i
        drums(bar, energy=0.98, open_hat=0.22, fill=("short" if i == 7 else ""), crash=(i == 0))
        _game_bass_bar(mix, bar, ch, gain=0.95, pattern=(0 if i % 2 == 0 else 1))
        _game_pad_bar(mix, bar, ch, cutoff=1700.0, gain=0.95)
        _game_comp_bar(mix, bar, ch, gain=0.85, variation=(i % 4 >= 2))
        _game_arp_bar(mix, bar, ch, gain=0.27, bright=0.55, wave="pulse", pattern=0)
    play_phrase(mix, "lead", i_soft_chip, GAME_PHRASE_1, 0.0, gain=0.74)
    play_phrase(mix, "lead", i_soft_chip, GAME_PHRASE_2, 16.0, gain=0.58)

    # -------- B1: bars 8-15 — fuller, brighter, stabs and sparkle
    for i, ch in enumerate(GAME_A_CHORDS):
        bar = 8 + i
        drums(bar, energy=1.04, open_hat=0.28, fill=("roll" if i == 7 else ""), crash=(i == 0))
        _game_bass_bar(mix, bar, ch, gain=1.0, pattern=(1 if i % 2 == 0 else 0))
        _game_pad_bar(mix, bar, ch, cutoff=2300.0, gain=1.0)
        _game_comp_bar(mix, bar, ch, gain=0.95, variation=(i % 4 < 2))
        _game_arp_bar(mix, bar, ch, gain=0.40, bright=0.72, wave="saw", pattern=(i % 2))
        _game_stabs_bar(mix, bar, ch, gain=0.52, pattern=0)
    play_phrase(mix, "lead", i_soft_chip, GAME_PHRASE_1, 32.0, gain=0.76, octave=0.12)
    play_phrase(mix, "lead", i_soft_chip, GAME_PHRASE_2, 48.0, gain=0.78, octave=0.12)
    # glassy octave answers at phrase ends
    for beat, note in [(14.5, "G5"), (15.0, "B5"), (15.5, "D6"), (62.5, "D6"), (63.0, "B5"), (63.5, "G5")]:
        mix.add("sparkle", i_bell(note, 0.8), beat, gain=0.25)

    # -------- A2: bars 16-23 — hook + extra layers and counter bells
    for i, ch in enumerate(GAME_A_CHORDS):
        bar = 16 + i
        drums(bar, energy=1.05, open_hat=0.28, fill=("short" if i == 7 else ""), crash=(i == 0))
        _game_bass_bar(mix, bar, ch, gain=1.0, pattern=(0 if i % 2 == 0 else 1))
        _game_pad_bar(mix, bar, ch, cutoff=2200.0, gain=1.0)
        _game_comp_bar(mix, bar, ch, gain=1.0, variation=(i % 4 >= 2))
        _game_arp_bar(mix, bar, ch, gain=0.34, bright=0.68, wave="pulse", pattern=1)
        _game_stabs_bar(mix, bar, ch, gain=0.46, pattern=1)
        c = GAME_CHORDS[ch]
        for beat, note in [(1.5, c[2] + 24), (3.25, c[3] + 24)]:
            mix.add("sparkle", i_bell(note, 0.7), bar * 4.0 + beat, gain=0.20, pan=0.3 if beat < 2 else -0.3)
    play_phrase(mix, "lead", i_soft_chip, GAME_PHRASE_1, 64.0, gain=0.78, octave=0.16)
    play_phrase(mix, "lead", i_soft_chip, GAME_PHRASE_2, 80.0, gain=0.80, octave=0.16)
    play_phrase(mix, "brass", i_brass, [(b + 64.0, n, d, v * 0.9) for b, n, d, v in GAME_PHRASE_1[::3]],
                64.0, gain=0.30, bright=0.7)

    # -------- C: bars 24-27 — half-time breakdown (F G Am G), pad/arp front and centre, riser out
    for i, ch in enumerate(GAME_B2_CHORDS):
        bar = 24 + i
        base = bar * 4.0
        # half-time drums: kick on 0 and 2, clap on 1 and 3, 8th hats, shaker 16ths
        for k in (0, 2):
            mix.add("drums", d_kick(freq=47.0, decay=0.14), base + k, gain=0.86)
            kicks.append(base + k)
        for k in (1, 3):
            mix.add("drums", d_clap(), base + k, gain=0.58)
        for k in range(8):
            mix.add("drums", d_hat(), base + k * 0.5, gain=(0.22 if k % 2 == 0 else 0.30), pan=-0.2)
        for k in range(16):
            mix.add("drums", d_shaker(), base + k * 0.25, gain=(0.09 if k % 2 == 0 else 0.16), pan=0.42)
        for beat in (0.75, 2.75):
            mix.add("drums", d_clank(), base + beat, gain=0.14, pan=0.3)
        _game_bass_bar(mix, bar, ch, gain=0.92, sparse=True)
        _game_pad_bar(mix, bar, ch, cutoff=2500.0, gain=1.18)
        _game_arp_bar(mix, bar, ch, gain=0.58, bright=0.82, wave="pulse", pattern=(i % 2))
        _game_comp_bar(mix, bar, ch, gain=0.55, variation=1)
        c = GAME_CHORDS[ch]
        for beat, note in [(0.0, c[3] + 24), (1.5, c[2] + 24), (2.5, c[1] + 24), (3.5, c[2] + 24)]:
            mix.add("sparkle", i_bell(note, 1.0), base + beat, gain=0.28, pan=0.35 * math.sin(beat * 2))
    build_rise(mix, 104.0, 8.0, gain=0.50)
    snare_roll(mix, "drums", 110.0, 2.0, steps=12, gain=0.42, g0=0.25, g1=1.0)

    # -------- B2: bars 28-31 — full band returns (F G Am G) with the bridge melody
    for i, ch in enumerate(GAME_B2_CHORDS):
        bar = 28 + i
        drums(bar, energy=1.07, open_hat=0.28, fill=("roll" if i == 3 else ""), crash=(i == 0))
        _game_bass_bar(mix, bar, ch, gain=1.0, pattern=(1 if i % 2 == 0 else 0))
        _game_pad_bar(mix, bar, ch, cutoff=2400.0, gain=1.0)
        _game_arp_bar(mix, bar, ch, gain=0.42, bright=0.78, wave="saw", pattern=i % 2)
        _game_comp_bar(mix, bar, ch, gain=1.0, variation=(i % 2))
        _game_stabs_bar(mix, bar, ch, gain=0.56, pattern=(0 if i % 2 == 0 else 1))
    play_phrase(mix, "lead", i_soft_chip, GAME_B2_MELODY, 112.0, gain=0.80, octave=0.16)
    play_phrase(mix, "brass", i_brass, [(b + 112.0, n, d, v * 0.9) for b, n, d, v in GAME_B2_MELODY[::3]],
                112.0, gain=0.32, bright=0.8)

    mix.duck("pad", kicks, depth=0.38, tau_beats=0.17)
    mix.duck("comp", kicks, depth=0.24, tau_beats=0.12)
    mix.duck("arp", kicks, depth=0.28, tau_beats=0.12)
    mix.duck("stabs", kicks, depth=0.22, tau_beats=0.12)

    specs = {
        "drums":   {"gain": 0.88},
        "bass":    {"gain": 0.86},
        "pad":     {"gain": 0.30, "reverb": (0.10, 1.3, 0.015)},
        "comp":    {"gain": 1.90, "delay": (0.5, 0.22, 0.10), "reverb": (0.07, 1.0, 0.01)},
        "arp":     {"gain": 1.95, "delay": (0.5, 0.34, 0.20), "reverb": (0.10, 1.2, 0.015)},
        "stabs":   {"gain": 2.40, "delay": (0.75, 0.18, 0.08), "reverb": (0.12, 1.4, 0.02)},
        "lead":    {"gain": 0.55, "delay": (0.75, 0.30, 0.18), "reverb": (0.10, 1.4, 0.02)},
        "brass":   {"gain": 3.00, "reverb": (0.10, 1.4, 0.02)},
        "sparkle": {"gain": 2.40, "delay": (0.75, 0.32, 0.22), "reverb": (0.18, 1.7, 0.025)},
        "fx":      {"gain": 0.70, "reverb": (0.10, 1.6, 0.01)},
    }
    return mix, specs


# =========================================================================== TRACK 3 — COMPLETE
# "Factory Hero Fanfare" — E major, 144 BPM, 16 bars (26.67 s).
# A supercharged reprise of the Numberworks theme: chip + brass lead in octaves, bells,
# four-on-the-floor with rolls, big chords, crash on every section.

FINISH_BPM = 144.0
FINISH_BARS = 16
FINISH_CHORDS = MENU_A_CHORDS + MENU_B_CHORDS  # E B C#m A E B A B | C#m A E B C#m A F#m B


def _finish_bass_bar(mix: Mix, bar: int, chord: str, *, gain: float = 1.0) -> None:
    root = MENU_ROOTS[chord]
    interval = {"R": 0, "O": 12, "F": 7}
    pat = [(0, "R", .46), (2, "R", .22), (3, "R", .22), (4, "O", .22), (6, "R", .22), (7, "R", .22),
           (8, "R", .46), (10, "R", .22), (11, "R", .22), (12, "O", .22), (13, "F", .22),
           (14, "O", .22), (15, "R", .22)]
    for step, kind, dur in pat:
        mix.add("bass", i_bass(root + interval[kind], dur * mix.beat, bright=0.72, drive=2.0),
                bar * 4.0 + step * 0.25, gain=gain * (1.0 if dur > 0.3 else 0.86))


def build_complete() -> tuple[Mix, dict]:
    mix = Mix(FINISH_BPM, FINISH_BARS)
    kicks: list[float] = []

    for i, ch in enumerate(FINISH_CHORDS):
        bar = i
        base = bar * 4.0
        energy = 1.0 if i < 8 else 1.05
        # drums
        for k in range(4):
            mix.add("drums", d_kick(freq=49.0, punch=125.0, decay=0.115), base + k, gain=0.92 * energy)
            kicks.append(base + k)
        for k in (1, 3):
            mix.add("drums", d_clap(), base + k, gain=0.58 * energy)
            mix.add("drums", d_snare(), base + k, gain=0.16 * energy, pan=0.15)
        for k in range(16):
            g = (0.25, 0.12, 0.36, 0.13)[k % 4] * energy
            mix.add("drums", d_hat(), base + k * 0.25, gain=g, pan=-0.2)
        for k in (0.5, 1.5, 2.5, 3.5):
            mix.add("drums", d_openhat(), base + k, gain=0.27 * energy, pan=-0.2)
        for k in (1.5, 3.25):
            mix.add("drums", d_clank(), base + k, gain=0.14 * energy, pan=0.4 if k < 2 else -0.35)
        if i in (0, 4, 8, 12):
            mix.add("fx", d_crash(), base, gain=0.34)
        if i in (3, 7, 11, 15):
            snare_roll(mix, "drums", base + 3.0, 1.0, steps=8, gain=0.42, g0=0.3, g1=1.0)
            if i in (7, 15):
                for j, (note, g) in enumerate([(40, .3), (35, .34), (30, .38)]):
                    mix.add("drums", d_tom(note), base + 3.7 + j * 0.1, gain=g, pan=-0.3 + 0.3 * j)
        # bass + pad
        _finish_bass_bar(mix, bar, ch, gain=0.98)
        c = MENU_CHORDS[ch]
        mix.add("pad", i_pad(c, mix.bar * 0.98, cutoff=3000.0, attack=0.05, release=0.22, gain=1.05), base)
        # offbeat brass stabs on every chord
        for beat, vel in [(0.5, .62), (1.5, .52), (2.5, .64), (3.5, .56)]:
            for j, note in enumerate((c[1], c[2], c[3])):
                mix.add("stabs", i_brass(note, 0.17 * mix.beat, bright=0.9), base + beat,
                        gain=vel * 0.52, pan=(-0.3, 0.0, 0.3)[j])
        # arpeggio / sparkle
        notes = [n + 12 for n in c]
        top = notes[3] + 12
        seq = [notes[0], notes[1], notes[2], notes[3], top, notes[3], notes[2], notes[1],
               notes[0], notes[1], notes[2], notes[3], top, notes[3], notes[2], notes[1]]
        for j, note in enumerate(seq):
            mix.add("arp", i_pluck(note, 0.21 * mix.beat, wave="pulse", bright=0.82 + (0.1 if j % 4 == 3 else 0.0)),
                    base + j * 0.25, gain=0.38 * (0.9 if j % 4 else 1.0), pan=0.36 * math.sin(j * 0.95))
        for beat, note, g in [(0.5, c[1] + 24, .42), (1.5, c[2] + 24, .36), (2.5, c[3] + 24, .48),
                              (3.0, c[2] + 24, .34), (3.5, c[1] + 24, .38)]:
            mix.add("sparkle", i_bell(note, 0.8, bright=1.0), base + beat, gain=g * 0.62,
                    pan=0.45 * math.sin(beat * 2.5 + bar))

    # -------- Lead: first 8 bars = main theme (chip + brass octave doubling)
    play_phrase(mix, "lead", i_chip, MENU_A_MELODY, 0.0, gain=0.88, duty=0.25, octave=0.16)
    play_phrase(mix, "brass", i_brass, MENU_A_MELODY, 0.0, gain=0.42, bright=0.95, low_octave=0.18)
    # -------- bars 8-15 = lift theme, full power
    play_phrase(mix, "lead", i_chip, MENU_B_MELODY, 32.0, gain=0.9, duty=0.25, octave=0.2)
    play_phrase(mix, "brass", i_brass, MENU_B_MELODY, 32.0, gain=0.44, bright=1.0, low_octave=0.2)
    # bell token at the very top (bright 'ding-ding!' pickup) and at the loop seam
    for j, note in enumerate(["E5", "G#5", "B5", "E6", "B5", "G#5", "E6"]):
        mix.add("sparkle", i_bell(note, 0.7, bright=1.0), 0.0 + j * 0.125, gain=0.40 - 0.02 * (j % 2),
                pan=-0.3 + 0.1 * j)
    for j, note in enumerate(["B5", "D#6", "F#6", "B6"]):
        mix.add("sparkle", i_bell(note, 0.65, bright=1.0), 63.0 + j * 0.25, gain=0.32 + 0.03 * j,
                pan=-0.3 + 0.2 * j)

    mix.duck("pad", kicks, depth=0.36, tau_beats=0.16)
    mix.duck("arp", kicks, depth=0.22, tau_beats=0.12)
    mix.duck("stabs", kicks, depth=0.20, tau_beats=0.12)
    mix.duck("brass", kicks, depth=0.12, tau_beats=0.12)

    specs = {
        "drums":   {"gain": 0.75},
        "bass":    {"gain": 0.62},
        "pad":     {"gain": 0.34, "reverb": (0.10, 1.3, 0.015)},
        "arp":     {"gain": 1.62, "delay": (0.375, 0.34, 0.20), "reverb": (0.10, 1.2, 0.015)},
        "stabs":   {"gain": 0.95, "reverb": (0.10, 1.2, 0.015)},
        "lead":    {"gain": 0.55, "delay": (0.375, 0.30, 0.18), "reverb": (0.10, 1.5, 0.02)},
        "brass":   {"gain": 0.62, "delay": (0.5, 0.22, 0.10), "reverb": (0.12, 1.6, 0.02)},
        "sparkle": {"gain": 0.93, "delay": (0.5, 0.34, 0.24), "reverb": (0.18, 1.8, 0.025)},
        "fx":      {"gain": 0.62, "reverb": (0.10, 1.6, 0.01)},
    }
    return mix, specs


# =========================================================================== mastering / output


TRACKS = {
    "menu": {
        "title": "Press Start, Make It Count!",
        "builder": build_menu,
        "file": "music_menu.ogg",
        "lufs": -12.0,
        "peak": 0.86,
    },
    "game": {
        "title": "Conveyor Groove",
        "builder": build_game,
        "file": "music_game.ogg",
        "lufs": -12.5,
        "peak": 0.86,
    },
    "complete": {
        "title": "Factory Hero Fanfare",
        "builder": build_complete,
        "file": "music_complete.ogg",
        "lufs": -11.5,
        "peak": 0.86,
    },
}


def measure_loudness(path: Path) -> tuple[float, float | None]:
    """Return (integrated LUFS, true peak dBTP) via ffmpeg's ebur128."""
    res = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-filter:a", "ebur128=peak=true", "-f", "null", "-"],
        capture_output=True, text=True, check=True,
    )
    txt = res.stderr
    lufs = None
    tp = None
    mm = re.findall(r"I:\s+(-?\d+(?:\.\d+)?)\s+LUFS", txt)
    if mm:
        lufs = float(mm[-1])
    mm = re.findall(r"Peak:\s+(-?\d+(?:\.\d+)?)\s+dBFS", txt)
    if mm:
        tp = float(mm[-1])
    return (lufs if lufs is not None else float("nan")), tp


def encode_ogg(wav: Path, ogg: Path, extra_filter: str | None = None) -> None:
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(wav)]
    if extra_filter:
        cmd += ["-af", extra_filter]
    cmd += ["-c:a", "libvorbis", "-q:a", "5", "-ar", str(SR), "-map_metadata", "-1", str(ogg)]
    subprocess.run(cmd, check=True)


def _soft_master(raw: np.ndarray, ceiling: float, peak: float) -> np.ndarray:
    """Soft-clip peaks above `ceiling` (tape-style tanh knee), then peak-normalise."""
    x = ceiling * np.tanh(raw / ceiling) if math.isfinite(ceiling) else raw
    pk = float(np.max(np.abs(x))) or 1.0
    return x * (peak / pk)


def master_track(key: str, mix: Mix, specs: dict, wav_dir: Path, keep_wav: bool) -> None:
    cfg = TRACKS[key]
    out_ogg = AUDIO_DIR / cfg["file"]
    out_wav = wav_dir / (key + ".wav")
    probe_wav = wav_dir / (key + "_probe.wav")
    probe_ogg = wav_dir / (key + "_probe.ogg")
    raw = mix.finish(specs)
    target = float(cfg["lufs"])
    peak = float(cfg["peak"])

    # Find the gentlest tanh "ceiling" whose peak-normalised master reaches the target LUFS.
    # (No ceiling = only peak normalised; a low ceiling = more loudness from soft clipping.)
    def loudness_for(ceiling: float) -> tuple[float, float | None, float]:
        y = _soft_master(raw, ceiling, peak)
        wavfile.write(probe_wav, SR, y.astype(np.float32))
        encode_ogg(probe_wav, probe_ogg)
        l, tp_ = measure_loudness(probe_ogg)
        return l, tp_, float(np.max(np.abs(y)))

    hi = 24.0   # almost no clipping (quietest at fixed peak)
    lo = 0.45   # heavy soft-clip (loudest)
    l_hi, tp_hi, _ = loudness_for(hi)
    l_lo, tp_lo, _ = loudness_for(lo)
    if l_hi >= target - 0.08:
        # raw master is already loud enough: just scale it down to the target
        gain = 10.0 ** ((target - l_hi) / 20.0)
        best = _soft_master(raw, hi, peak) * gain
        ceiling_used = None
    elif l_lo <= target:
        best = _soft_master(raw, lo, peak)
        ceiling_used = lo
    else:
        a, b = lo, hi
        best = _soft_master(raw, hi, peak)
        ceiling_used = hi
        for _ in range(7):
            mid = math.sqrt(a * b)
            y = _soft_master(raw, mid, peak)
            wavfile.write(probe_wav, SR, y.astype(np.float32))
            encode_ogg(probe_wav, probe_ogg)
            l, tp_ = measure_loudness(probe_ogg)
            best = y
            ceiling_used = mid
            if l > target:
                a = mid       # too loud (too much clip) -> raise ceiling
            else:
                b = mid       # too quiet -> lower ceiling
        # final = midpoint of the bracket, re-rendered once
        ceiling_used = math.sqrt(a * b)
        best = _soft_master(raw, ceiling_used, peak)

    wavfile.write(out_wav, SR, best.astype(np.float32))
    encode_ogg(out_wav, out_ogg)
    lufs3, tp3 = measure_loudness(out_ogg)
    dur = mix.n / SR
    size = out_ogg.stat().st_size / 1e6
    ceil_txt = "raw" if ceiling_used is None else f"clip ceiling {ceiling_used:.2f}"
    print(f"  -> {cfg['file']}: {dur:.2f}s, {size:.2f} MB, {lufs3:.1f} LUFS, "
          f"true peak {tp3 if tp3 is not None else float('nan'):.1f} dBTP ({ceil_txt})")
    if keep_wav:
        keep = AUDIO_DIR.parent.parent / "tools" / "audio" / "preview"
        keep.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(out_wav, keep / (key + ".wav"))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--only", choices=["menu", "game", "complete"], action="append", help="render only these tracks")
    ap.add_argument("--keep-wav", action="store_true", help="also copy wav previews to tools/audio/preview/")
    ap.add_argument("--report", action="store_true", help="print per-bus peak/rms levels")
    args = ap.parse_args()

    if shutil.which("ffmpeg") is None:
        print("ffmpeg not found on PATH", file=sys.stderr)
        return 2
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    keys = args.only or ["menu", "game", "complete"]
    start = time.time()
    with tempfile.TemporaryDirectory(prefix="nw_music_") as td:
        wav_dir = Path(td)
        for key in keys:
            cfg = TRACKS[key]
            print(f"[{key}] {cfg['title']} ...")
            mix, specs = cfg["builder"]()
            if args.report:
                stem_report(mix, specs)
            master_track(key, mix, specs, wav_dir, args.keep_wav)
    print(f"done in {time.time() - start:.1f}s")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
