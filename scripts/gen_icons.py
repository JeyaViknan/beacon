"""Render Beacon's app icons (PNG) with no image libraries: signed-distance shapes + zlib.

    python scripts/gen_icons.py

The mark is a live monitoring trace: a flat line, one heartbeat, and a bright dot where the
trace is "now" (the beacon). It is Beacon's own drawing; Apple doesn't allow SF Symbols in app
icons. Writes:
- web/public/icons/*.png: the web app's icons (white trace on iOS green);
- ios/Beacon/Assets.xcassets/Mark.imageset/mark.png: the same icon, for the app's login screen.
The iPhone app's icon itself is ios/Beacon/AppIcon.icon (Icon Composer layers: this trace as a
glass layer over a green fill; iOS renders its dark, tinted and Liquid Glass versions). The SVG
favicon (web/public/favicon.svg) and that layer (AppIcon.icon/Assets/trace.svg) are the same
mark, written by hand.
"""

import math
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "web" / "public" / "icons"
MARK = ROOT / "ios" / "Beacon" / "Assets.xcassets" / "Mark.imageset" / "mark.png"

# The trace, in 0..1 icon coordinates (y down), and the dot at its leading edge.
TRACE = [
    (0.17, 0.535),
    (0.36, 0.535),
    (0.435, 0.305),
    (0.525, 0.745),
    (0.595, 0.455),
    (0.64, 0.535),
    (0.725, 0.535),
]
DOT = (0.81, 0.535)
STROKE = 0.064  # line width
DOT_R = 0.052

GREEN_TOP, GREEN_BOTTOM = (92, 226, 124), (24, 166, 72)  # the icon's background


def clamp(x: float) -> float:
    return 0.0 if x < 0 else 1.0 if x > 1 else x


def mix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> list[float]:
    return [a[i] + (b[i] - a[i]) * t for i in range(3)]


def segment_distance(px: float, py: float, a: tuple[float, float], b: tuple[float, float]) -> float:
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    t = clamp(((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def mark_distance(x: float, y: float, scale: float) -> float:
    """Signed distance to the mark (negative inside), scaled about the centre by `scale`."""
    ux, uy = 0.5 + (x - 0.5) / scale, 0.5 + (y - 0.5) / scale
    line = (
        min(segment_distance(ux, uy, TRACE[i], TRACE[i + 1]) for i in range(len(TRACE) - 1))
        - STROKE / 2
    )
    dot = math.hypot(ux - DOT[0], uy - DOT[1]) - DOT_R
    return min(line, dot) * scale


def render(size: int, style: str, scale: float = 1.0) -> bytes:
    """RGBA rows: "green" (the icon) or "badge" (white on clear, for notifications)."""
    px = 1.0 / size
    rows = bytearray()
    for j in range(size):
        rows.append(0)  # PNG filter: none
        y = (j + 0.5) * px
        for i in range(size):
            x = (i + 0.5) * px
            if style == "green":
                bg = mix(GREEN_TOP, GREEN_BOTTOM, y)
                # A soft highlight across the top, as Apple's icons are lit from above.
                lift = 0.10 * clamp(1 - math.hypot((x - 0.5) * 1.1, y + 0.15) / 0.9)
                bg = [c + (255 - c) * lift for c in bg]
            else:
                bg = [255.0, 255.0, 255.0]
            alpha = 0.0 if style == "badge" else 1.0

            d = mark_distance(x, y, scale)
            if d < 0.08:
                if style == "green":
                    # Soft shadow under the white mark, a touch below it.
                    sd = mark_distance(x, y - 0.012 * scale, scale)
                    shade = 0.16 * clamp(1 - max(sd, 0.0) / (0.03 * scale))
                    bg = [c * (1 - shade) for c in bg]
                cover = clamp(0.5 - d / px)
                if cover:
                    bg = [c * (1 - cover) + 255.0 * cover for c in bg]
                    alpha = max(alpha, cover)
            rows += bytes(round(c) for c in bg) + bytes([round(alpha * 255)])
    return bytes(rows)


def png(size: int, raw: bytes, *, alpha: bool = True) -> bytes:
    """Encode filtered rows (RGBA, or RGB with alpha=False: iOS app icons must be opaque)."""
    if not alpha and len(raw) == size * (1 + size * 4):
        out = bytearray()
        stride = 1 + size * 4
        for j in range(size):
            row = raw[j * stride : (j + 1) * stride]
            out.append(row[0])
            for i in range(size):
                out += row[1 + i * 4 : 4 + i * 4]
        raw = bytes(out)

    def chunk(kind: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
        )

    color_type = 6 if alpha else 2  # 8-bit RGBA or RGB
    header = struct.pack(">IIBBBBB", size, size, 8, color_type, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    web = {
        "apple-touch-icon.png": (180, 1.0),
        "icon-192.png": (192, 1.0),
        "icon-512.png": (512, 1.0),
        "maskable-512.png": (512, 0.8),  # the mark inside the maskable safe zone
    }
    for name, (size, scale) in web.items():
        (OUT / name).write_bytes(png(size, render(size, "green", scale), alpha=False))
    (OUT / "badge-72.png").write_bytes(png(72, render(72, "badge", 1.1)))
    print(f"Wrote {len(web) + 1} icons to {OUT}")

    MARK.write_bytes(png(1024, render(1024, "green"), alpha=False))
    print(f"Wrote the iPhone app's login mark to {MARK}")


if __name__ == "__main__":
    main()
