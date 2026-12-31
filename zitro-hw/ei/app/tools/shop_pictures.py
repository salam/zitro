#!/usr/bin/env python3
"""Pictures of the shop game: Microsoft's Fluent Emoji (3D, MIT license), made small, and six goods that have no emoji of
their own, drawn here in the same look. Writes Resources/shop. Needs Pillow and the net.
Usage: tools/shop_pictures.py [folder that keeps the downloads]"""
import math, os, subprocess, sys, tempfile, urllib.parse
from concurrent.futures import ThreadPoolExecutor
from PIL import Image, ImageChops, ImageDraw, ImageFilter

BASE = "https://raw.githubusercontent.com/microsoft/fluentui-emoji/main/"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "shop")
GOODS = {"coffee": "Hot beverage", "tea": "Teacup without handle", "icecream": "Soft ice cream", "cookie": "Cookie", "bread": "Bread", "croissant": "Croissant",
         "pretzel": "Pretzel", "cake": "Shortcake", "cupcake": "Cupcake", "doughnut": "Doughnut", "sandwich": "Sandwich", "apple": "Red apple", "banana": "Banana",
         "orange": "Tangerine", "carrot": "Carrot", "tomato": "Tomato", "egg": "Egg", "cheese": "Cheese wedge", "heart": "Red heart"}
RAW = {"glass": "Glass of milk", "cup": "Hot beverage"}
ANIMALS = {"bear": "Bear", "panda": "Panda", "fox": "Fox", "frog": "Frog", "cat": "Cat face", "dog": "Dog face", "rabbit": "Rabbit face", "lion": "Lion"}
PEOPLE = [("boy", "Boy", "Medium-Dark"), ("boy", "Boy", "Light"), ("girl", "Girl", "Dark"), ("girl", "Girl", "Medium-Light"), ("child", "Child", "Medium"),
          ("man", "Man", "Medium"), ("man", "Man beard", "Light"), ("man", "Man curly hair", "Dark"), ("man", "Man bald", "Medium-Dark"), ("man", "Old man", "Light"),
          ("woman", "Woman", "Medium-Dark"), ("woman", "Woman red hair", "Light"), ("woman", "Woman curly hair", "Dark"), ("woman", "Woman with headscarf", "Medium"), ("woman", "Old woman", "Medium-Light")]
SELLERS = [("man", "Man cook", "Medium"), ("woman", "Woman cook", "Medium-Dark"), ("man", "Man farmer", "Light"), ("woman", "Woman farmer", "Medium")]

keep = sys.argv[1] if len(sys.argv) > 1 else tempfile.mkdtemp()


def fetch(name, skin=None):
    file = name.lower().replace(" ", "_") + "_3d" + ("_" + skin.lower() if skin else "") + ".png"
    path = os.path.join(keep, file)
    if not os.path.exists(path):
        url = BASE + urllib.parse.quote(f"assets/{name}/{skin + '/' if skin else ''}3D/{file}")
        subprocess.run(["curl", "-sf", "-m", "30", "-o", path, url], check=True)
    return Image.open(path).convert("RGBA")


def save(im, name, px):
    im = im.crop(im.getchannel("A").point(lambda a: 255 * (a > 8)).getbbox())
    im.thumbnail((px, px), Image.LANCZOS)
    im.save(os.path.join(OUT, f"shop-{name}.png"), optimize=True)


# ---- the goods without an emoji, on 1024 px
N = 1024


def hexa(h): return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def ramp(stops, sideways=False):
    """A soft change of colours from top to bottom, or from left to right."""
    strip = Image.new("RGB", (1, len(stops)))
    for i, s in enumerate(stops): strip.putpixel((0, i), hexa(s))
    im = strip.resize((N, N), Image.BICUBIC, box=(0, 0.5, 1, len(stops) - 0.5) if len(stops) > 1 else None)
    return im.transpose(Image.ROTATE_90) if sideways else im


def shape(draw):
    m = Image.new("L", (N, N), 0); draw(ImageDraw.Draw(m)); return m.filter(ImageFilter.GaussianBlur(1.5))


def put(im, mask, colour, light=None, dark=None, depth=46):
    """Lays a shape on the picture; `light` along its upper left edge and `dark` along the lower right one make it round."""
    fill = colour if isinstance(colour, Image.Image) else Image.new("RGB", (N, N), hexa(colour))
    fill = fill.copy()
    for tone, by in ((light, depth), (dark, -depth)):
        if tone:
            edge = ImageChops.subtract(mask, ImageChops.offset(mask, by, by)).filter(ImageFilter.GaussianBlur(depth * 0.7))
            fill.paste(Image.new("RGB", (N, N), hexa(tone)), (0, 0), edge.point(lambda v: int(v * 0.8)))
    im.paste(fill, (0, 0), mask)
    im.putalpha(ImageChops.lighter(im.getchannel("A"), mask)) if im.mode == "RGBA" else None


def disc(x, y, r): return shape(lambda d: d.ellipse((x - r, y - r, x + r, y + r), fill=255))


def slice_of(im, x, y, r, peel, flesh, rind):
    """A round slice of a fruit."""
    put(im, disc(x, y, r), peel, None, None); put(im, disc(x, y, r * 0.87), rind); put(im, disc(x, y, r * 0.78), flesh)
    lines = Image.new("L", (N, N), 0); d = ImageDraw.Draw(lines)
    for k in range(4):
        a = math.pi * k / 4 + 0.2; d.line((x - r * 0.8 * math.cos(a), y - r * 0.8 * math.sin(a), x + r * 0.8 * math.cos(a), y + r * 0.8 * math.sin(a)), fill=255, width=int(r * 0.07))
    im.paste(Image.new("RGB", (N, N), hexa(rind)), (0, 0), lines)


def drink(glass, stops, fruit=None, ice=False):
    """The glass of milk with something else in it."""
    im = glass.resize((N, N), Image.LANCZOS)
    body = [(214, 256), (814, 256), (736, 864), (288, 864)]
    inside = shape(lambda d: (d.polygon(body, fill=255)))
    fill = ramp(stops).convert("RGB")
    if ice:
        for x, y, a in ((400, 380, 12), (590, 350, -14), (500, 540, 30)):
            sq = Image.new("L", (N, N), 0); ImageDraw.Draw(sq).rounded_rectangle((x - 82, y - 82, x + 82, y + 82), 26, fill=255)
            sq = sq.rotate(a, center=(x, y), resample=Image.BICUBIC); put(fill, sq, "e4f7ff", "ffffff", "8fd0f5", 26)
    im.paste(fill, (0, 0), inside)
    shine = Image.new("L", (N, N), 0); ImageDraw.Draw(shine).line((762, 160, 676, 800), fill=235, width=58)
    fade = ramp(["ffffff", "ffffff", "aaaaaa", "000000"]).convert("L")
    im.paste(Image.new("RGB", (N, N), (255, 255, 255)), (0, 0), ImageChops.multiply(shine.filter(ImageFilter.GaussianBlur(3)), fade))
    if fruit: slice_of(im, 235, 190, 175, *fruit)
    return im


def hot_chocolate(cup):
    im = Image.new("RGBA", (N, N), (0, 0, 0, 0)); c = cup.resize((N, N), Image.LANCZOS); a = c.getchannel("A")
    grey = c.convert("L"); lo, mid, hi = hexa("8c1f2c"), hexa("e5484d"), hexa("ffb3a0")
    red = Image.merge("RGB", [grey.point([int(lo[k] + (mid[k] - lo[k]) * min(1, max(0, (v - 90) / 80)) + (hi[k] - mid[k]) * max(0, (v - 170) / 60)) if v < 230 else hi[k] for v in range(256)]) for k in range(3)])
    im.paste(red, (0, 0), a)
    put(im, shape(lambda d: d.ellipse((205, 172, 727, 632), fill=255)), ramp(["6b3a22", "8a4d2c", "5b2f1b"]), None, "3d1c0e", 40)
    for x, y, r, w in ((350, 330, 14, "fff7f0"), (520, 290, -20, "ffd9e2"), (590, 440, 25, "fff7f0"), (420, 480, -8, "ffd9e2"), (300, 440, 34, "fff7f0")):
        sq = Image.new("L", (N, N), 0); ImageDraw.Draw(sq).rounded_rectangle((x - 62, y - 54, x + 62, y + 54), 34, fill=255)
        put(im, sq.rotate(r, center=(x, y), resample=Image.BICUBIC).filter(ImageFilter.GaussianBlur(1.5)), w, "ffffff", "d9a9a0", 24)
    return im


def bread_roll():
    im = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    body = shape(lambda d: (d.ellipse((60, 190, 640, 850), fill=255), d.ellipse((384, 190, 964, 850), fill=255)))
    put(im, body, ramp(["ffd694", "f3b368", "d98a45", "b8625a"]), "ffe9bd", "a5524f", 60)
    groove = shape(lambda d: d.polygon([(512, 200), (566, 400), (560, 650), (512, 850), (464, 650), (458, 400)], fill=255))
    put(im, ImageChops.multiply(groove, body), ramp(["fff0d0", "ffe3b0", "eebb80"]), "c67f44", "fff6e0", 16)
    return im


def milk_bottle():
    im = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    def outline(g): return lambda d: (d.rounded_rectangle((268 + g, 400 + g, 756 - g, 990 - g), 90 - g // 2, fill=255), d.polygon([(268 + g, 500), (398 + g, 250), (626 - g, 250), (756 - g, 500)], fill=255), d.rectangle((398 + g, 120, 626 - g, 270), fill=255))
    put(im, shape(outline(0)), ramp(["cfeeff", "bfe7ff", "a9dbfb"]), "ffffff", "8cc4ee", 34)
    milk = ImageChops.multiply(shape(outline(34)), shape(lambda d: d.rectangle((0, 330, N, N), fill=255)))
    put(im, milk, ramp(["ffffff", "ffffff", "f3effa", "dcd2ec"]), "ffffff", "c9bfe0", 40)
    put(im, shape(lambda d: d.rounded_rectangle((372, 34, 652, 150), 40, fill=255)), ramp(["5aa9ff", "2f7be8", "1f5fc4"]), "a9d3ff", "1b4f9f", 22)
    put(im, shape(lambda d: d.rounded_rectangle((350, 610, 674, 820), 34, fill=255)), ramp(["5aa9ff", "2f7be8"]), "a9d3ff", "1b4f9f", 14)
    drop = shape(lambda d: (d.ellipse((452, 684, 572, 796), fill=255), d.polygon([(512, 628), (565, 712), (459, 712)], fill=255))); put(im, drop, "ffffff")
    return im


def main():
    os.makedirs(OUT, exist_ok=True); os.makedirs(keep, exist_ok=True)
    for f in os.listdir(OUT): os.remove(os.path.join(OUT, f)) if f.startswith("shop-") else None
    with ThreadPoolExecutor(12) as e:
        list(e.map(lambda a: fetch(*a), [(n,) for n in {*GOODS.values(), *RAW.values(), *ANIMALS.values()}] + [(n, s) for _, n, s in PEOPLE + SELLERS]))
    for k, n in GOODS.items(): save(fetch(n), k, 128)
    glass, cup = fetch(RAW["glass"]), fetch(RAW["cup"])
    for k, im in {"lemonade": drink(glass, ["fff7a8", "ffe95c", "ffd52e"], fruit=("ffd21f", "ffee7a", "fffbe0")),
                  "orangejuice": drink(glass, ["ffb347", "ff9a1f", "f57c00"], fruit=("ff8a00", "ffb347", "fff1d6")),
                  "water": drink(glass, ["c9efff", "93d7ff", "5bb8f5"], ice=True),
                  "hotchocolate": hot_chocolate(cup), "roll": bread_roll(), "milk": milk_bottle()}.items(): save(im, k, 128)
    for k, n in ANIMALS.items(): save(fetch(n), f"guest-animal-{k}", 200)
    for i, (k, n, s) in enumerate(PEOPLE): save(fetch(n, s), f"guest-{k}-{i}", 200)
    for i, (k, n, s) in enumerate(SELLERS): save(fetch(n, s), f"seller-{'cook' if 'cook' in n else 'farmer'}-{k}", 240)
    subprocess.run(["curl", "-sf", "-m", "30", "-o", os.path.join(OUT, "shop-LICENSE.txt"), BASE + "LICENSE"], check=True)


main()
