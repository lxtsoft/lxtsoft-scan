#!/usr/bin/env python3
"""Generate placeholder AppIcon PNGs for the LXTsoftScan asset catalog.

Only uses the Python standard library (zlib + struct) so it can run on any
platform without Pillow. The generated icon is a clean blue gradient with a
white document sheet and four scan-frame corner brackets. Replace the PNGs
with a designer-provided icon before App Store submission if desired.

Usage:
    python scripts/generate_app_icon.py
"""
import json
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICON_DIR = os.path.join(
    ROOT, "LXTsoftScan", "Resources", "Assets.xcassets", "AppIcon.appiconset"
)

# (size in points, scale, pixel size, filename)
SLOTS = [
    ("20x20", "2x", 40, "icon_20@2x.png"),
    ("20x20", "3x", 60, "icon_20@3x.png"),
    ("29x29", "2x", 58, "icon_29@2x.png"),
    ("29x29", "3x", 87, "icon_29@3x.png"),
    ("40x40", "2x", 80, "icon_40@2x.png"),
    ("40x40", "3x", 120, "icon_40@3x.png"),
    ("60x60", "2x", 120, "icon_60@2x.png"),
    ("60x60", "3x", 180, "icon_60@3x.png"),
    ("1024x1024", "1x", 1024, "icon_1024.png"),
]


def clamp(v, lo, hi):
    return lo if v < lo else hi if v > hi else v


def smooth(edge0, edge1, x):
    if edge1 == edge0:
        return 0.0 if x < edge0 else 1.0
    t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def rounded_box_sdf(px, py, cx, cy, hw, hh, r):
    dx = abs(px - cx) - hw + r
    dy = abs(py - cy) - hh + r
    outside = (max(dx, 0.0) ** 2 + max(dy, 0.0) ** 2) ** 0.5
    inside = min(max(dx, dy), 0.0)
    return outside + inside - r


def blend(dst, src, alpha):
    return (
        dst[0] + (src[0] - dst[0]) * alpha,
        dst[1] + (src[1] - dst[1]) * alpha,
        dst[2] + (src[2] - dst[2]) * alpha,
    )


def render(size):
    """Return raw RGB bytes for a size x size icon."""
    # Shapes in normalized [0, 1] coordinates.
    sheet = (0.5, 0.525, 0.215, 0.285, 0.055)  # cx, cy, hw, hh, r
    bars = [
        (0.355, 0.075, (0.20, 0.47, 0.94)),
        (0.455, 0.085, (0.36, 0.53, 0.90)),
        (0.545, 0.065, (0.36, 0.53, 0.90)),
        (0.635, 0.080, (0.36, 0.53, 0.90)),
    ]
    fx0, fx1 = 0.105, 0.895
    fy0, fy1 = 0.125, 0.875
    arm = 0.135
    thick = 0.034
    br = 0.014

    horizontal_arms = [
        (fx0 + arm / 2, fy0 + thick / 2, arm / 2, thick / 2),
        (fx1 - arm / 2, fy0 + thick / 2, arm / 2, thick / 2),
        (fx0 + arm / 2, fy1 - thick / 2, arm / 2, thick / 2),
        (fx1 - arm / 2, fy1 - thick / 2, arm / 2, thick / 2),
    ]
    vertical_arms = [
        (fx0 + thick / 2, fy0 + arm / 2, thick / 2, arm / 2),
        (fx1 - thick / 2, fy0 + arm / 2, thick / 2, arm / 2),
        (fx0 + thick / 2, fy1 - arm / 2, thick / 2, arm / 2),
        (fx1 - thick / 2, fy1 - arm / 2, thick / 2, arm / 2),
    ]

    white = (1.0, 1.0, 1.0)
    out = bytearray(size * size * 3)
    pos = 0
    inv = 1.0 / size

    for iy in range(size):
        py = (iy + 0.5) * inv
        for ix in range(size):
            px = (ix + 0.5) * inv

            # Diagonal blue gradient background.
            t = clamp((px * 0.35 + py * 0.85), 0.0, 1.0)
            r = 0.135 + (0.045 - 0.135) * t
            g = 0.470 + (0.250 - 0.470) * t
            b = 0.965 + (0.760 - 0.965) * t
            col = (r, g, b)

            # Soft top-left highlight.
            hl = clamp(1.0 - ((px - 0.18) ** 2 + (py - 0.12) ** 2) ** 0.5 / 0.55, 0.0, 1.0)
            col = blend(col, (1.0, 1.0, 1.0), 0.10 * hl * hl)

            # Sheet shadow.
            sh = rounded_box_sdf(px, py, sheet[0], sheet[1] + 0.018, sheet[2], sheet[3], sheet[4])
            if sh < 0.045:
                sa = 0.28 * (1.0 - smooth(0.0, 0.045, sh))
                col = blend(col, (0.01, 0.07, 0.25), sa)

            # Document sheet.
            sd = rounded_box_sdf(px, py, sheet[0], sheet[1], sheet[2], sheet[3], sheet[4])
            if sd < 0.004:
                a = 1.0 - smooth(-inv, inv, sd)
                col = blend(col, (0.985, 0.990, 1.0), 0.97 * a)

            # Text/accent bars on the sheet.
            if 0.30 < py < 0.70 and 0.25 < px < 0.75:
                for cy, hw, bc in bars:
                    bd = rounded_box_sdf(px, py, 0.5, cy, hw, 0.014, 0.013)
                    if bd < 0.006:
                        a = 1.0 - smooth(-inv, inv, bd)
                        col = blend(col, bc, 0.95 * a)

            # Scan-frame corner brackets.
            if not (fx0 - 0.01 < px < fx1 + 0.01 and fy0 - 0.01 < py < fy1 + 0.01):
                pass
            else:
                d = 1.0
                for cx, cy, hw, hh in horizontal_arms:
                    s = rounded_box_sdf(px, py, cx, cy, hw, hh, br)
                    if s < d:
                        d = s
                for cx, cy, hw, hh in vertical_arms:
                    s = rounded_box_sdf(px, py, cx, cy, hw, hh, br)
                    if s < d:
                        d = s
                if d < 0.006:
                    a = 1.0 - smooth(-inv, inv, d)
                    col = blend(col, white, a)

            out[pos] = int(clamp(col[0], 0.0, 1.0) * 255.0 + 0.5)
            out[pos + 1] = int(clamp(col[1], 0.0, 1.0) * 255.0 + 0.5)
            out[pos + 2] = int(clamp(col[2], 0.0, 1.0) * 255.0 + 0.5)
            pos += 3
    return bytes(out)


def write_png(path, size, rgb):
    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw = bytearray()
    stride = size * 3
    for y in range(size):
        raw.append(0)  # filter type 0 (None)
        raw.extend(rgb[y * stride:(y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )
    with open(path, "wb") as f:
        f.write(png)


def main():
    os.makedirs(ICON_DIR, exist_ok=True)
    rendered = {}
    for size in sorted({slot[2] for slot in SLOTS}):
        print("rendering {}x{} ...".format(size, size))
        rendered[size] = render(size)

    images = []
    for pt, scale, px, fname in SLOTS:
        write_png(os.path.join(ICON_DIR, fname), px, rendered[px])
        images.append(
            {
                "filename": fname,
                "idiom": "iphone",
                "scale": scale,
                "size": pt,
            }
        )
        if pt == "1024x1024":
            images[-1]["idiom"] = "ios-marketing"

    contents = {
        "images": images,
        "info": {"author": "xcode", "version": 1},
    }
    with open(os.path.join(ICON_DIR, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump(contents, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print("done:", ICON_DIR)


if __name__ == "__main__":
    main()
