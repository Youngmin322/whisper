#!/usr/bin/env python3
"""Synthesizes the "병에 담기" sounds into Whisper/Resources/Sounds.

Placeholder sound design: replace any file with a recorded one of the same name.
"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44_100
OUTPUT = Path(__file__).resolve().parent.parent / "Whisper" / "Resources" / "Sounds"


def write(name, seconds, sample):
    frames = [max(-1.0, min(1.0, sample(i / RATE))) for i in range(int(seconds * RATE))]
    # A short fade keeps the tail from clicking.
    fade = int(0.01 * RATE)
    for i in range(fade):
        frames[-1 - i] *= i / fade
    with wave.open(str(OUTPUT / f"{name}.wav"), "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(b"".join(struct.pack("<h", int(f * 32767)) for f in frames))


def attack(t, length=0.004):
    return min(1.0, t / length)


def drop(frequency):
    """A small glassy note: a flame touching the inside of the jar."""
    def sample(t):
        tone = math.sin(2 * math.pi * frequency * t) * math.exp(-t / 0.09)
        shimmer = 0.30 * math.sin(2 * math.pi * frequency * 2.76 * t) * math.exp(-t / 0.035)
        glint = 0.12 * math.sin(2 * math.pi * frequency * 5.40 * t) * math.exp(-t / 0.015)
        return 0.38 * attack(t) * (tone + shimmer + glint)
    return sample


def cork_open(t):
    """A hollow pop whose pitch rises as the neck clears."""
    frequency = 380 + 520 * min(1.0, t / 0.03)
    body = math.sin(2 * math.pi * frequency * t) * math.exp(-t / 0.028)
    air = random.uniform(-1, 1) * math.exp(-t / 0.006)
    return 0.55 * attack(t, 0.001) * (body + 0.35 * air)


def cork_close(t):
    """A low, soft thud as the cork seats."""
    frequency = 110 + 80 * math.exp(-t / 0.02)
    body = math.sin(2 * math.pi * frequency * t) * math.exp(-t / 0.05)
    knock = math.sin(2 * math.pi * 620 * t) * math.exp(-t / 0.008)
    return 0.7 * attack(t, 0.002) * (body + 0.25 * knock)


if __name__ == "__main__":
    random.seed(7)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    # C major pentatonic, rising: any run of drops sounds resolved wherever it stops.
    for step, frequency in enumerate([1046.50, 1174.66, 1318.51, 1567.98, 1760.00], start=1):
        write(f"CollectDrop{step}", 0.40, drop(frequency))
    write("CollectCorkOpen", 0.16, cork_open)
    write("CollectCorkClose", 0.24, cork_close)
