#!/usr/bin/env python3
"""Makes SnowyCat.ico (the .exe icon) from the same pixel snowflake as the tray icon.
No extra packages needed: writes PNG-compressed icon images by hand."""
import struct, sys, zlib, math, os

FLAKE = [
    "......X......",
    ".....XXX.....",
    "..X...X...X..",
    "...X..X..X...",
    "....X.X.X....",
    ".X...XXX...X.",
    "XXXXXXXXXXXXX",
    ".X...XXX...X.",
    "....X.X.X....",
    "...X..X..X...",
    "..X...X...X..",
    ".....XXX.....",
    "......X......",
]
N = 15
grid = [["."] * N for _ in range(N)]
for r, row in enumerate(FLAKE):
    for c, ch in enumerate(row):
        if ch == "X":
            grid[r + 1][c + 1] = "X"
copy = [row[:] for row in grid]
for y in range(N):
    for x in range(N):
        if copy[y][x] != ".":
            continue
        if any(0 <= x + dx < N and 0 <= y + dy < N and copy[y + dy][x + dx] == "X"
               for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
            grid[y][x] = "O"

COLOURS = {"X": (255, 255, 255, 255), "O": (43, 74, 122, 255), ".": (0, 0, 0, 0)}
# Big sizes get a rounded blue tile behind the flake so it reads well on any background.
TILE = (60, 98, 160, 255)


def png(size):
    scale = size / N
    tile = size >= 48
    margin = int(size * 0.1) if tile else 0
    inner = size - 2 * margin
    s = inner / N
    rows = []
    radius = size * 0.2
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            px = (0, 0, 0, 0)
            if tile:
                cx = min(max(x + 0.5, radius), size - radius)
                cy = min(max(y + 0.5, radius), size - radius)
                if math.hypot(x + 0.5 - cx, y + 0.5 - cy) <= radius:
                    px = TILE
            gx, gy = int((x - margin) / s), int((y - margin) / s)
            if 0 <= gx < N and 0 <= gy < N and x >= margin and y >= margin:
                ch = grid[gy][gx]
                if ch != ".":
                    px = COLOURS[ch]
            row += bytes(px)
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(kind, data):
        c = struct.pack(">I", len(data)) + kind + data
        return c + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main(out):
    sizes = [16, 24, 32, 48, 64, 128, 256]
    images = [png(s) for s in sizes]
    header = struct.pack("<HHH", 0, 1, len(sizes))
    offset = 6 + 16 * len(sizes)
    entries = b""
    for s, img in zip(sizes, images):
        entries += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(img), offset)
        offset += len(img)
    with open(out, "wb") as f:
        f.write(header + entries + b"".join(images))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "SnowyCat.ico"))
