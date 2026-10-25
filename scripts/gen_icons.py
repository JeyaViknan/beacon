"""Render Beacon's web icons (PNG) with no image libraries: signed-distance shapes + zlib.

    python scripts/gen_icons.py

The mark is a status lamp, like the indicator light on good hardware: a green glass lens, lit
from inside, in a graphite bezel on brushed aluminium. Green is Beacon's "all up". It is
Beacon's own drawing (Apple doesn't allow SF Symbols in app icons).

The iPhone app's icon is the Icon Composer document ios/Beacon/AppIcon.icon: the bezel, the
lit core and the glass lens as separate layers (ADR 0017), which iOS renders as Liquid Glass
with its dark, tinted and clear versions. This script draws a flat version of the same shapes,
coloured to match Apple's render, for the web app, which needs full-bleed squares:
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

# The same geometry as the AppIcon.icon layers (1024-pt canvas, all centred), in 0..1 units.
BEZEL_R = 318 / 1024
LENS_R = 246 / 1024
CORE_R = 118 / 1024

# Colours sampled from Icon Composer's render, so the flat icon matches the glass one.
METAL_TOP, METAL_BOTTOM = (244, 245, 247), (203, 204, 208)  # brushed aluminium fill
BEZEL = (44, 44, 46)
LENS_TOP, LENS_BOTTOM = (107, 210, 107), (79, 160, 85)  # glass lit from above
CORE = (120, 216, 123)


def clamp(x: float) -> float:
    return 0.0 if x < 0 else 1.0 if x > 1 else x


def mix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[float, ...]:
    return tuple(a[k] + (b[k] - a[k]) * t for k in range(3))


def blend(color: tuple[float, ...], ink: tuple[float, ...], alpha: float) -> tuple[float, ...]:
    return tuple(c * (1 - alpha) + i * alpha for c, i in zip(color, ink, strict=True))


def render(size: int, style: str, scale: float = 1.0) -> bytes:
    """RGBA rows: "icon" (full-bleed) or "badge" (bezel ring and core, white on clear).

    `scale` < 1 shrinks the mark about the centre (the maskable icon's safe zone)."""
    px = 1.0 / size
    edge = px / scale  # one pixel, in the mark's own units

    def cover(dist: float) -> float:
        return clamp(0.5 - dist / edge)

    rows = bytearray()
    for j in range(size):
        rows.append(0)  # PNG filter: none
        t = (j + 0.5) * px
        for i in range(size):
            x = 0.5 + ((i + 0.5) * px - 0.5) / scale
            y = 0.5 + (t - 0.5) / scale
            d = math.hypot(x - 0.5, y - 0.5)
            bezel, lens, core = cover(d - BEZEL_R), cover(d - LENS_R), cover(d - CORE_R)
            if style == "badge":
                ring = bezel * (1 - lens)
                rows += bytes([255, 255, 255, round(max(ring, core) * 255)])
                continue
            color = mix(METAL_TOP, METAL_BOTTOM, t)
            color = blend(color, BEZEL, bezel)
            lens_y = clamp((y - (0.5 - LENS_R)) / (2 * LENS_R))
            color = blend(color, mix(LENS_TOP, LENS_BOTTOM, lens_y), lens)
            color = blend(color, CORE, core)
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
    (OUT / "badge-72.png").write_bytes(png(72, render(72, "badge", 1.3)))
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
