"""Writes the spike's placeholder app icon (1024x1024, RGB, no alpha).

Plain standard library on purpose (zlib + struct), so it runs anywhere:
    python3 tools/make_spike_icon.py App/MusicageSpike/Assets.xcassets/AppIcon.appiconset/AppIcon.png

The design is deliberately plain: a dark ground, a light vertical bar (a
column of type) and an orange corner band, so it is told apart from the
Expo app's icon on the home screen. Replace it when the real icon exists.
"""

import struct
import sys
import zlib

SIZE = 1024
GROUND = (13, 12, 10)
INK = (237, 230, 214)
ACCENT = (240, 128, 48)


def pixel(x: int, y: int) -> tuple:
    # Orange band across the top-right corner: marks "Swift spike".
    if x - y > SIZE * 0.55:
        return ACCENT
    # Three "glyph" blocks stacked like a vertical line of type.
    cx0, cx1 = int(SIZE * 0.42), int(SIZE * 0.58)
    for top in (0.22, 0.42, 0.62):
        y0, y1 = int(SIZE * top), int(SIZE * (top + 0.14))
        if cx0 <= x < cx1 and y0 <= y < y1:
            return INK
    return GROUND


def main(path: str) -> None:
    rows = bytearray()
    for y in range(SIZE):
        rows.append(0)  # filter type: none
        for x in range(SIZE):
            rows.extend(pixel(x, y))

    def chunk(kind: bytes, data: bytes) -> bytes:
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))  # 8-bit RGB
    png += chunk(b"IDAT", zlib.compress(bytes(rows), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


if __name__ == "__main__":
    main(sys.argv[1])
