#!/usr/bin/env python3
"""Makes Resources/Done.wav, the sound of a chat that's done: two soft notes, a fourth apart, each a few pure tones
that fade the faster the higher they are. Ours, so there's no license to keep. Needs numpy."""
import wave
import numpy as np

RATE = 44100
t = np.arange(int(RATE * 1.9)) / RATE


def note(freq, start, gain):
    s = t - start
    on = s >= 0
    s = np.where(on, s, 0)
    rise = np.minimum(1, s / 0.012)
    rise = rise * rise * (3 - 2 * rise)  # no click
    tones = [(1, 1.0, 0.55), (2, 0.18, 0.28), (3, 0.05, 0.14), (0.5, 0.22, 0.6)]  # times the note, how loud, how long
    return gain * on * rise * sum(a * np.sin(2 * np.pi * freq * k * s) * np.exp(-s / d) for k, a, d in tones)


out = note(587.33, 0, 0.8) + note(783.99, 0.16, 1.0)  # D5, then G5
out *= np.minimum(1, (t[-1] - t) / 0.2)
out *= 10 ** (-13 / 20) / np.abs(out).max()  # quiet beside macOS's own alerts
with wave.open("Resources/Done.wav", "wb") as f:
    f.setnchannels(1)
    f.setsampwidth(2)
    f.setframerate(RATE)
    f.writeframes((out * 32767).astype("<i2").tobytes())
