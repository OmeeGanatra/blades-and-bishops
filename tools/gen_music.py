#!/usr/bin/env python3
"""Generates assets/audio/music.wav — the looping ambient bed.

Synthesised with the standard library, like the SFX. A calm, slow pad in D
minor: a constant low drone, a four-chord progression whose voices overlap so
there is never a seam between chords, sparse pentatonic bells, and a very quiet
air bed. Deliberately uneventful — per assets/audio/README.md this is a board
game, not an action game, and the bed sits under the SFX.

Seamless looping: the piece is rendered LOOP + TAIL seconds, then the tail is
crossfaded back over the opening, so anything still ringing at the loop point
wraps around instead of cutting off. The Audio autoload forces LOOP_FORWARD on
load, so no loop metadata is needed in the file itself.

Output format: .ogg when ffmpeg is available (what assets/audio/README.md asks
for — roughly a sixth the size), otherwise the .wav is left in place, which
AudioManager._load_music also accepts.

Run:  python3 tools/gen_music.py
"""

import math
import os
import random
import shutil
import struct
import subprocess
import wave

SR = 44100
LEVEL = 0.30         # peak of the finished bed; the single "how present" knob
LOOP = 24.0          # seconds; four chords at six seconds each
TAIL = 4.0           # rendered past the loop, then folded back over the start
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   "assets", "audio", "music.wav")

# D minor, voiced low and open so it stays out of the way of the SFX.
CHORDS = [
    (146.83, 220.00, 349.23),   # Dm   — D3  A3  F4
    (116.54, 174.61, 293.66),   # Bb   — Bb2 F3  D4
    (87.31, 130.81, 220.00),    # F    — F2  C3  A3
    (110.00, 164.81, 261.63),   # Am   — A2  E3  C4
]
DRONE = (73.42, 110.00)                                    # D2 and its fifth
BELLS = (587.33, 698.46, 880.00, 1046.50, 1174.66)         # D minor pentatonic

TOTAL_N = int((LOOP + TAIL) * SR)


def add_voice(buf, freq, start, dur, amp, attack, release, detune=0.0):
    """Mix one sustained partial in, rendered only over its own window."""
    i0 = int(start * SR)
    n = int(dur * SR)
    if i0 >= len(buf):
        return
    w = 2.0 * math.pi * freq / SR
    wd = 2.0 * math.pi * (freq * (1.0 + detune)) / SR
    na, nr = max(1, int(attack * SR)), max(1, int(release * SR))
    for i in range(n):
        j = i0 + i
        if j >= len(buf):
            break
        if i < na:
            e = i / na
        elif i > n - nr:
            e = max(0.0, (n - i) / nr)
        else:
            e = 1.0
        e *= e                      # square it for a softer, slower swell
        v = math.sin(w * i)
        if detune:
            v = 0.6 * v + 0.4 * math.sin(wd * i)
        buf[j] += amp * e * v


def add_bell(buf, freq, start, amp, tau):
    i0 = int(start * SR)
    n = int(min(tau * 4.0, 3.0) * SR)
    k = 1.0 / (SR * tau)
    for f, a in ((freq, 1.0), (freq * 2.0, 0.35), (freq * 3.01, 0.14)):
        w = 2.0 * math.pi * f / SR
        for i in range(n):
            j = i0 + i
            if j >= len(buf):
                break
            buf[j] += amp * a * math.exp(-i * k) * math.sin(w * i)


def main():
    buf = [0.0] * TOTAL_N

    # Drone: constant, felt more than heard.
    for f in DRONE:
        add_voice(buf, f, 0.0, LOOP + TAIL, 0.16, 3.0, 3.0, detune=0.0015)

    # Pad: each chord overruns the next so the changes blur together.
    span = LOOP / len(CHORDS)
    for c, chord in enumerate(CHORDS):
        start = c * span
        for v, f in enumerate(chord):
            amp = (0.20, 0.15, 0.10)[v]
            for mult, ma in ((1.0, 1.0), (2.0, 0.14), (3.0, 0.03)):
                add_voice(buf, f * mult, start, span + 4.0, amp * ma,
                          attack=2.6, release=3.4, detune=0.004 if mult == 1.0 else 0.0)

    # Bells: sparse and quiet, never on the chord change itself.
    rng = random.Random(20260912)
    t = 1.5
    while t < LOOP + 1.0:
        add_bell(buf, rng.choice(BELLS), t, rng.uniform(0.025, 0.045),
                 rng.uniform(0.9, 1.5))
        t += rng.uniform(6.5, 9.5)

    # Air: heavily damped noise, slowly breathing.
    rng2 = random.Random(4242)
    y = 0.0
    for i in range(TOTAL_N):
        y += 0.0016 * ((rng2.random() * 2.0 - 1.0) - y)
        buf[i] += y * 3.2 * (0.6 + 0.4 * math.sin(2.0 * math.pi * i / (SR * 11.0)))

    # Fold the tail back over the opening so the loop point is inaudible.
    loop_n, tail_n = int(LOOP * SR), int(TAIL * SR)
    out = buf[:loop_n]
    for i in range(tail_n):
        f = i / tail_n                      # tail fades out as the head fades in
        out[i] = out[i] * f + buf[loop_n + i] * (1.0 - f)

    peak = max(abs(v) for v in out) or 1.0
    g = LEVEL / peak                        # sits well under the SFX
    out = [v * g for v in out]

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with wave.open(OUT, "w") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes(b"".join(
            struct.pack("<h", max(-32768, min(32767, int(v * 32767.0))))
            for v in out))
    rms = math.sqrt(sum(v * v for v in out) / len(out))
    print("rendered %.1fs loop  peak %.2f  rms %.3f" % (len(out) / SR, LEVEL, rms))
    _report_seam(out)
    _to_ogg()


def _report_seam(out):
    """A loop only sounds seamless if the wrap-around step is no bigger than the
    signal's ordinary sample-to-sample motion. Report both so a retune can't
    quietly reintroduce a click."""
    steps = sorted(abs(out[i] - out[i - 1]) for i in range(1, len(out), 7))
    p99 = steps[int(len(steps) * 0.99)]
    seam = abs(out[0] - out[-1])
    print("loop seam %.5f vs 99th-pct step %.5f  -> %s" %
          (seam, p99, "seamless" if seam <= p99 else "AUDIBLE CLICK"))


def _to_ogg():
    """Encode to Vorbis and drop the wav, when an encoder is available.

    Prefers oggenc (vorbis-tools, the reference encoder). Homebrew's ffmpeg is
    built without libvorbis, and ffmpeg's own native vorbis encoder is
    experimental and noticeably worse, so it is only a last resort.
    """
    wav_kb = os.path.getsize(OUT) / 1024.0
    ogg = os.path.splitext(OUT)[0] + ".ogg"

    cmd = None
    if shutil.which("oggenc"):
        cmd = ["oggenc", "-Q", "-q", "5", "-o", ogg, OUT]
    elif shutil.which("ffmpeg"):
        have_libvorbis = b"libvorbis" in subprocess.run(
            ["ffmpeg", "-hide_banner", "-encoders"],
            capture_output=True).stdout
        if have_libvorbis:
            cmd = ["ffmpeg", "-y", "-loglevel", "error", "-i", OUT,
                   "-c:a", "libvorbis", "-q:a", "4", ogg]
    if cmd is None:
        print("no Vorbis encoder found (try: brew install vorbis-tools) — "
              "keeping music.wav, which AudioManager also accepts")
        return

    subprocess.run(cmd, check=True)
    os.remove(OUT)
    # Godot prunes a .import whose source is gone, but leaving it is untidy.
    stale = OUT + ".import"
    if os.path.exists(stale):
        os.remove(stale)
    ogg_kb = os.path.getsize(ogg) / 1024.0
    print("wrote music.ogg  %.0f KB via %s  (from %.0f KB wav, %.1fx smaller)" %
          (ogg_kb, cmd[0], wav_kb, wav_kb / ogg_kb))


if __name__ == "__main__":
    main()
