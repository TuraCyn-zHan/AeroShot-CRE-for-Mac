#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Generate a macOS-style app icon + menu bar template icon for AeroShot CRE for Mac."""
import os, subprocess, math
from PIL import Image, ImageDraw, ImageFilter, ImageChops

PY = "/Users/turacyn/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/python/bin/python3"
HERE = os.path.dirname(os.path.abspath(__file__))

SS = 2  # supersample factor
S = 1024 * SS


def round_rect_mask(size, box, radius):
    m = Image.new("L", size, 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle(box, radius=radius, fill=255)
    return m


def gradient(size, top, bottom):
    w, h = size
    img = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / (h - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        img.putpixel((0, y), c)
    return img.resize((w, h))


REF = os.path.join(HERE, "mac_window_ref.png")


def make_app_icon():
    """AeroShot CRE for Mac icon — mirrors the original Windows icon.

    Original: black/white checkerboard (transparency) background + a window
    zoomed in and cut off at the right/bottom edges, soft shadow. For macOS
    the window is a dark-mode macOS window (rounded corner, inset content
    border, sidebar divider, traffic lights, toolbar back-chevron pill).
    Geometry measured from the user's mockup (458x456 -> scaled to 1024).
    """
    W = 1024 * SS
    k = SS

    def px(v):
        return int(round(v * k))

    # --- checkerboard background (same cell rhythm as original: 23/256 of icon) ---
    img = Image.new("RGBA", (W, W), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)
    cell = int(round(23 / 256 * W + 0.5))
    n = W // cell + 2
    for j in range(n):
        for i in range(n):
            col = (0, 0, 0, 255) if (i + j) % 2 == 0 else (255, 255, 255, 255)
            d.rectangle((i * cell, j * cell, (i + 1) * cell - 1, (j + 1) * cell - 1), fill=col)

    # --- window geometry (1024-space, from mockup) ---
    L, T = px(149), px(253)          # window left / top edge
    R, B = W + px(400), W + px(400)  # cut off at right + bottom
    rad = px(107)

    # soft drop shadow (macOS-like: wide blur, offset down), visible above/left
    sh = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle(
        (L, T + px(45), R, B), radius=rad, fill=(0, 0, 0, 150))
    sh = sh.filter(ImageFilter.GaussianBlur(px(55)))
    img = Image.alpha_composite(img, sh)

    win = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    wd = ImageDraw.Draw(win)

    # window body
    wd.rounded_rectangle((L, T, R, B), radius=rad, fill=(38, 35, 34, 255))

    # inset content panel: sidebar fill + right content fill + divider line
    ins = px(38)
    irad = max(1, rad - ins)
    wd.rounded_rectangle((L + ins, T + ins, R, B), radius=irad, fill=(32, 30, 28, 255))
    divx = px(820)
    wd.rectangle((divx + px(3), T + ins, R, B), fill=(42, 37, 36, 255))
    wd.rectangle((divx - px(3), T + ins, divx + px(3), B), fill=(44, 39, 38, 255))
    # inner content border line
    wd.rounded_rectangle((L + ins, T + ins, R, B), radius=irad,
                         outline=(52, 46, 45, 255), width=px(5))
    # outer edge highlight
    wd.rounded_rectangle((L, T, R, B), radius=rad, outline=(52, 48, 46, 255), width=px(3))

    # traffic lights (flat, no gloss)
    r = px(26)
    cy = px(361)
    for i, col in enumerate(((254, 92, 96), (250, 200, 0), (53, 199, 89))):
        cx = px(255 + 94 * i)
        wd.ellipse((cx - r, cy - r, cx + r, cy + r), fill=col + (255,))

    # toolbar back-button pill (cut off at right) + divider + chevron
    pl, pt, pb = px(856), px(293), px(431)
    prad = (pb - pt) // 2
    wd.rounded_rectangle((pl, pt, R, pb), radius=prad,
                         outline=(52, 47, 46, 255), width=px(5))
    wd.rectangle((px(997), px(322), px(997) + px(5), px(405)), fill=(52, 47, 46, 255))
    chw = px(7)
    cpts = [(px(941), px(333)), (px(912), px(360)), (px(941), px(387))]
    wd.line(cpts, fill=(188, 187, 186, 255), width=chw, joint="curve")
    for cx, cy2 in (cpts[0], cpts[-1]):
        wd.ellipse((cx - chw // 2, cy2 - chw // 2, cx + chw // 2, cy2 + chw // 2),
                   fill=(188, 187, 186, 255))

    img = Image.alpha_composite(img, win)
    return img.resize((1024, 1024), Image.LANCZOS)


def make_menubar(size):
    """Monochrome (black+alpha) template icon: a window with shadow."""
    s = size * 8  # supersample
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))

    # shadow layer
    sh = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    sd.rounded_rectangle([0.20 * s, 0.26 * s, 0.96 * s, 1.00 * s], radius=0.14 * s, fill=(0, 0, 0, 110))
    sh = sh.filter(ImageFilter.GaussianBlur(0.05 * s))
    img = Image.alpha_composite(img, sh)

    # window body layer (solid black)
    win = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    wd = ImageDraw.Draw(win)
    wd.rounded_rectangle([0.12 * s, 0.10 * s, 0.88 * s, 0.84 * s], radius=0.14 * s, fill=(0, 0, 0, 255))
    # title bar divider (transparent gap)
    wd.rectangle([0.12 * s, 0.30 * s, 0.88 * s, 0.335 * s], fill=(0, 0, 0, 0))
    img = Image.alpha_composite(img, win)

    return img.resize((size, size), Image.LANCZOS)


def build_iconset(src):
    d = os.path.join(HERE, "AppIcon.iconset")
    os.makedirs(d, exist_ok=True)
    specs = [
        ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
    ]
    for name, sz in specs:
        src.resize((sz, sz), Image.LANCZOS).save(os.path.join(d, name))
    subprocess.run(["iconutil", "-c", "icns", d, "-o", os.path.join(HERE, "AppIcon.icns")], check=True)


if __name__ == "__main__":
    app = make_app_icon()
    app.save(os.path.join(HERE, "AppIcon_1024.png"))
    build_iconset(app)
    mb = make_menubar(18)
    mb.save(os.path.join(HERE, "menubar.png"))
    make_menubar(36).save(os.path.join(HERE, "menubar@2x.png"))
    print("icons generated")
