#!/usr/bin/env python3
"""Generate Nocturne Music's icon and logo PNGs.

Flat shapes only, no gradients: warm ink, one amber accent, paper.
Run from the repository root:  python3 tools/generate_icons.py
Requires Pillow (pip install pillow).
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
INK = (13, 12, 10)        # #0D0C0A
AMBER = (217, 140, 41)    # #D98C29
PAPER = (244, 239, 230)   # #F4EFE6
RING = (52, 49, 44)       # groove lines on ink

SS = 4  # supersampling factor, downscaled with Lanczos


def canvas(size, colour):
    return Image.new("RGB", (size * SS, size * SS), colour)


def finish(img, size, path):
    img.resize((size, size), Image.LANCZOS).save(path)
    print("wrote", path.relative_to(ROOT), f"{size}x{size}")


def crescent(draw, cx, cy, r, colour, bg):
    """Amber crescent: a disc with an offset disc of background cut out."""
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=colour)
    cut_r = r * 0.84
    cut_cx, cut_cy = cx + r * 0.44, cy - r * 0.13
    draw.ellipse([cut_cx - cut_r, cut_cy - cut_r,
                  cut_cx + cut_r, cut_cy + cut_r], fill=bg)


def play_triangle(draw, cx, cy, h, colour):
    w = h * 0.86
    draw.polygon([(cx - w / 2, cy - h / 2),
                  (cx - w / 2, cy + h / 2),
                  (cx + w / 2, cy)], fill=colour)


def letter_n(draw, cx, cy, h, colour):
    """Block capital N as three bars and a diagonal."""
    w = h * 0.78
    bar = h * 0.24
    x0, x1 = cx - w / 2, cx + w / 2
    y0, y1 = cy - h / 2, cy + h / 2
    draw.rectangle([x0, y0, x0 + bar, y1], fill=colour)
    draw.rectangle([x1 - bar, y0, x1, y1], fill=colour)
    draw.polygon([(x0, y0), (x0 + bar, y0), (x1, y1), (x1 - bar, y1)],
                 fill=colour)


def app_icon(size):
    img = canvas(size, INK)
    d = ImageDraw.Draw(img)
    s = size * SS
    crescent(d, s * 0.42, s * 0.50, s * 0.29, AMBER, INK)
    play_triangle(d, s * 0.64, s * 0.50, s * 0.22, AMBER)
    return img


def vinyl_icon(size):
    img = canvas(size, INK)
    d = ImageDraw.Draw(img)
    s = size * SS
    for frac in (0.46, 0.41, 0.36, 0.31):
        r = s * frac
        d.ellipse([s / 2 - r, s / 2 - r, s / 2 + r, s / 2 + r],
                  outline=RING, width=max(1, int(s * 0.004)))
    r = s * 0.24
    d.ellipse([s / 2 - r, s / 2 - r, s / 2 + r, s / 2 + r], fill=AMBER)
    letter_n(d, s * 0.50, s * 0.50, s * 0.26, INK)
    play_triangle(d, s * 0.50, s * 0.50, s * 0.10, PAPER)
    return img


def retro_icon(size):
    img = canvas(size, PAPER)
    d = ImageDraw.Draw(img)
    s = size * SS
    # Screen
    d.rounded_rectangle([s * 0.14, s * 0.10, s * 0.86, s * 0.40],
                        radius=s * 0.05, fill=INK)
    letter_n(d, s * 0.47, s * 0.25, s * 0.17, AMBER)
    crescent(d, s * 0.63, s * 0.20, s * 0.045, AMBER, INK)
    # Click wheel
    cx, cy, r = s * 0.50, s * 0.68, s * 0.24
    d.ellipse([cx - r, cy - r, cx + r, cy + r],
              outline=AMBER, width=int(s * 0.045))
    r2 = s * 0.11
    d.ellipse([cx - r2, cy - r2, cx + r2, cy + r2], fill=INK)
    play_triangle(d, cx, cy, s * 0.09, PAPER)
    return img


APP_ICONS = {
    "icon-20@2x.png": 40, "icon-20@3x.png": 60,
    "icon-29@2x.png": 58, "icon-29@3x.png": 87,
    "icon-40@2x.png": 80, "icon-40@3x.png": 120,
    "icon-60@2x.png": 120, "icon-60@3x.png": 180,
    "icon-ipad-20@1x.png": 20, "icon-ipad-20@2x.png": 40,
    "icon-ipad-29@1x.png": 29, "icon-ipad-29@2x.png": 58,
    "icon-ipad-40@1x.png": 40, "icon-ipad-40@2x.png": 80,
    "icon-ipad-76@1x.png": 76, "icon-ipad-76@2x.png": 152,
    "icon-ipad-83.5@2x.png": 167, "icon-1024.png": 1024,
}

LOGOS = {"NocturneLogo@1x.png": 256, "NocturneLogo@2x.png": 512,
         "NocturneLogo@3x.png": 768}


def main():
    icon_dir = ROOT / "GridMusic/Assets.xcassets/AppIcon.appiconset"
    logo_dir = ROOT / "GridMusic/Assets.xcassets/NocturneLogo.imageset"
    icon_dir.mkdir(parents=True, exist_ok=True)
    logo_dir.mkdir(parents=True, exist_ok=True)
    for name, size in APP_ICONS.items():
        finish(app_icon(size), size, icon_dir / name)
    for name, size in LOGOS.items():
        finish(app_icon(size), size, logo_dir / name)
    for name, size, maker in (("RetroIcon@2x.png", 120, retro_icon),
                              ("RetroIcon@3x.png", 180, retro_icon),
                              ("VinylIcon@2x.png", 120, vinyl_icon),
                              ("VinylIcon@3x.png", 180, vinyl_icon)):
        finish(maker(size), size, ROOT / "GridMusic" / name)


if __name__ == "__main__":
    main()
