"""Render the three original, seamless mono PCM ringtones. Standard library only."""
import array
import math
from pathlib import Path
import sys
import wave

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / "Verschlafen" / "Sounds"


def compose(name, beat, bars, harmonics, decay):
    frames = round(RATE * beat * sum(length for _, length in bars))
    samples = [0.0] * frames
    start = 0.0
    for notes, length in bars:
        for i, midi in enumerate(notes):
            hz = 440 * 2 ** ((midi - 69) / 12)
            offset = round(RATE * (start * beat + i * 0.034))
            strength = (0.66 + 0.34 * start * beat * RATE / frames) * 0.77 ** i
            for index in range(round(RATE * decay * 6)):
                t = index / RATE
                envelope = (1 - math.exp(-t * 145)) * math.exp(-t / decay)
                phase = math.tau * t * hz
                tone = sum(gain * math.sin(phase * multiple) for multiple, gain in harmonics)
                samples[(index + offset) % frames] += strength * envelope * tone
        start += length
    peak = max(map(abs, samples))
    pcm = array.array("h", (round(29200 * x / peak) for x in samples))
    if sys.byteorder == "big":
        pcm.byteswap()
    with wave.open(str(OUT / (name + ".wav")), "wb") as target:
        target.setparams((1, 2, RATE, frames, "NONE", "not compressed"))
        target.writeframes(pcm.tobytes())


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    compose("sunrise", 0.47, [
        ([74, 62], 2), ([78], 1), ([81], 2), ([76, 69], 3),
        ([74, 59], 2), ([78], 1), ([83], 2), ([81, 69], 3),
    ], [(1, 1), (2, 0.32), (3.002, 0.12), (4.01, 0.055)], 0.42)
    compose("bells", 0.40, [
        ([76, 64], 1), ([79], 1), ([83], 3), ([86, 74], 3),
        ([83, 71], 1), ([79], 1), ([81, 69], 3), ([79], 3),
    ], [(1, 1), (2.008, 0.35), (2.97, 0.18), (4.15, 0.08)], 0.33)
    compose("pulse", 0.24, [
        ([76], 1), ([81], 1), ([88], 2), ([81], 2), ([], 2),
        ([76], 1), ([81], 1), ([88], 2), ([85], 2), ([], 2),
        ([78], 1), ([83], 1), ([90], 2), ([83], 2), ([], 2),
    ], [(1, 1), (2, 0.44), (3, 0.20), (5, 0.12)], 0.13)
