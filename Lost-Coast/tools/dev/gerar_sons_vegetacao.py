"""Generate original, short foley textures with Python, NumPy, SciPy and FFmpeg."""
from pathlib import Path
import subprocess
import tempfile
import wave

import numpy as np
from scipy.signal import butter, sosfilt

RATE = 24000
TARGET = Path(__file__).resolve().parents[2] / "assets" / "audio" / "vegetacao"


def texture(rng, kind):
    count = int(RATE * rng.uniform(.26, .46))
    sound = np.zeros(count)
    low, high, grains = [(650, 2900, 26), (850, 5300, 37), (390, 3600, 23)][kind]
    band = butter(2, [low, high], fs=RATE, btype="bandpass", output="sos")
    for _ in range(grains):
        start = rng.integers(0, count * 7 // 8)
        size = min(count - start, int(RATE * rng.uniform(.009, .073)))
        time = np.arange(size) / RATE
        envelope = (1 - np.exp(-time * 335)) * np.exp(-time * rng.uniform(38, 135))
        grain = sosfilt(band, rng.normal(size=size))
        sound[start:start+size] += envelope * grain * rng.uniform(.10, .47)
    if kind == 2:
        for offset in sorted(rng.uniform(.033, .16, size=3)):
            start = round(offset * RATE)
            time = np.arange(count - start) / RATE
            decay = (1 - np.exp(-time * 1800)) * np.exp(-time * 222)
            woody = sum(np.sin(time * 2 * np.pi * f) * a for f, a in [(250, .56), (560, .48), (1040, .22)])
            sound[start:] += .40 * decay * (woody + rng.normal(size=time.size) * .42)
    t = np.linspace(0, 1, count)
    sound *= np.sin(np.pi * t) ** .65
    return np.int16(22000 * sound / max(.01, abs(sound).max()))


def main():
    rng = np.random.default_rng(8291)
    TARGET.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        wav = Path(folder) / "vegetacao.wav"
        for kind, name in enumerate(["grama", "folhas", "galho"]):
            for variation in range(1, 4):
                with wave.open(str(wav), "wb") as stream:
                    stream.setparams((1, 2, RATE, 0, "NONE", ""))
                    stream.writeframes(texture(rng, kind).astype("<i2").tobytes())
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-c:a", "libvorbis",
                                "-q:a", "4", str(TARGET / f"{name}-{variation}.ogg")], check=True)


if __name__ == "__main__":
    main()
