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
    generate_previews()



# --- README design previews -------------------------------------------------
# Faithful renders of the app's design language (ink/paper/amber, serif
# display titles, flat surfaces) for the README gallery. They are design
# previews, not device screenshots.

from PIL import ImageFont

SERIF = ["/System/Library/Fonts/Supplemental/Georgia.ttf",
         "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf"]
SERIF_BOLD = ["/System/Library/Fonts/Supplemental/Georgia Bold.ttf",
              "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"]
SANS = ["/System/Library/Fonts/Supplemental/Arial.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"]
SANS_BOLD = ["/System/Library/Fonts/Supplemental/Arial Bold.ttf",
             "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"]

MUTED_LIGHT = (122, 114, 102)
MUTED_DARK = (158, 150, 138)
HAIRLINE_LIGHT = (222, 214, 200)
HAIRLINE_DARK = (46, 43, 38)
SURFACE_LIGHT = (255, 252, 246)
SURFACE_DARK = (28, 26, 22)
TEXT_LIGHT = (26, 23, 19)
TEXT_DARK = (244, 239, 230)

ART = [(176, 96, 58), (84, 104, 92), (70, 84, 120), (150, 118, 62),
       (112, 76, 96), (64, 96, 104)]


def font(paths, size):
    for path in paths:
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


def artwork(draw, box, colour, initial, radius=18):
    draw.rounded_rectangle(box, radius=radius, fill=colour)
    size = int((box[2] - box[0]) * 0.52)
    f = font(SERIF, size)
    cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
    draw.text((cx, cy), initial, font=f, fill=PAPER, anchor="mm")


def status_bar(draw, w, colour):
    draw.text((56, 44), "9:41", font=font(SANS_BOLD, 30), fill=colour,
              anchor="lm")
    for i in range(4):
        x = w - 150 + i * 14
        draw.rounded_rectangle([x, 56 - i * 5, x + 8, 58],
                               radius=2, fill=colour)
    draw.rounded_rectangle([w - 84, 38, w - 40, 58], radius=6,
                           outline=colour, width=2)
    draw.rounded_rectangle([w - 80, 42, w - 52, 54], radius=3, fill=colour)


def tab_bar(draw, w, h, bg, hairline, active, inactive):
    y = h - 150
    draw.rectangle([0, y, w, h], fill=bg)
    draw.line([0, y, w, y], fill=hairline, width=2)
    labels = ["Home", "Library", "Search", "Settings"]
    for i, label in enumerate(labels):
        cx = w * (i + 0.5) / 4
        colour = AMBER if i == active else inactive
        if i == 0:
            draw.polygon([(cx - 22, y + 52), (cx, y + 30), (cx + 22, y + 52)],
                         outline=colour, width=4)
            draw.rectangle([cx - 16, y + 50, cx + 16, y + 76],
                           outline=colour, width=4)
        elif i == 1:
            for j in range(3):
                draw.line([cx - 20, y + 38 + j * 18, cx + 20, y + 38 + j * 18],
                          fill=colour, width=4)
        elif i == 2:
            draw.ellipse([cx - 20, y + 30, cx + 12, y + 62],
                         outline=colour, width=4)
            draw.line([cx + 8, y + 58, cx + 24, y + 76], fill=colour, width=4)
        else:
            draw.ellipse([cx - 18, y + 32, cx + 18, y + 68],
                         outline=colour, width=4)
            draw.ellipse([cx - 6, y + 44, cx + 6, y + 56], fill=colour)
        draw.text((cx, y + 108), label, font=font(SANS, 24), fill=colour,
                  anchor="mm")
    draw.rounded_rectangle([w / 2 - 70, h - 18, w / 2 + 70, h - 9],
                           radius=5, fill=inactive)


def mini_player(draw, w, y, surface, hairline, text, muted):
    draw.rounded_rectangle([28, y, w - 28, y + 118], radius=24,
                           fill=surface, outline=hairline, width=2)
    artwork(draw, [48, y + 19, 128, y + 99], ART[0], "M", radius=12)
    draw.text((152, y + 42), "Midnight Raga", font=font(SANS_BOLD, 30),
              fill=text, anchor="lm")
    draw.text((152, y + 80), "Aarav Menon", font=font(SANS, 26),
              fill=muted, anchor="lm")
    play_triangle(draw, w - 84, y + 59, 40, AMBER)


def track_row(draw, w, y, title, artist, colour, initial, text, muted,
              hairline):
    artwork(draw, [48, y, 140, y + 92], colour, initial, radius=12)
    draw.text((168, y + 30), title, font=font(SANS_BOLD, 30), fill=text,
              anchor="lm")
    draw.text((168, y + 66), artist, font=font(SANS, 26), fill=muted,
              anchor="lm")
    draw.line([168, y + 116, w - 48, y + 116], fill=hairline, width=2)


def preview_home():
    w, h = 780, 1688
    img = Image.new("RGB", (w, h), PAPER)
    d = ImageDraw.Draw(img)
    status_bar(d, w, TEXT_LIGHT)
    d.text((48, 150), "Good evening", font=font(SERIF_BOLD, 58),
           fill=TEXT_LIGHT, anchor="lm")
    d.text((48, 212), "Pick up where you left off.",
           font=font(SANS, 30), fill=MUTED_LIGHT, anchor="lm")
    d.text((48, 300), "CONTINUE LISTENING", font=font(SANS_BOLD, 24),
           fill=AMBER, anchor="lm")
    artwork(d, [48, 340, 300, 592], ART[0], "M", radius=24)
    d.text((336, 420), "Midnight", font=font(SERIF_BOLD, 52),
           fill=TEXT_LIGHT, anchor="lm")
    d.text((336, 482), "Raga", font=font(SERIF_BOLD, 52),
           fill=TEXT_LIGHT, anchor="lm")
    d.text((336, 544), "Aarav Menon", font=font(SANS, 30),
           fill=MUTED_LIGHT, anchor="lm")
    d.text((48, 700), "RECENTLY PLAYED", font=font(SANS_BOLD, 24),
           fill=AMBER, anchor="lm")
    rows = [("Paper Moon", "The Night Trains", ART[1], "P"),
            ("Monsoon Letters", "Kavya Rao", ART[2], "M"),
            ("Amber Hour", "Field Recordings", ART[3], "A"),
            ("Slow Cinema", "Nila Verma", ART[4], "S")]
    for i, (t, a, c, ini) in enumerate(rows):
        track_row(d, w, 748 + i * 132, t, a, c, ini, TEXT_LIGHT,
                  MUTED_LIGHT, HAIRLINE_LIGHT)
    mini_player(d, w, h - 300, SURFACE_LIGHT, HAIRLINE_LIGHT,
                TEXT_LIGHT, MUTED_LIGHT)
    tab_bar(d, w, h, PAPER, HAIRLINE_LIGHT, 0, MUTED_LIGHT)
    return img


def preview_player():
    w, h = 780, 1688
    img = Image.new("RGB", (w, h), INK)
    d = ImageDraw.Draw(img)
    status_bar(d, w, TEXT_DARK)
    d.text((48, 140), "‹", font=font(SANS, 56), fill=TEXT_DARK, anchor="mm")
    d.text((w / 2, 140), "NOW PLAYING", font=font(SANS_BOLD, 24),
           fill=MUTED_DARK, anchor="mm")
    artwork(d, [70, 230, w - 70, 870], ART[0], "M", radius=28)
    d.text((70, 970), "Midnight Raga", font=font(SERIF_BOLD, 60),
           fill=TEXT_DARK, anchor="lm")
    d.text((70, 1036), "Aarav Menon — Night Sessions",
           font=font(SANS, 32), fill=MUTED_DARK, anchor="lm")
    d.rounded_rectangle([70, 1116, w - 70, 1124], radius=4,
                        fill=HAIRLINE_DARK)
    d.rounded_rectangle([70, 1116, 70 + (w - 140) * 0.42, 1124], radius=4,
                        fill=AMBER)
    d.text((70, 1168), "1:48", font=font(SANS, 26), fill=MUTED_DARK,
           anchor="lm")
    d.text((w - 70, 1168), "-2:31", font=font(SANS, 26), fill=MUTED_DARK,
            anchor="rm")
    cy = 1310
    for cx, flip in ((150, True), (w - 150, False)):
        for off in (0, 34):
            x = cx + (off if flip else -off)
            pts = [(x + (26 if flip else -26), cy - 30),
                   (x + (26 if flip else -26), cy + 30),
                   (x - (26 if flip else -26), cy)]
            d.polygon(pts, fill=TEXT_DARK)
    d.ellipse([w / 2 - 74, cy - 74, w / 2 + 74, cy + 74], fill=AMBER)
    d.rectangle([w / 2 - 30, cy - 34, w / 2 - 8, cy + 34], fill=INK)
    d.rectangle([w / 2 + 8, cy - 34, w / 2 + 30, cy + 34], fill=INK)
    chips = ["Lyrics", "EQ", "Sleep timer"]
    x = 70
    for chip in chips:
        tw = d.textlength(chip, font=font(SANS, 28)) + 52
        d.rounded_rectangle([x, 1452, x + tw, 1516], radius=32,
                            outline=HAIRLINE_DARK, width=2)
        d.text((x + tw / 2, 1484), chip, font=font(SANS, 28),
               fill=TEXT_DARK, anchor="mm")
        x += tw + 24
    d.text((w / 2, 1608), "“the city hums in amber light”",
           font=font(SERIF, 32), fill=MUTED_DARK, anchor="mm")
    return img


def preview_library():
    w, h = 780, 1688
    img = Image.new("RGB", (w, h), PAPER)
    d = ImageDraw.Draw(img)
    status_bar(d, w, TEXT_LIGHT)
    d.text((48, 150), "Library", font=font(SERIF_BOLD, 58),
           fill=TEXT_LIGHT, anchor="lm")
    d.rounded_rectangle([48, 216, w - 48, 300], radius=20,
                        fill=SURFACE_LIGHT, outline=HAIRLINE_LIGHT, width=2)
    d.ellipse([84, 240, 116, 272], outline=MUTED_LIGHT, width=4)
    d.line([110, 266, 128, 284], fill=MUTED_LIGHT, width=4)
    d.text((148, 258), "Songs, albums, playlists",
           font=font(SANS, 30), fill=MUTED_LIGHT, anchor="lm")
    d.rounded_rectangle([48, 340, w - 48, 452], radius=20, fill=AMBER)
    d.text((w / 2, 396), "Add music", font=font(SANS_BOLD, 34),
           fill=INK, anchor="mm")
    d.text((48, 540), "PLAYLISTS", font=font(SANS_BOLD, 24), fill=AMBER,
           anchor="lm")
    rows = [("Night Drive", "42 songs", ART[2], "N"),
            ("Morning Ragas", "18 songs", ART[3], "M"),
            ("Rainy Day", "27 songs", ART[5], "R"),
            ("Old Favourites", "63 songs", ART[4], "O"),
            ("Focus", "31 songs", ART[1], "F")]
    for i, (t, a, c, ini) in enumerate(rows):
        track_row(d, w, 588 + i * 132, t, a, c, ini, TEXT_LIGHT,
                  MUTED_LIGHT, HAIRLINE_LIGHT)
    mini_player(d, w, h - 300, SURFACE_LIGHT, HAIRLINE_LIGHT,
                TEXT_LIGHT, MUTED_LIGHT)
    tab_bar(d, w, h, PAPER, HAIRLINE_LIGHT, 1, MUTED_LIGHT)
    return img


def generate_previews():
    out = ROOT / "docs/screenshots"
    out.mkdir(parents=True, exist_ok=True)
    for name, maker in (("home.png", preview_home),
                        ("player.png", preview_player),
                        ("library.png", preview_library)):
        maker().save(out / name)
        print("wrote", (out / name).relative_to(ROOT))


if __name__ == "__main__":
    main()
