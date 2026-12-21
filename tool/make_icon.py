#!/usr/bin/env python3
"""Draws the Pocket SSH icon and the store graphics from scratch.

The pictures are committed; run this only to change them (needs Pillow):

    python3 tool/make_icon.py

Writes:
  assets/icon/icon.png             1024 px app icon (iPhone, older Android)
  assets/icon/foreground.png       1024 px Android adaptive icon foreground
  assets/icon/monochrome.png       1024 px Android themed (one-colour) icon
  fastlane/metadata/android/en-US/images/icon.png            512 px
  fastlane/metadata/android/en-US/images/featureGraphic.png  1024 x 500

The design: a jeans pocket, with stitching, holding a terminal prompt.
"""
import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
NAVY = (15, 42, 58)        # background, and the prompt
TEAL = (43, 181, 160)      # the pocket
STITCH = (160, 232, 220)   # the stitching
SS = 4                     # supersampling factor for smooth edges


def pocket_points(x0, y0, w, h):
    """The outline of a jeans pocket: straight top and sides, pointed bottom."""
    side = h * 0.70
    return [
        (x0, y0),
        (x0 + w, y0),
        (x0 + w, y0 + side),
        (x0 + w / 2, y0 + h),
        (x0, y0 + side),
    ]


def inset(points, d):
    """Moves each edge of a convex polygon inwards by d (simple offset)."""
    import math
    n = len(points)
    lines = []
    for i in range(n):
        (x1, y1), (x2, y2) = points[i], points[(i + 1) % n]
        dx, dy = x2 - x1, y2 - y1
        length = math.hypot(dx, dy)
        nx, ny = -dy / length, dx / length  # inward for clockwise points (y down)
        lines.append(((x1 + nx * d, y1 + ny * d), (x2 + nx * d, y2 + ny * d)))
    out = []
    for i in range(n):
        (a1, a2), (b1, b2) = lines[i - 1], lines[i]
        # Intersect line a with line b.
        x1, y1 = a1
        x2, y2 = a2
        x3, y3 = b1
        x4, y4 = b2
        den = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
        px = ((x1 * y2 - y1 * x2) * (x3 - x4) - (x1 - x2) * (x3 * y4 - y3 * x4)) / den
        py = ((x1 * y2 - y1 * x2) * (y3 - y4) - (y1 - y2) * (x3 * y4 - y3 * x4)) / den
        out.append((px, py))
    return out


def dashed_polygon(draw, points, dash, gap, width, fill):
    """Stitching: each edge starts and ends with a dash, spaced evenly."""
    import math
    n = len(points)
    for i in range(n):
        (x1, y1), (x2, y2) = points[i], points[(i + 1) % n]
        length = math.hypot(x2 - x1, y2 - y1)
        ux, uy = (x2 - x1) / length, (y2 - y1) / length
        count = max(1, round((length + gap) / (dash + gap)))
        step_gap = (length - count * dash) / (count - 1) if count > 1 else 0
        for k in range(count):
            t = k * (dash + step_gap)
            e = t + dash
            draw.line([(x1 + ux * t, y1 + uy * t), (x1 + ux * e, y1 + uy * e)], fill=fill, width=width)


def draw_pocket(draw, x0, y0, w, h):
    """A pocket of width w and height h with its top-left at (x0, y0)."""
    pts = pocket_points(x0, y0, w, h)
    draw.polygon(pts, fill=TEAL)
    s = w / 560  # sizes below are for a 560 px wide pocket
    dashed_polygon(draw, inset(pts, 34 * s), dash=34 * s, gap=20 * s, width=round(10 * s), fill=STITCH)
    # The prompt: a chevron and a cursor.
    lw = round(52 * s)
    cx, cy = x0 + w * 0.40, y0 + h * 0.44
    arm = 92 * s
    draw.line([(cx - arm * 0.55, cy - arm), (cx + arm * 0.45, cy), (cx - arm * 0.55, cy + arm)],
              fill=NAVY, width=lw, joint="curve")
    for x, y in [(cx - arm * 0.55, cy - arm), (cx - arm * 0.55, cy + arm)]:
        draw.ellipse([x - lw / 2, y - lw / 2, x + lw / 2, y + lw / 2], fill=NAVY)
    ux = cx + arm * 0.95
    draw.rounded_rectangle([ux, cy + arm - lw / 2, ux + 150 * s, cy + arm + lw / 2], radius=lw / 2, fill=NAVY)


def render(size, background, pocket_width):
    big = size * SS
    img = Image.new("RGBA", (big, big), background)
    d = ImageDraw.Draw(img)
    w = pocket_width * SS
    h = w * 1.0
    draw_pocket(d, (big - w) / 2, (big - h) / 2 + big * 0.01, w, h)
    return img.resize((size, size), Image.LANCZOS)


def feature_graphic():
    w, h = 1024, 500
    img = Image.new("RGB", (w * SS, h * SS), NAVY)
    d = ImageDraw.Draw(img)
    pw = 280
    draw_pocket(d, 90 * SS, (h - pw) / 2 * SS, pw * SS, pw * SS)
    font_dir = pathlib.Path("/usr/share/fonts/truetype/dejavu")
    title = ImageFont.truetype(str(font_dir / "DejaVuSans-Bold.ttf"), 80 * SS)
    sub = ImageFont.truetype(str(font_dir / "DejaVuSans.ttf"), 32 * SS)
    x = 440 * SS
    d.text((x, 160 * SS), "Pocket SSH", font=title, fill=(255, 255, 255))
    d.text((x + 4 * SS, 270 * SS), "SSH from your phone.", font=sub, fill=STITCH)
    d.text((x + 4 * SS, 315 * SS), "Free, no ads, no accounts.", font=sub, fill=STITCH)
    right = d.textbbox((x, 160 * SS), "Pocket SSH", font=title)[2]
    assert right < (w - 40) * SS, "title too wide"
    return img.resize((w, h), Image.LANCZOS)


def main():
    icons = ROOT / "assets/icon"
    icons.mkdir(parents=True, exist_ok=True)
    full = render(1024, NAVY + (255,), 600).convert("RGB")
    full.save(icons / "icon.png", optimize=True)
    # Adaptive icon: flutter_launcher_icons insets it by 16 % on each side,
    # and launchers show the middle 2/3 of that. A 580 px pocket then fills
    # the visible part about as much as in icon.png, inside the safe zone.
    render(1024, (0, 0, 0, 0), 580).save(icons / "foreground.png", optimize=True)
    # Android 13 themed icon: one colour, the launcher tints it. The pocket
    # is solid; the stitching and the prompt are cut out of it.
    fg = render(1024, (0, 0, 0, 0), 580)
    r, g, b, alpha = fg.split()
    teal_ish = Image.eval(g, lambda v: 255 if v > 150 else 0)  # pocket teal and stitching
    stitch = Image.eval(r, lambda v: 255 if v > 100 else 0)   # stitching is the only light red
    from PIL import ImageChops
    mask = ImageChops.subtract(ImageChops.multiply(alpha, teal_ish), stitch)
    mono = Image.new("RGBA", fg.size, (255, 255, 255, 0))
    mono.putalpha(mask)
    mono.save(icons / "monochrome.png", optimize=True)
    store = ROOT / "fastlane/metadata/android/en-US/images"
    store.mkdir(parents=True, exist_ok=True)
    full.resize((512, 512), Image.LANCZOS).save(store / "icon.png", optimize=True)
    feature_graphic().save(store / "featureGraphic.png", optimize=True)
    print("Wrote", icons, "and", store)


if __name__ == "__main__":
    main()
