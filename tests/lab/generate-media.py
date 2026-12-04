#!/usr/bin/env python3
"""Generate original diagnostic media/artwork, never download or copy a real library."""
import argparse
import math
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zlib


def metadata(path, tag, **fields):
    root = ET.Element(tag)
    for name, value in fields.items():
        ET.SubElement(root, name).text = str(value)
    ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)


def poster(path, variant):
    # Original deterministic RGB gradient/orbit artwork, no external assets/fonts.
    width, height = 400, 600
    rows = bytearray()
    palettes = [(30, 145, 240), (230, 135, 60), (130, 210, 170)]
    color = palettes[variant % len(palettes)]
    for y in range(height):
        rows.append(0)
        for x in range(width):
            radius = math.hypot((x - 200) / 145, (y - 240) / 145)
            glow = max(0, 1 - radius)
            ring = max(0, 1 - abs(radius - 1.12) * 45) * 0.7
            value = min(1, glow ** 0.45 + ring)
            rows.extend(min(255, int(12 + channel * value + 15 * y / height)) for channel in color)
    def chunk(kind, payload):
        return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True, help="new or empty dedicated lab media directory")
    args = parser.parse_args()
    if not shutil.which("ffmpeg"):
        parser.error("ffmpeg is required; no packages are installed automatically")
    if args.output.is_symlink():
        parser.error("refusing a symlinked output directory")
    output = args.output.resolve()
    if output.exists() and (not output.is_dir() or any(output.iterdir())):
        parser.error("output must be a new/empty directory; existing media is never overwritten")
    output.mkdir(parents=True, exist_ok=True, mode=0o700)
    movie = output / "Movies/Finarchy Lab Orbit (2026)"
    series = output / "Shows/Finarchy Lab Signals"
    season = series / "Season 01"
    movie.mkdir(parents=True)
    season.mkdir(parents=True)
    with tempfile.TemporaryDirectory(prefix="finarchy-generated-media-") as temporary:
        base = Path(temporary) / "diagnostic.mp4"
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin",
                        "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=24",
                        "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
                        "-f", "lavfi", "-i", "sine=frequency=880:sample_rate=48000",
                        "-t", "24", "-map", "0:v", "-map", "1:a", "-map", "2:a",
                        "-c:v", "libx264", "-preset", "veryfast", "-crf", "26", "-threads", "2",
                        "-pix_fmt", "yuv420p", "-c:a", "aac", "-ac", "2", "-b:a", "96k", "-af", "volume=0.2",
                        "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=ell",
                        "-movflags", "+faststart", str(base)], check=True)
        for folder, stem, variant in [(movie, "Finarchy Lab Orbit", 0),
                                      (season, "Finarchy Lab Signals - S01E01 - First Signal", 1),
                                      (season, "Finarchy Lab Signals - S01E02 - Second Signal", 2)]:
            shutil.copyfile(base, folder / (stem + ".mp4"))
            (folder / (stem + ".eng.srt")).write_text(
                "1\n00:00:01,000 --> 00:00:05,000\nFinarchy generated subtitle test.\n\n"
                "2\n00:00:15,000 --> 00:00:20,000\nSeek and caption timing check.\n", encoding="utf-8")
            (folder / (stem + ".ell.srt")).write_text(
                "1\n00:00:01,000 --> 00:00:05,000\nΔοκιμή ελληνικών υποτίτλων.\n", encoding="utf-8")
    metadata(movie / "movie.nfo", "movie", title="Finarchy Lab Orbit", year=2026,
             plot="Original generated diagnostic clip. Two audio tones and text subtitles.")
    metadata(series / "tvshow.nfo", "tvshow", title="Finarchy Lab Signals", year=2026,
             plot="Original disposable Finarchy test series.")
    for number, name in [(1, "First Signal"), (2, "Second Signal")]:
        metadata(season / f"Finarchy Lab Signals - S01E{number:02} - {name}.nfo", "episodedetails",
                 title=name, season=1, episode=number, showtitle="Finarchy Lab Signals")
    poster(movie / "poster.png", 0)
    poster(series / "poster.png", 1)
    poster(season / "poster.png", 2)
    print("Generated one movie, two episodes, English/Greek audio tones/subtitles and original artwork.")
    print("24-second diagnostic clips only; not sustained-playback evidence.")


if __name__ == "__main__":
    main()
