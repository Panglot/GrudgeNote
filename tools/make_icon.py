"""Generates the Grudge Note icons: a black notebook with a red blackletter title.

Outputs (relative to the addon folder):
  Media/icon.tga          128x128, transparent, used in-game (toc IconTexture, minimap button)
  art/curseforge-icon.png 512x512, dark background, for the CurseForge project avatar

Usage: python tools/make_icon.py   (needs Pillow; uses the Old English Text MT font from Windows)
"""
import os
import random
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageChops

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT = r"C:\Windows\Fonts\OLDENGL.TTF"
S = 2048  # master resolution, downscaled for each output

RED = (200, 16, 24)
RED_DARK = (90, 0, 6)
COVER = (18, 16, 18)
PAGES = (226, 216, 196)


def leather(size, seed=7):
    """Subtle grain so the cover does not read as flat black."""
    rnd = random.Random(seed)
    w, h = size
    noise = Image.new("L", (w // 8, h // 8))
    noise.putdata([rnd.randint(0, 255) for _ in range(noise.width * noise.height)])
    noise = noise.resize(size, Image.BICUBIC).filter(ImageFilter.GaussianBlur(3))
    return noise


def text_layer(lines, box, fill, font_path):
    """Fits lines of text into box (x0, y0, x1, y1), centered, returns an RGBA layer."""
    x0, y0, x1, y1 = box
    bw, bh = x1 - x0, y1 - y0
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    size = 10
    while True:
        f = ImageFont.truetype(font_path, size + 8)
        bbs = [d.textbbox((0, 0), t, font=f) for t in lines]
        widest = max(b[2] - b[0] for b in bbs)
        total = sum(b[3] - b[1] for b in bbs) * 1.18
        if widest > bw or total > bh:
            break
        size += 8
    f = ImageFont.truetype(font_path, size)
    bbs = [d.textbbox((0, 0), t, font=f) for t in lines]
    heights = [b[3] - b[1] for b in bbs]
    gap = sum(heights) * 0.18 / max(1, len(lines) - 1) if len(lines) > 1 else 0
    y = y0 + (bh - (sum(heights) + gap * (len(lines) - 1))) / 2
    for t, b, hgt in zip(lines, bbs, heights):
        x = x0 + (bw - (b[2] - b[0])) / 2 - b[0]
        d.text((x, y - b[1]), t, font=f, fill=fill)
        y += hgt + gap
    return layer


def notebook(lines, title_box):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # Book footprint
    L, T, R, B = int(S * 0.17), int(S * 0.08), int(S * 0.85), int(S * 0.94)
    rad = int(S * 0.025)

    # Drop shadow
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle((L + 30, T + 40, R + 50, B + 40), rad, fill=(0, 0, 0, 170))
    img = Image.alpha_composite(img, sh.filter(ImageFilter.GaussianBlur(40)))
    d = ImageDraw.Draw(img)

    # Page block peeking out on the right and bottom
    pd = int(S * 0.035)
    d.rounded_rectangle((L + pd, T + pd, R + pd, B + pd), rad, fill=(150, 140, 125))
    d.rounded_rectangle((L + pd // 2, T + pd // 2, R + pd * 0.8, B + pd * 0.8), rad, fill=PAGES)
    for i in range(1, 9):  # page lines on the edges
        o = pd // 2 + i * (pd * 0.3 // 9)
        d.line((R + o, T + pd, R + o, B), fill=(190, 178, 158), width=3)
        d.line((L + pd, B + o, R, B + o), fill=(190, 178, 158), width=3)

    # Cover with leather grain
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((L, T, R, B), rad, fill=255)
    grain = leather((S, S))
    cover = Image.merge("RGB", [ImageChops.add(Image.new("L", (S, S), c), grain.point(lambda v: v // 14)) for c in COVER])
    # soft highlight towards the top-left
    hl = Image.new("L", (S, S), 0)
    ImageDraw.Draw(hl).ellipse((L - S * 0.3, T - S * 0.4, R * 0.9, B * 0.6), fill=28)
    hl = hl.filter(ImageFilter.GaussianBlur(S * 0.12))
    cover = ImageChops.add(cover, Image.merge("RGB", [hl, hl, hl]))
    img.paste(cover, (0, 0), mask)
    d = ImageDraw.Draw(img)

    # Spine band on the left
    sp = int(S * 0.075)
    spine = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(spine)
    sd.rectangle((L, T, L + sp, B), fill=(8, 7, 8, 255))
    sd.line((L + sp, T, L + sp, B), fill=(55, 50, 52, 255), width=6)
    sd.line((L + sp * 0.35, T, L + sp * 0.35, B), fill=(40, 36, 38, 255), width=4)
    spine_mask = ImageChops.multiply(spine.getchannel("A"), mask)
    spine.putalpha(spine_mask)
    img = Image.alpha_composite(img, spine)
    d = ImageDraw.Draw(img)

    # Thin red frame inset on the cover
    fi = int(S * 0.04)
    d.rounded_rectangle((L + sp + fi, T + fi, R - fi, B - fi), rad // 2, outline=RED_DARK + (255,), width=10)

    # Title: dark offset shadow, red glow, red text
    tb = (L + sp + title_box[0] * (R - L - sp), T + title_box[1] * (B - T),
          L + sp + title_box[2] * (R - L - sp), T + title_box[3] * (B - T))
    shadow = text_layer(lines, tb, (0, 0, 0, 255), FONT)
    shadow = ImageChops.offset(shadow, 10, 14).filter(ImageFilter.GaussianBlur(6))
    glow = text_layer(lines, tb, RED + (150,), FONT).filter(ImageFilter.GaussianBlur(S * 0.012))
    title = text_layer(lines, tb, RED + (255,), FONT)
    for layer in (shadow, glow, title):
        img = Image.alpha_composite(img, layer)
    return img


def background():
    bg = Image.new("RGBA", (S, S), (14, 4, 6, 255))
    v = Image.new("L", (S, S), 0)
    ImageDraw.Draw(v).ellipse((S * 0.05, S * 0.05, S * 0.95, S * 0.95), fill=255)
    v = v.filter(ImageFilter.GaussianBlur(S * 0.15))
    glow = Image.new("RGBA", (S, S), (70, 8, 12, 255))
    return Image.composite(glow, bg, v)


def main():
    os.makedirs(os.path.join(ROOT, "Media"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "art"), exist_ok=True)

    # CurseForge: full title, on a dark red vignette
    big = notebook(["Grudge", "Note"], (0.06, 0.12, 0.94, 0.62))
    cf = Image.alpha_composite(background(), big)
    cf.resize((512, 512), Image.LANCZOS).convert("RGB").save(os.path.join(ROOT, "art", "curseforge-icon.png"))

    # In-game: words are unreadable at icon size, so a single large "G"
    small = notebook(["G"], (0.08, 0.1, 0.92, 0.9))
    small.resize((128, 128), Image.LANCZOS).save(os.path.join(ROOT, "Media", "icon.tga"))
    small.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "art", "icon-ingame-preview.png"))


if __name__ == "__main__":
    main()
