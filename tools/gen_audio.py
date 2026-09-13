#!/usr/bin/env python3
"""Generates assets/audio/*.wav — the six SFX the Audio autoload looks for.

Synthesised from scratch with the standard library (no samples, no third-party
audio, nothing to license). The Audio autoload resolves
res://assets/audio/<name>.wav by name, so dropping these in is all that's
needed — see assets/audio/README.md for the contract.

Format per that README: mono, 16-bit PCM, 44.1 kHz, short and punchy, authored
at a consistent moderate peak so the in-app SFX slider does the rest.

Run:  python3 tools/gen_audio.py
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


def sine(freq, n, amp=1.0, phase=0.0):
    w = 2.0 * math.pi * freq / SR
    return [amp * math.sin(w * i + phase) for i in range(n)]


def noise(n, amp=1.0, seed=1):
    rng = random.Random(seed)
    return [amp * (rng.random() * 2.0 - 1.0) for _ in range(n)]


def decay(n, tau):
    """Exponential amplitude decay; tau is the time constant in seconds."""
    k = 1.0 / (SR * tau)
    return [math.exp(-i * k) for i in range(n)]


def apply_env(sig, env):
    return [s * e for s, e in zip(sig, env)]


def bandpass(sig, f0, q):
    """RBJ biquad band-pass — the resonant 'body' behind each hit."""
    w0 = 2.0 * math.pi * f0 / SR
    alpha = math.sin(w0) / (2.0 * q)
    b0, b1, b2 = alpha, 0.0, -alpha
    a0, a1, a2 = 1.0 + alpha, -2.0 * math.cos(w0), 1.0 - alpha
    b0, b1, b2 = b0 / a0, b1 / a0, b2 / a0
    a1, a2 = a1 / a0, a2 / a0
    out = []
    x1 = x2 = y1 = y2 = 0.0
    for x in sig:
        y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        out.append(y)
        x2, x1 = x1, x
        y2, y1 = y1, y
    return out


def mix(*sigs):
    n = max(len(s) for s in sigs)
    out = [0.0] * n
    for s in sigs:
        for i, v in enumerate(s):
            out[i] += v
    return out


def at(sig, start, total):
    """Place `sig` at `start` seconds inside a buffer of `total` seconds."""
    out = [0.0] * n_of(total)
    off = n_of(start)
    for i, v in enumerate(sig):
        if off + i < len(out):
            out[off + i] += v
    return out


def finish(sig, peak):
    """Normalise to `peak`, then fade the edges so nothing clicks."""
    hi = max(abs(v) for v in sig) or 1.0
    g = peak / hi
    sig = [v * g for v in sig]
    a, r = n_of(0.002), n_of(0.006)
    for i in range(min(a, len(sig))):
        sig[i] *= i / a
    for i in range(min(r, len(sig))):
        sig[len(sig) - 1 - i] *= i / r
    return sig


def write_wav(name, sig):
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "w") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes(b"".join(
            struct.pack("<h", max(-32768, min(32767, int(v * 32767.0))))
            for v in sig))
    return path, len(sig) / SR


# --- the six cues -----------------------------------------------------------

def ui():
    """Soft muted click. Fires on every button, so it stays quiet and short."""
    n = n_of(0.07)
    click = apply_env(bandpass(noise(n, seed=3), 1900, 1.4), decay(n, 0.010))
    blip = apply_env(sine(1150, n, 0.5), decay(n, 0.014))
    return finish(mix(click, blip), 0.34)


def select():
    """Lifting a piece: a small bright bell, additive and quickly damped."""
    n = n_of(0.22)
    body = mix(apply_env(sine(880, n, 1.00), decay(n, 0.085)),
               apply_env(sine(1320, n, 0.38), decay(n, 0.055)),
               apply_env(sine(1760, n, 0.18), decay(n, 0.035)))
    tick = apply_env(bandpass(noise(n_of(0.01), seed=11), 2600, 1.0),
                     decay(n_of(0.01), 0.004))
    return finish(mix(body, at(tick, 0.0, 0.22)), 0.46)


def move():
    """Wood on wood — the chess clack: noise transient into a low resonant body."""
    n = n_of(0.18)
    strike = apply_env(noise(n_of(0.008), seed=5), decay(n_of(0.008), 0.003))
    strike = at(strike, 0.0, 0.18)
    body = apply_env(bandpass(strike, 245, 5.5), decay(n, 0.055))
    knock = apply_env(bandpass(strike, 980, 2.6), decay(n, 0.018))
    thump = apply_env(sine(185, n, 0.7), decay(n, 0.045))
    return finish(mix(body, knock, thump), 0.62)


def capture():
    """The clash, timed to the battle's impact frame: steel plus a low hit."""
    n = n_of(0.70)
    # Inharmonic partials read as metal rather than as a musical note.
    partials = [(431.0, 1.00, 0.34), (607.0, 0.72, 0.27), (823.0, 0.55, 0.21),
                (1187.0, 0.40, 0.15), (1619.0, 0.28, 0.11), (2237.0, 0.18, 0.07)]
    steel = mix(*[apply_env(sine(f, n, a), decay(n, t)) for f, a, t in partials])
    shear = apply_env(bandpass(noise(n, seed=17), 3200, 0.8), decay(n, 0.055))
    hit = apply_env(noise(n_of(0.012), seed=23), decay(n_of(0.012), 0.005))
    hit = apply_env(bandpass(at(hit, 0.0, 0.70), 1500, 0.7), decay(n, 0.02))
    weight = apply_env(sine(92, n, 0.85), decay(n, 0.10))
    return finish(mix(steel, shear, hit, weight), 0.86)


def check():
    """Two rising stabs — a warning, not a defeat."""
    total = 0.50
    def stab(freq, seed):
        n = n_of(0.22)
        tone = mix(apply_env(sine(freq, n, 1.0), decay(n, 0.085)),
                   apply_env(sine(freq * 2.0, n, 0.30), decay(n, 0.045)))
        edge = apply_env(bandpass(noise(n_of(0.008), seed=seed), 2400, 1.0),
                         decay(n_of(0.008), 0.004))
        return mix(tone, at(edge, 0.0, 0.22))
    return finish(mix(at(stab(659.25, 31), 0.00, total),
                      at(stab(830.61, 37), 0.13, total)), 0.72)


def checkmate():
    """Game over: a low gong, struck once and left to ring out."""
    n = n_of(1.60)
    chord = [(130.81, 1.00, 0.85), (196.00, 0.62, 0.70), (261.63, 0.48, 0.60),
             (392.00, 0.26, 0.42), (523.25, 0.16, 0.30), (784.00, 0.09, 0.20)]
    body = mix(*[apply_env(sine(f, n, a), decay(n, t)) for f, a, t in chord])
    # A touch of detune gives the slow shimmer a struck gong has.
    shimmer = mix(*[apply_env(sine(f * 1.006, n, a * 0.35), decay(n, t * 0.8))
                    for f, a, t in chord[:3]])
    mallet = apply_env(bandpass(noise(n_of(0.02), seed=41), 700, 0.9),
                       decay(n_of(0.02), 0.009))
    return finish(mix(body, shimmer, at(mallet, 0.0, 1.60)), 0.90)


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, fn in [("ui", ui), ("select", select), ("move", move),
                     ("capture", capture), ("check", check),
                     ("checkmate", checkmate)]:
        path, dur = write_wav(name, fn())
        print("wrote %-14s %5.0f ms  %6.1f KB" %
              (os.path.basename(path), dur * 1000, os.path.getsize(path) / 1024))


if __name__ == "__main__":
    main()
