#!/usr/bin/env python3
"""Draws the GlassMotion app icon: a stack of frosted-glass frames (an animation's
frames, fanned out) with a play button, on a sunset gradient.

Writes App/Assets.xcassets/AppIcon.appiconset/AppIcon{,-Dark,-Tinted}.png (1024 px).
Needs Pillow:  python3 Tools/make-icon.py
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 4096  # drawn at 4x, then scaled down for smooth edges
OUT = 1024
HERE = os.path.dirname(os.path.abspath(__file__))
ICONSET = os.path.join(HERE, "..", "App", "Assets.xcassets", "AppIcon.appiconset")

INDIGO = (76, 52, 255)
VIOLET = (196, 64, 255)
ORANGE = (255, 116, 64)


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def diagonal_gradient(size, stops):
    """Top-left to bottom-right gradient through the given colors."""
    w, h = size
    small = Image.new("RGB", (256, 256))
    px = small.load()
    for y in range(256):
        for x in range(256):
            t = (x + y) / 510
            seg = min(int(t * (len(stops) - 1)), len(stops) - 2)
            local = t * (len(stops) - 1) - seg
            px[x, y] = lerp(stops[seg], stops[seg + 1], local)
    return small.resize((w, h), Image.BICUBIC)


def rounded_mask(size, box, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)
    return mask


def glass_frame(size, box, radius, angle, alpha_top, alpha_bottom, rim):
    """A frosted white tile: vertical alpha gradient and a bright rim, rotated."""
    w, h = size
    shape = rounded_mask(size, box, radius)
    fade = Image.linear_gradient("L").resize((w, h))  # 0 at top, 255 at bottom
    fade = fade.point(lambda v: round(alpha_top + (alpha_bottom - alpha_top) * v / 255))
    alpha = ImageChops.multiply(shape, fade)

    inner = rounded_mask(size, tuple(c + d for c, d in zip(box, (rim, rim, -rim, -rim))),
                         radius - rim)
    edge = ImageChops.subtract(shape, inner).point(lambda v: v * 0.9)
    alpha = ImageChops.lighter(alpha, edge)

    tile = Image.new("RGBA", size, (255, 255, 255, 0))
    tile.putalpha(alpha)
    cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
    return tile.rotate(angle, resample=Image.BICUBIC, center=(cx, cy))


def shadow_of(layer, blur, opacity, offset):
    a = layer.getchannel("A").point(lambda v: v * opacity)
    a = a.filter(ImageFilter.GaussianBlur(blur))
    shadow = Image.new("RGBA", layer.size, (20, 0, 60, 0))
    shadow.putalpha(a)
    moved = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    moved.paste(shadow, offset)
    return moved


def play_triangle(size, center, radius):
    cx, cy = center
    pts = [(cx + radius * math.cos(math.radians(a)), cy + radius * math.sin(math.radians(a)))
           for a in (0, 120, 240)]
    mask = Image.new("L", size, 0)
    d = ImageDraw.Draw(mask)
    d.polygon(pts, fill=255)
    # Soften the corners: round them by blurring and re-thresholding.
    mask = mask.filter(ImageFilter.GaussianBlur(radius * 0.09)).point(lambda v: 255 if v > 128 else 0)
    return mask


def foreground(size, cutout=False):
    """Everything but the background, on transparent. With cutout, the play button is a
    hole in the front frame instead of colored."""
    w = size[0]
    u = w / 1024  # one point of the 1024 px icon
    layer = Image.new("RGBA", size, (0, 0, 0, 0))

    tile = (328 * u, 322 * u, 788 * u, 782 * u)
    r = 118 * u
    back2 = glass_frame(size, tuple(v - 70 * u for v in tile), r, 16, 70, 40, round(7 * u))
    back1 = glass_frame(size, tuple(v - 35 * u for v in tile), r, 8, 110, 70, round(7 * u))
    front = glass_frame(size, tile, r, 0, 250, 215, round(6 * u))

    for part in (back2, back1):
        layer = Image.alpha_composite(layer, part)
    layer = Image.alpha_composite(layer, shadow_of(front, 40 * u, 0.35, (0, round(24 * u))))
    layer = Image.alpha_composite(layer, front)

    # Play button in the background's colors, the gradient running across the button.
    center = ((tile[0] + tile[2]) / 2 + 14 * u, (tile[1] + tile[3]) / 2)
    radius = 132 * u
    tri = play_triangle(size, center, radius)
    if cutout:
        layer.putalpha(ImageChops.subtract(layer.getchannel("A"), tri))
        return layer
    side = round(radius * 2.2)
    patch = diagonal_gradient((side, side), [INDIGO, VIOLET, ORANGE]).convert("RGBA")
    color = Image.new("RGBA", size, (0, 0, 0, 0))
    color.paste(patch, (round(center[0] - side / 2), round(center[1] - side / 2)))
    color.putalpha(ImageChops.multiply(tri, color.getchannel("A")))
    return Image.alpha_composite(layer, color)


def background(size, stops):
    bg = diagonal_gradient(size, stops).convert("RGBA")
    # A soft glow behind the glass.
    glow = Image.new("L", size, 0)
    w = size[0]
    ImageDraw.Draw(glow).ellipse((w * 0.18, w * 0.12, w * 0.86, w * 0.80), fill=120)
    glow = glow.filter(ImageFilter.GaussianBlur(w * 0.12))
    white = Image.new("RGBA", size, (255, 255, 255, 0))
    white.putalpha(glow)
    return Image.alpha_composite(bg, white)


def save(img, name):
    path = os.path.join(ICONSET, name)
    img.resize((OUT, OUT), Image.LANCZOS).save(path, optimize=True)
    print("wrote", os.path.normpath(path))


def main():
    os.makedirs(ICONSET, exist_ok=True)
    size = (S, S)
    fg = foreground(size)

    # Light: full-bleed and opaque, as iOS requires.
    light = Image.alpha_composite(background(size, [INDIGO, VIOLET, ORANGE]), fg)
    save(light.convert("RGB"), "AppIcon.png")

    # Dark: a deep version of the gradient so the glass glows.
    dark_bg = background(size, [(18, 12, 48), (44, 16, 70), (70, 24, 34)])
    save(Image.alpha_composite(dark_bg, fg).convert("RGB"), "AppIcon-Dark.png")

    # Tinted: grayscale on transparent; iOS colors it with the user's tint.
    gray = foreground(size, cutout=True).convert("LA").convert("RGBA")
    save(gray, "AppIcon-Tinted.png")


if __name__ == "__main__":
    sys.exit(main())
