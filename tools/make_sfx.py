"""Synthesizes the game's placeholder sound effects into assets/sfx/*.wav.

Standard library only, fixed seed, so running it again gives the same files.
Every sound is made here from sine waves, noise and simple filters: no
samples, nothing third-party. Replace any file with a hand-made one of the
same name later; the game only cares about the file names.

Run from the project root:  python tools/make_sfx.py
"""
import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")
rng = random.Random(1337)


# --- Building blocks --------------------------------------------------------------

def n(seconds):
    return int(seconds * RATE)


def silence(seconds):
    return [0.0] * n(seconds)


def noise(seconds):
    return [rng.uniform(-1.0, 1.0) for _ in range(n(seconds))]


def env_exp(sig, decay, attack=0.002):
    """Fast attack, exponential decay (decay = seconds to fall to ~37%)."""
    a = max(1, n(attack))
    out = []
    for i, s in enumerate(sig):
        t = i / RATE
        g = min(1.0, i / a) * math.exp(-t / decay)
        out.append(s * g)
    return out


def sweep(f0, f1, seconds, shape="sine", curve=2.0):
    """Tone sliding from f0 to f1 Hz (exponential-ish by `curve`)."""
    out = []
    phase = 0.0
    total = n(seconds)
    for i in range(total):
        k = (i / total) ** (1.0 / curve)
        f = f0 + (f1 - f0) * k
        phase += 2 * math.pi * f / RATE
        if shape == "sine":
            out.append(math.sin(phase))
        elif shape == "square":
            out.append(1.0 if math.sin(phase) >= 0 else -1.0)
        elif shape == "tri":
            out.append(2.0 / math.pi * math.asin(math.sin(phase)))
    return out


def tone(f, seconds, shape="sine"):
    return sweep(f, f, seconds, shape)


def lowpass(sig, cutoff):
    """One-pole lowpass."""
    x = math.exp(-2 * math.pi * cutoff / RATE)
    out, y = [], 0.0
    for s in sig:
        y = (1 - x) * s + x * y
        out.append(y)
    return out


def highpass(sig, cutoff):
    low = lowpass(sig, cutoff)
    return [a - b for a, b in zip(sig, low)]


def bandpass(sig, lo, hi):
    return lowpass(highpass(sig, lo), hi)


def mix(*parts):
    """Mix (signal, gain, offset_seconds) tuples."""
    length = max(n(off) + len(sig) for sig, _, off in parts)
    out = [0.0] * length
    for sig, gain, off in parts:
        o = n(off)
        for i, s in enumerate(sig):
            out[o + i] += s * gain
    return out


def ring(freqs, seconds, decay):
    """Metallic ring: inharmonic partials, each decaying a bit faster."""
    parts = []
    for k, f in enumerate(freqs):
        parts.append((env_exp(tone(f, seconds), decay / (1 + k * 0.5)), 1.0 / (1 + k), 0.0))
    return mix(*parts)


def crush(sig, steps):
    """Bit-crush for grit."""
    return [round(s * steps) / steps for s in sig]


def normalize(sig, peak=0.9):
    m = max(1e-9, max(abs(s) for s in sig))
    return [s * peak / m for s in sig]


def fade_tail(sig, seconds=0.01):
    k = n(seconds)
    out = list(sig)
    for i in range(min(k, len(out))):
        out[-1 - i] *= i / k
    return out


def write(name, sig, peak=0.9):
    sig = fade_tail(normalize(sig, peak))
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in sig))
    return path


# --- The sounds ---------------------------------------------------------------------

def hit(thump_hz, body, crack, peak):
    """A punch: low pitch-dropping thump plus a filtered noise crack."""
    thump = env_exp(sweep(thump_hz * 2.2, thump_hz, body, curve=0.5), body * 0.35)
    snap = env_exp(bandpass(noise(body), 900, 5000), crack)
    grit = env_exp(crush(lowpass(noise(body), 2200), 6), body * 0.25)
    return mix((thump, 1.0, 0), (snap, 0.7, 0), (grit, 0.35, 0.004)), peak


def sounds():
    s = {}
    s["hit_light"] = hit(150, 0.12, 0.018, 0.55)
    s["hit_medium"] = hit(105, 0.2, 0.03, 0.75)
    s["hit_heavy"] = hit(70, 0.38, 0.05, 0.95)
    # Shield: a glassy ring with a soft tap.
    s["hit_shield"] = (mix((ring([1250, 1870, 2610, 3420], 0.3, 0.12), 0.8, 0),
                           (env_exp(highpass(noise(0.05), 3000), 0.01), 0.4, 0)), 0.6)
    s["shield_break"] = (mix((ring([620, 930, 1410, 2260], 0.7, 0.3), 0.7, 0),
                             (env_exp(highpass(noise(0.6), 1500), 0.18), 0.8, 0),
                             (env_exp(sweep(300, 60, 0.4), 0.15), 0.8, 0)), 0.9)
    # KO: deep boom and a long airy whoosh away.
    boom = env_exp(sweep(120, 35, 0.9, curve=0.4), 0.3)
    air = env_exp(lowpass(noise(1.2), 1400), 0.45, attack=0.03)
    s["ko"] = (mix((boom, 1.0, 0), (air, 0.6, 0), (hit(80, 0.3, 0.05, 1)[0], 0.8, 0)), 0.95)
    # Wall splat: heavy thud with crunch.
    s["splat"] = (mix((hit(60, 0.35, 0.06, 1)[0], 1.0, 0),
                      (env_exp(crush(bandpass(noise(0.3), 300, 3000), 4), 0.08), 0.6, 0.01)), 0.9)
    # Barrier zap: buzzing square with a 60 Hz wobble and crackle.
    buzz = []
    for i, v in enumerate(sweep(180, 140, 0.35, "square")):
        buzz.append(v * (0.6 + 0.4 * math.sin(2 * math.pi * 60 * i / RATE)))
    crackle = [x if rng.random() < 0.08 else 0.0 for x in noise(0.35)]
    s["zap"] = (mix((env_exp(lowpass(buzz, 3500), 0.14), 0.7, 0),
                    (env_exp(highpass(crackle, 2000), 0.12), 1.0, 0)), 0.75)
    # Movement.
    s["jump"] = (env_exp(sweep(260, 520, 0.12, "tri"), 0.05), 0.3)
    s["double_jump"] = (mix((env_exp(sweep(380, 760, 0.12, "tri"), 0.05), 1.0, 0),
                            (env_exp(bandpass(noise(0.15), 600, 2500), 0.05), 0.5, 0)), 0.32)
    s["land"] = (mix((env_exp(sweep(140, 70, 0.1), 0.03), 1.0, 0),
                     (env_exp(lowpass(noise(0.08), 900), 0.02), 0.6, 0)), 0.32)
    s["whoosh"] = (env_exp(bandpass(noise(0.22), 500, 2600), 0.07, attack=0.04), 0.3)
    s["ledge"] = (mix((env_exp(tone(900, 0.04), 0.01), 0.6, 0),
                      (env_exp(sweep(160, 90, 0.08), 0.03), 1.0, 0)), 0.35)
    s["grab"] = (mix((env_exp(bandpass(noise(0.12), 400, 1800), 0.03), 1.0, 0),
                     (env_exp(sweep(200, 120, 0.08), 0.03), 0.8, 0)), 0.45)
    # Traps: a metallic clank.
    s["trap"] = (mix((ring([310, 470, 760, 1230], 0.6, 0.22), 0.8, 0),
                     (hit(90, 0.25, 0.04, 1)[0], 0.8, 0)), 0.85)
    # Run events.
    notes = []
    for k, f in enumerate([523, 659, 784, 1047]):
        notes.append((env_exp(tone(f, 0.18, "square"), 0.08), 0.5, k * 0.08))
    s["wave_clear"] = (lowpass(mix(*notes), 3500), 0.5)
    s["menu_move"] = (env_exp(tone(880, 0.05, "tri"), 0.015), 0.3)
    s["menu_ok"] = (mix((env_exp(tone(660, 0.07, "square"), 0.03), 0.6, 0),
                        (env_exp(tone(990, 0.1, "square"), 0.04), 0.6, 0.06)), 0.32)
    s["menu_back"] = (mix((env_exp(tone(660, 0.07, "square"), 0.03), 0.6, 0),
                          (env_exp(tone(440, 0.1, "square"), 0.04), 0.6, 0.06)), 0.3)
    # Bomb (made last so adding it left the earlier sounds unchanged): a long, deep explosion with rumble and debris crackle.
    rumble = env_exp(lowpass(noise(2.0), 300), 0.7, attack=0.005)
    blast = env_exp(sweep(90, 25, 1.6, curve=0.35), 0.5)
    debris = [x if rng.random() < 0.05 else 0.0 for x in noise(1.6)]
    s["boom"] = (mix((rumble, 1.0, 0), (blast, 1.0, 0), (hit(60, 0.4, 0.08, 1)[0], 0.9, 0),
                     (env_exp(bandpass(debris, 1200, 6000), 0.5), 0.5, 0.1)), 1.0)
    return s


def main():
    os.makedirs(OUT, exist_ok=True)
    made = sounds()
    for name, (sig, peak) in made.items():
        write(name, sig, peak)
    print("wrote %d sounds to assets/sfx/" % len(made))


if __name__ == "__main__":
    main()
