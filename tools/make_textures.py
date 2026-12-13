#!/usr/bin/env python3
"""Generate the game's textures (needs numpy and Pillow). Output is committed to game/textures."""
import os
import numpy as np
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(__file__), "..", "game", "textures")
rng = np.random.default_rng(7)


def noise(size=512):
    out = np.zeros((size, size))
    for cells, weight in ((8, .5), (32, .3), (128, .25), (512, .3)):
        g = np.tile(rng.random((cells, cells)) - .5, (3, 3)).astype(np.float32)
        big = np.array(Image.fromarray(g).resize((size * 3, size * 3), Image.BICUBIC))
        out += big[size:2 * size, size:2 * size] * weight * 2
    return out


def surface(base, strength, size=512):
    a = np.array(base, float)[None, None, :] + noise(size)[..., None] * strength
    return Image.fromarray(a.clip(0, 255).astype(np.uint8))


def save(im, name):
    im.save(os.path.join(OUT, name + ".png"), optimize=True)


def facade(name, wall, glass, kind):
    """4 window bays x 4 floors, plus a matching night-light map."""
    im = surface(wall, 12)
    lit = Image.new("RGB", (512, 512))
    d, e = ImageDraw.Draw(im), ImageDraw.Draw(lit)
    for row in range(4):
        for col in range(4):
            x, y = col * 128, row * 128
            on = rng.random() < (.5 if kind == "glass" else .38)
            warm = [(255, 196, 110), (255, 220, 160), (215, 232, 255)][int(rng.integers(3))]
            k = rng.uniform(.55, 1.0)
            colour = tuple(int(c * k) for c in warm)
            if kind == "glass":
                shade = int(rng.integers(-12, 13))
                d.rectangle((x + 3, y + 14, x + 125, y + 124), fill=tuple(c + shade for c in glass))
                d.line((x + 64, y + 14, x + 64, y + 124), fill=wall, width=2)
                if on:
                    e.rectangle((x + 6, y + 40, x + 122, y + 100), fill=colour)
                continue
            d.rectangle((x + 30, y + 24, x + 98, y + 98), fill=(232, 228, 218))
            d.rectangle((x + 35, y + 29, x + 93, y + 93), fill=glass)
            d.line((x + 64, y + 29, x + 64, y + 93), fill=(232, 228, 218), width=4)
            d.rectangle((x + 26, y + 98, x + 102, y + 104), fill=(150, 144, 136))
            if kind == "balcony":
                d.rectangle((x + 16, y + 80, x + 112, y + 85), fill=(70, 70, 74))
                for bx in range(x + 18, x + 112, 11):
                    d.line((bx, y + 82, bx, y + 112), fill=(70, 70, 74), width=3)
            if on:
                e.rectangle((x + 35, y + 29, x + 93, y + 78 if kind == "balcony" else y + 93), fill=colour)
        d.rectangle((0, row * 128 + 118, 512, row * 128 + 127),
                    fill=wall if kind == "glass" else tuple(max(c - 30, 0) for c in wall))
    save(im, name)
    save(lit, name + "_lit")


def road(name, marked):
    im = surface((64, 62, 66), 28)
    d = ImageDraw.Draw(im)
    if marked:
        for x in (18, 485):
            d.rectangle((x, 0, x + 9, 512), fill=(205, 205, 198))
        d.rectangle((251, 0, 261, 256), fill=(226, 190, 70))
    save(im, name)


def paving():
    im = surface((172, 140, 118), 24)
    d = ImageDraw.Draw(im)
    for i in range(0, 512, 64):
        d.line((i, 0, i, 512), fill=(122, 100, 88), width=3)
        d.line((0, i, 512, i), fill=(122, 100, 88), width=3)
    save(im, "walk")


def tiles():
    im = surface((166, 76, 48), 34)
    d = ImageDraw.Draw(im)
    for y in range(0, 512, 48):
        d.line((0, y, 512, y), fill=(100, 44, 30), width=7)
        for x in range((y // 48 % 2) * 20, 512, 40):
            d.line((x, y, x, y + 48), fill=(122, 56, 38), width=4)
    save(im, "tiles")


os.makedirs(OUT, exist_ok=True)
for n, wall, kind in [("cream", (226, 212, 174), "plain"), ("white", (232, 230, 224), "balcony"),
                      ("peach", (214, 164, 126), "plain"), ("blue", (164, 188, 202), "balcony")]:
    facade(n, wall, (48, 62, 80), kind)
facade("glass_blue", (100, 132, 156), (48, 94, 130), "glass")
facade("glass_teal", (96, 138, 134), (44, 100, 98), "glass")
facade("glass_dark", (80, 92, 108), (36, 50, 72), "glass")
road("road", True)
road("lane", False)
paving()
tiles()
save(surface((150, 128, 100), 40), "land")
save(surface((70, 122, 42), 62), "grass")
save(surface((140, 132, 126), 38), "roof")
