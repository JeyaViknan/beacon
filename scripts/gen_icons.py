"""Render Beacon's web icons (PNG) with no image libraries: signed-distance shapes + zlib.

    python scripts/gen_icons.py

The mark is a beacon: a white light carrying a heartbeat, with two signal rings radiating from
it, on iOS green. It is Beacon's own drawing (Apple doesn't allow SF Symbols in app icons).

The iPhone app's icon is the Icon Composer document ios/Beacon/AppIcon.icon: the same shapes as
separate layers (ADR 0017), which iOS renders as Liquid Glass with its dark, tinted and clear
versions. This script draws a flat version of the same shapes for the web app, which needs
full-bleed squares:
- web/public/icons/*.png: Home Screen, PWA and notification-badge icons;
- ios/Beacon/Assets.xcassets/Mark.imageset/mark.png: the app icon as Icon Composer renders
  it (via its ictool), for the app's login screen. Skipped without Icon Composer.
The SVG favicon (web/public/favicon.svg) is the same mark, written by hand.
"""

import math
import struct
import subprocess
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "web" / "public" / "icons"
ICON = ROOT / "ios" / "Beacon" / "AppIcon.icon"
MARK = ROOT / "ios" / "Beacon" / "Assets.xcassets" / "Mark.imageset" / "mark.png"
ICTOOL = Path("/Applications/Icon Composer.app/Contents/Executables/ictool")

# The same geometry as the AppIcon.icon layers (1024-pt canvas), in 0..1 units.
OUTER_R, OUTER_W, OUTER_ALPHA = 398 / 1024, 56 / 1024, 0.22
INNER_R, INNER_W, INNER_ALPHA = 304 / 1024, 64 / 1024, 0.36
LIGHT_R = 212 / 1024
PULSE_POINTS = ((366, 524), (446, 524), (490, 428), (544, 616), (582, 496), (608, 524), (658, 524))
PULSE = [(x / 1024, y / 1024) for x, y in PULSE_POINTS]
PULSE_W = 44 / 1024

GREEN_TOP, GREEN_BOTTOM = (100, 227, 131), (5, 133, 52)  # the icon's gradient fill
PULSE_GREEN = (19, 154, 68)
WHITE = (255, 255, 255)


def clamp(x: float) -> float:
    return 0.0 if x < 0 else 1.0 if x > 1 else x


def segment_distance(px: float, py: float, a: tuple[float, float], b: tuple[float, float]) -> float:
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    t = clamp(((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def pulse_distance(x: float, y: float) -> float:
    return min(segment_distance(x, y, PULSE[k], PULSE[k + 1]) for k in range(len(PULSE) - 1))


def blend(color: list[float], ink: tuple[int, int, int], alpha: float) -> list[float]:
    return [c * (1 - alpha) + i * alpha for c, i in zip(color, ink, strict=True)]


def render(size: int, style: str, scale: float = 1.0) -> bytes:
    """RGBA rows: "icon" (full-bleed, on green) or "badge" (the light, white on clear).

    `scale` < 1 shrinks the mark about the centre (the maskable icon's safe zone)."""
    px = 1.0 / size
    edge = px / scale  # one pixel, in the mark's own units

    def cover(dist: float) -> float:
        return clamp(0.5 - dist / edge)

    rows = bytearray()
    for j in range(size):
        rows.append(0)  # PNG filter: none
        for i in range(size):
            x = 0.5 + ((i + 0.5) * px - 0.5) / scale
            y = 0.5 + ((j + 0.5) * px - 0.5) / scale
            d = math.hypot(x - 0.5, y - 0.5)
            light = cover(d - LIGHT_R)
            pulse = cover(pulse_distance(x, y) - PULSE_W / 2) if d < LIGHT_R else 0.0
            if style == "badge":
                rows += bytes([255, 255, 255, round(light * (1 - pulse) * 255)])
                continue
            t = (j + 0.5) * px
            color = [GREEN_TOP[k] + (GREEN_BOTTOM[k] - GREEN_TOP[k]) * t for k in range(3)]
            color = blend(color, WHITE, OUTER_ALPHA * cover(abs(d - OUTER_R) - OUTER_W / 2))
            color = blend(color, WHITE, INNER_ALPHA * cover(abs(d - INNER_R) - INNER_W / 2))
            color = blend(color, WHITE, light)
            color = blend(color, PULSE_GREEN, pulse)
            rows += bytes(round(c) for c in color) + b"\xff"
    return bytes(rows)


def png(size: int, raw: bytes, *, alpha: bool = True) -> bytes:
    """Encode filtered RGBA rows (or RGB with alpha=False: Home Screen icons must be opaque)."""
    if not alpha:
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
        (OUT / name).write_bytes(png(size, render(size, "icon", scale), alpha=False))
    (OUT / "badge-72.png").write_bytes(png(72, render(72, "badge", 1.15)))
    print(f"Wrote {len(web) + 1} icons to {OUT}")

    if ICTOOL.exists():
        # Apple's own renderer, so the login screen shows exactly the Home Screen icon.
        args = [str(ICTOOL), str(ICON), "--export-preview", "iOS", "Light", "1024", "1024", "1"]
        subprocess.run([*args, str(MARK)], check=True, capture_output=True)  # noqa: S603
        print(f"Rendered the app icon to {MARK}")
    else:
        print("Icon Composer not found; kept the existing login mark")


if __name__ == "__main__":
    main()
