"""Rendered-picture oracle ONLY for the lab's generated saturated colour bars.

Not a general video-quality/codec test. Inspect pixels, not MediaPlayer metadata.
FFmpeg is already required for lab media generation; no extra Python dependencies.
"""
from pathlib import Path
import subprocess


def generated_picture(path: Path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-vf",
                          "crop=iw*0.8:ih*0.7:iw*0.1:ih*0.05,scale=64:64",
                          "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"],
                         capture_output=True, check=True, timeout=15).stdout
    if len(raw) != 64 * 64 * 3:
        raise ValueError("unexpected frame sample size")
    colorful = sum(max(raw[i:i+3]) > 120 and max(raw[i:i+3]) - min(raw[i:i+3]) > 80
                   for i in range(0, len(raw), 3))
    return {"sampledPixels": 4096, "colorfulPixels": colorful, "passed": colorful > 409}
