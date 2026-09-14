#!/usr/bin/env python3
"""Generates assets/audio/*.wav — layered physical foley, stdlib only.

Everything is synthesised from scratch (no samples, nothing to license), but
built the way real foley is layered:

  hit  = transient crack  +  resonant body (modal partials)  +  sub thump
  thud = pitch-dropping sub  +  damped surface tap
  whoosh = band-swept air noise with a swell envelope

Each attacker type gets its own impact voice (metal clang, stone slam, hoof
trample, bright arcana, dark arcana), and every sound runs through a tiny
early-reflection "room" so hits sit in a space instead of dead silence.

The Audio autoload resolves res://assets/audio/<name>.wav by name; missing
files are silent no-ops, so shipping extra names here is always safe.

Format: mono, 16-bit PCM, 44.1 kHz.   Run:  python3 tools/gen_audio.py
"""

import math
import os
import random
import struct
import wave

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   "assets", "audio")


# --- tiny synthesis toolkit -------------------------------------------------

def n_of(seconds):
    return int(seconds * SR)


def silence(n):
    return [0.0] * n


def sine(freq, n, amp=1.0, phase=0.0):
    w = 2.0 * math.pi * freq / SR
    return [amp * math.sin(w * i + phase) for i in range(n)]


def sweep(f0, f1, n, amp=1.0, curve=1.0):
    """Sine with an exponential-ish frequency glide f0 -> f1."""
    out, ph = [], 0.0
    for i in range(n):
        t = (i / max(n - 1, 1)) ** curve
        f = f0 * ((f1 / f0) ** t) if f0 > 0 and f1 > 0 else f0 + (f1 - f0) * t
        ph += 2.0 * math.pi * f / SR
        out.append(amp * math.sin(ph))
    return out


def noise(n, amp=1.0, seed=1):
    rng = random.Random(seed)
    return [amp * (rng.random() * 2.0 - 1.0) for _ in range(n)]


def decay(n, tau):
    k = 1.0 / (SR * tau)
    return [math.exp(-i * k) for i in range(n)]


def attack(n, ms):
    """Linear fade-in over the first `ms` milliseconds (declicks onsets)."""
    a = max(int(SR * ms / 1000.0), 1)
    return [min(i / a, 1.0) for i in range(n)]


def env(sig, *envelopes):
    out = list(sig)
    for e in envelopes:
        out = [s * (e[i] if i < len(e) else 0.0) for i, s in enumerate(out)]
    return out


def lowpass(sig, f0):
    """One-pole LP — the dull 'behind a surface' tone shaper."""
    k = 1.0 - math.exp(-2.0 * math.pi * f0 / SR)
    out, y = [], 0.0
    for s in sig:
        y += k * (s - y)
        out.append(y)
    return out


def highpass(sig, f0):
    lp = lowpass(sig, f0)
    return [s - l for s, l in zip(sig, lp)]


def bandpass(sig, f0, q):
    """RBJ biquad band-pass — the resonant 'body' behind each hit."""
    w0 = 2.0 * math.pi * f0 / SR
    alpha = math.sin(w0) / (2.0 * q)
    b0, b1, b2 = alpha, 0.0, -alpha
    a0, a1, a2 = 1.0 + alpha, -2.0 * math.cos(w0), 1.0 - alpha
    b0, b1, b2 = b0 / a0, b1 / a0, b2 / a0
    a1, a2 = a1 / a0, a2 / a0
    out, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    for x in sig:
        y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, x, y1, y
        out.append(y)
    return out


def mix(*layers):
    n = max(len(l) for l in layers)
    out = [0.0] * n
    for l in layers:
        for i, s in enumerate(l):
            out[i] += s
    return out


def delay_into(sig, ms, gain, n_total):
    d = int(SR * ms / 1000.0)
    out = [0.0] * n_total
    for i, s in enumerate(sig):
        j = i + d
        if j < n_total:
            out[j] = s * gain
    return out


def roomify(sig, mix_amt=0.16):
    """Two decayed early reflections — a hint of the hall around the board."""
    n = len(sig) + n_of(0.09)
    dry = sig + [0.0] * (n - len(sig))
    e1 = delay_into(lowpass(sig, 3200), 23, mix_amt, n)
    e2 = delay_into(lowpass(sig, 1800), 61, mix_amt * 0.6, n)
    return mix(dry, e1, e2)


def saturate(sig, drive=1.6):
    return [math.tanh(s * drive) / math.tanh(drive) for s in sig]


def normalize(sig, peak=0.72):
    m = max(abs(s) for s in sig) or 1.0
    return [s * peak / m for s in sig]


def fade_out(sig, ms=12):
    n = len(sig)
    f = max(int(SR * ms / 1000.0), 1)
    return [s * (min((n - 1 - i) / f, 1.0)) for i, s in enumerate(sig)]


def write(name, sig):
    sig = fade_out(normalize(sig))
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(
            struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in sig))
    print("wrote", path)


# --- foley building blocks ----------------------------------------------------

def modal(f0, ratios, taus, n, seed=7, detune=0.004, amp=1.0):
    """A struck resonant object: decaying partials at the given ratios."""
    rng = random.Random(seed)
    layers = []
    for r, tau in zip(ratios, taus):
        f = f0 * r * (1.0 + rng.uniform(-detune, detune))
        a = amp / (1.0 + 0.7 * ratios.index(r))
        layers.append(env(sine(f, n, a, rng.uniform(0, 6.28)), decay(n, tau)))
    return mix(*layers)


def crack(n_ms=14, bright=2400.0, amp=1.0, seed=3):
    """The first-contact transient: a short bright noise snap."""
    n = n_of(n_ms / 1000.0)
    return env(highpass(noise(n, amp, seed), bright), decay(n, 0.004))


def thump(f0=85.0, f1=45.0, dur=0.16, amp=1.0):
    """Pitch-dropping sub — the weight of the blow."""
    n = n_of(dur)
    return env(sweep(f0, f1, n, amp, 0.6), decay(n, dur * 0.45), attack(n, 1))


def gravel(dur=0.35, taps=9, amp=0.5, seed=11):
    """Falling rubble: sparse little filtered noise taps."""
    rng = random.Random(seed)
    n = n_of(dur)
    out = [0.0] * n
    for t in range(taps):
        start = int(rng.uniform(0.02, dur * 0.9) * SR)
        tap = env(bandpass(noise(n_of(0.03), amp, seed + t),
                           rng.uniform(300, 1400), 2.0), decay(n_of(0.03), 0.01))
        for i, s in enumerate(tap):
            if start + i < n:
                out[start + i] += s
    return out


def whoosh_layer(f_lo, f_hi, dur, amp=1.0, seed=5):
    """Air displaced by a swing: band-swept noise under a swell envelope."""
    n = n_of(dur)
    raw = noise(n, 1.0, seed)
    out = []
    block = max(n // 24, 1)
    for b in range(0, n, block):
        t = b / n
        f = f_lo + (f_hi - f_lo) * math.sin(t * math.pi)
        out.extend(bandpass(raw[b:b + block], f, 1.2))
    swell = [math.sin(min(i / n, 1.0) * math.pi) ** 1.6 for i in range(n)]
    return env(out[:n], swell, [amp] * n)


# --- the sounds ----------------------------------------------------------------

def sfx_ui():
    n = n_of(0.06)
    return roomify(mix(
        env(bandpass(noise(n, 0.8, 2), 1300, 6.0), decay(n, 0.012)),
        env(sine(1300, n, 0.25), decay(n, 0.02))), 0.08)


def sfx_select():
    n = n_of(0.09)
    return roomify(mix(
        env(bandpass(noise(n, 0.7, 4), 1900, 5.0), decay(n, 0.015)),
        env(sine(950, n, 0.3), decay(n, 0.03)),
        thump(160, 120, 0.05, 0.25)), 0.1)


def sfx_move():
    # A piece set down on stone: felt tap + soft knock, quick and dry.
    return roomify(mix(
        thump(150, 70, 0.1, 0.9),
        env(lowpass(noise(n_of(0.035), 0.5, 6), 900), decay(n_of(0.035), 0.008)),
        env(sine(240, n_of(0.08), 0.12), decay(n_of(0.08), 0.02))), 0.12)


def sfx_land():
    # Heavier arrival: the board answers with a low knock.
    return roomify(mix(
        thump(120, 52, 0.18, 1.0),
        env(bandpass(noise(n_of(0.05), 0.6, 8), 420, 1.6), decay(n_of(0.05), 0.012)),
        env(sine(196, n_of(0.16), 0.15), decay(n_of(0.16), 0.05))), 0.15)


def sfx_whoosh():
    return roomify(mix(
        whoosh_layer(260, 1500, 0.30, 1.0, 5),
        whoosh_layer(120, 500, 0.30, 0.5, 9)), 0.1)


def sfx_impact_metal():
    # Sword on armor: snap, anvil body, weight underneath.
    n = n_of(0.7)
    return roomify(saturate(mix(
        crack(12, 2800, 1.2, 3),
        modal(520, [1.0, 2.32, 3.01, 4.27, 5.9, 7.36],
              [0.30, 0.22, 0.16, 0.10, 0.07, 0.05], n, 7),
        thump(95, 48, 0.16, 0.9)), 1.5))


def sfx_capture():
    # Generic capture fallback: a slightly darker clang than impact_metal.
    n = n_of(0.6)
    return roomify(saturate(mix(
        crack(12, 2200, 1.0, 13),
        modal(430, [1.0, 2.41, 3.17, 4.7, 6.2],
              [0.26, 0.18, 0.12, 0.08, 0.05], n, 17),
        thump(90, 46, 0.15, 0.85)), 1.4))


def sfx_impact_stone():
    # The golem slam: seismic boom, rubble, a long low answer from the board.
    return roomify(saturate(mix(
        crack(16, 900, 1.0, 21),
        thump(64, 34, 0.55, 1.4),
        env(lowpass(noise(n_of(0.4), 0.8, 23), 260), decay(n_of(0.4), 0.10)),
        gravel(0.42, 12, 0.5, 25),
        env(sine(58, n_of(0.5), 0.4), decay(n_of(0.5), 0.14))), 1.7), 0.2)


def sfx_impact_trample():
    # Two hoof strikes and a crunch.
    hoof1 = mix(thump(140, 70, 0.09, 1.0),
                env(lowpass(noise(n_of(0.03), 0.7, 31), 1200), decay(n_of(0.03), 0.007)))
    hoof2 = mix(thump(120, 60, 0.1, 1.1),
                env(lowpass(noise(n_of(0.035), 0.8, 33), 1100), decay(n_of(0.035), 0.008)))
    crunch = env(highpass(noise(n_of(0.12), 0.7, 35), 700), decay(n_of(0.12), 0.03))
    n_total = n_of(0.5)
    return roomify(saturate(mix(
        hoof1 + [0.0] * (n_total - len(hoof1)),
        delay_into(hoof2, 85, 1.0, n_total),
        delay_into(crunch, 60, 1.0, n_total),
        delay_into(thump(80, 40, 0.2, 0.8), 70, 1.0, n_total)), 1.4), 0.14)


def sfx_impact_magic():
    # Bright arcana: rising shimmer into a crystalline crack.
    n = n_of(0.55)
    shimmer = mix(
        sweep(600, 2300, n_of(0.2), 0.5, 0.8),
        sweep(900, 3100, n_of(0.2), 0.35, 0.8),
        sweep(1200, 3900, n_of(0.2), 0.25, 0.8))
    shimmer = env(shimmer, attack(n_of(0.2), 15))
    tail = env(highpass(noise(n, 0.5, 41), 1800), decay(n, 0.12))
    body = modal(1150, [1.0, 1.78, 2.67, 3.9], [0.20, 0.15, 0.10, 0.07], n, 43)
    n_total = n_of(0.75)
    return roomify(mix(
        shimmer + [0.0] * (n_total - len(shimmer)),
        delay_into(crack(10, 3200, 1.1, 45), 195, 1.0, n_total),
        delay_into(body, 195, 0.9, n_total),
        delay_into(tail, 200, 0.8, n_total),
        delay_into(thump(110, 60, 0.12, 0.5), 195, 1.0, n_total)), 0.2)


def sfx_impact_arcane():
    # The queen's voice: a dark pre-swell collapsing into a deep detonation.
    swell = env(bandpass(noise(n_of(0.16), 0.7, 51), 500, 1.4),
                [math.sin(min(i / n_of(0.16), 1.0) * math.pi * 0.5) ** 2
                 for i in range(n_of(0.16))])
    n = n_of(0.8)
    boom = mix(
        thump(90, 36, 0.5, 1.3),
        modal(320, [1.0, 1.5, 2.24, 3.36], [0.35, 0.25, 0.16, 0.10], n, 53),
        sweep(880, 190, n_of(0.3), 0.4, 0.7),
        env(highpass(noise(n, 0.4, 55), 1200), decay(n, 0.18)))
    n_total = n_of(0.95)
    return roomify(saturate(mix(
        swell + [0.0] * (n_total - len(swell)),
        delay_into(crack(12, 1800, 1.0, 57), 150, 1.0, n_total),
        delay_into(boom, 150, 1.0, n_total)), 1.5), 0.22)


def sfx_clash():
    # Steel meeting steel mid-exchange: bright ring, quick, no kill weight.
    n = n_of(0.30)
    return roomify(saturate(mix(
        crack(8, 3200, 0.9, 71),
        modal(840, [1.0, 1.51, 2.39, 3.46], [0.14, 0.10, 0.07, 0.05], n, 73),
        thump(150, 90, 0.06, 0.35)), 1.3), 0.12)


def sfx_battle_drums():
    # Seamless 1.8s war-drum loop: toms marching, last hit fully decayed by
    # the seam. NO roomify — reflections would smear across the loop point.
    n_total = n_of(1.8)
    out = [0.0] * n_total
    pattern = [(0.00, 1.0, 62), (0.30, 0.55, 58), (0.60, 0.8, 55),
               (0.90, 1.0, 62), (1.20, 0.6, 58), (1.35, 0.5, 70), (1.50, 0.9, 52)]
    for (t, amp, f0) in pattern:
        hit = mix(thump(f0, f0 * 0.55, 0.22, amp),
                  env(lowpass(noise(n_of(0.03), 0.35 * amp, int(t * 100) + 3), 900),
                      decay(n_of(0.03), 0.008)))
        start = int(t * SR)
        for i, v in enumerate(hit):
            if start + i < n_total:
                out[start + i] += v
    # Low war-pulse under everything, exactly loop-periodic.
    pulse = [0.16 * math.sin(2.0 * math.pi * 2.0 * i / SR) *
             (0.6 + 0.4 * math.sin(2.0 * math.pi * i / n_total)) for i in range(n_total)]
    sub = env(sine(48, n_total, 0.22), [1.0] * n_total)
    return saturate(mix(out, pulse, sub), 1.25)


def note(freq, dur, amp=1.0, bright=0.5):
    # A small brass-ish voice: fundamental + harmonics, chorus detune, snap attack.
    n = n_of(dur)
    layers = [
        env(sine(freq, n, amp), decay(n, dur * 0.9)),
        env(sine(freq * 1.003, n, amp * 0.5), decay(n, dur * 0.9)),
        env(sine(freq * 2.0, n, amp * 0.45 * bright), decay(n, dur * 0.6)),
        env(sine(freq * 3.0, n, amp * 0.2 * bright), decay(n, dur * 0.45)),
    ]
    return env(mix(*layers), attack(n, 6))


def sfx_victory():
    # Da-da-da-DAA: a rising fanfare over a timpani roll, capped with shimmer.
    n_total = n_of(1.9)
    out = [0.0] * n_total
    seq = [(0.00, 523.25, 0.16, 0.8), (0.18, 659.25, 0.16, 0.85),
           (0.36, 783.99, 0.16, 0.9), (0.54, 1046.5, 1.05, 1.0)]
    for (t, f, d, a) in seq:
        hit = note(f, d, a, 0.7)
        start = int(t * SR)
        for i, v in enumerate(hit):
            if start + i < n_total:
                out[start + i] += v
    # Harmony under the held note + timpani + sparkle.
    held = note(523.25, 1.05, 0.5, 0.4) + []
    for i, v in enumerate(held):
        j = int(0.54 * SR) + i
        if j < n_total:
            out[j] += v
    out = mix(out,
        delay_into(thump(90, 55, 0.4, 1.0), 540, 1.0, n_total),
        delay_into(env(highpass(noise(n_of(0.9), 0.25, 91), 3000), decay(n_of(0.9), 0.3)),
                   620, 1.0, n_total))
    return roomify(saturate(out, 1.2), 0.22)


def sfx_defeat():
    # A slow minor descent under a dark sub — the long walk off the field.
    n_total = n_of(1.88)
    out = [0.0] * n_total
    seq = [(0.00, 220.0, 0.4, 0.8), (0.38, 196.0, 0.4, 0.75),
           (0.76, 174.6, 0.4, 0.7), (1.14, 164.8, 0.72, 0.85)]
    for (t, f, d, a) in seq:
        hit = note(f, d, a, 0.25)
        start = int(t * SR)
        for i, v in enumerate(hit):
            if start + i < n_total:
                out[start + i] += v
    out = mix(out,
        env(sine(55, n_total, 0.3), decay(n_total, 0.9)),
        delay_into(thump(70, 40, 0.5, 0.7), 1140, 1.0, n_total))
    return roomify(saturate(out, 1.15), 0.24)


def sfx_check():
    # A warning, not a wound: tense dissonant swell with a heartbeat under it.
    n = n_of(0.55)
    dyad = mix(sine(220, n, 0.5), sine(233.1, n, 0.5), sine(110, n, 0.35))
    shaped = env(dyad, [math.sin(min(i / n_of(0.1), 1.0) * math.pi * 0.5)
                        for i in range(n)], decay(n, 0.22))
    return roomify(mix(shaped, delay_into(thump(70, 50, 0.12, 0.6), 60, 1.0, n)), 0.18)


def sfx_checkmate():
    # The gong of the fallen crown: long dark modal ring over a sub drop.
    n = n_of(1.8)
    return roomify(saturate(mix(
        crack(14, 1500, 0.8, 61),
        modal(105, [1.0, 1.48, 2.0, 2.74, 3.76, 5.4, 7.1],
              [1.1, 0.85, 0.65, 0.45, 0.3, 0.2, 0.12], n, 63, 0.002),
        thump(75, 30, 0.8, 1.0),
        env(lowpass(noise(n, 0.15, 65), 500), decay(n, 0.4))), 1.3), 0.24)


def main():
    os.makedirs(OUT, exist_ok=True)
    write("ui", sfx_ui())
    write("select", sfx_select())
    write("move", sfx_move())
    write("land", sfx_land())
    write("whoosh", sfx_whoosh())
    write("capture", sfx_capture())
    write("impact_metal", sfx_impact_metal())
    write("impact_stone", sfx_impact_stone())
    write("impact_trample", sfx_impact_trample())
    write("impact_magic", sfx_impact_magic())
    write("impact_arcane", sfx_impact_arcane())
    write("clash", sfx_clash())
    write("battle_drums", sfx_battle_drums())
    write("victory", sfx_victory())
    write("defeat", sfx_defeat())
    write("check", sfx_check())
    write("checkmate", sfx_checkmate())
    print("=== audio foley set complete ===")


if __name__ == "__main__":
    main()
