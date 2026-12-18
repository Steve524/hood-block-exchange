"""Build release art from real, phone-only screenshots in docs/.

Run: python tools/make_art.py
Requires Pillow. Fonts are loaded from the build machine, never redistributed.
Set BLOCKX_TITLE_FONT / BLOCKX_MONO_FONT to override system font selection.
The same screenshots, fonts and Pillow version produce the same PNG pixels.
"""
from pathlib import Path
import os
import random
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
DARK = (12, 17, 17)
GOLD = (244, 193, 65)
GREEN = (102, 224, 138)
WHITE = (236, 237, 220)
DIM = (144, 159, 145)


def font(size, mono=False):
    override = os.environ.get('BLOCKX_MONO_FONT' if mono else 'BLOCKX_TITLE_FONT')
    windows = Path(os.environ.get('WINDIR', '/Windows')) / 'Fonts'
    candidates = ([Path(override)] if override else []) + (
        [windows / 'consolab.ttf', Path('/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf'), Path('/System/Library/Fonts/Menlo.ttc')]
        if mono else [windows / 'impact.ttf', Path('/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed-Bold.ttf'), Path('/System/Library/Fonts/Supplemental/Impact.ttf')]
    )
    for path in candidates:
        if path.is_file():
            return ImageFont.truetype(str(path), size)
    raise SystemExit('No suitable system font. Set BLOCKX_TITLE_FONT and BLOCKX_MONO_FONT to installed font files.')


def fitted(text, size, width, mono=False):
    face = font(size, mono)
    while face.getlength(text) > width:
        size -= 1
        face = font(size, mono)
    return face


def background(size):
    w, h = size
    rng = random.Random(524)
    im = Image.new('RGB', size, DARK)
    p = im.load()
    for y in range(h):
        for x in range(w):
            noise = rng.randrange(-3, 4)
            glow = max(0, 1 - abs(x - w * .73) / w) * max(0, 1 - y / h)
            p[x, y] = (int(12 + 4 * glow + noise), int(17 + 11 * glow + noise), int(17 + 5 * glow + noise))
    d = ImageDraw.Draw(im)
    for y in range(0, h, 70):
        d.line((0, y, w, y), fill=(30, 36, 32), width=2)
        for x in range(-80 if y % 140 else 0, w, 160):
            d.line((x, y, x, y + 70), fill=(26, 32, 29), width=2)
    for _ in range(80):
        x, y = rng.randrange(w), rng.randrange(h)
        d.line((x, y, x + rng.randrange(5, 70), y - rng.randrange(1, 8)), fill=(37, 43, 35))
    # A sparse print grid, like an old exchange board.
    for x in range(0, w, 32):
        for y in range(0, h, 32):
            d.point((x, y), fill=(46, 53, 43))
    return im


def text(im, xy, label, size, fill=WHITE, width=None, mono=False):
    face = fitted(label, size, width, mono) if width else font(size, mono)
    ImageDraw.Draw(im).text(xy, label, font=face, fill=fill, anchor='lt', stroke_width=0)


def title(im, xy, label, size, color, max_width):
    face = fitted(label, size, max_width)
    bounds = face.getbbox(label)
    layer = Image.new('RGBA', (int(face.getlength(label)) + 24, bounds[3] - bounds[1] + 24))
    d = ImageDraw.Draw(layer)
    d.text((10, 10 - bounds[1]), label, font=face, fill=color, stroke_width=1)
    rng = random.Random(label)
    # Fine cuts give the block type a worn, screen-printed edge.
    for _ in range(55):
        x, y = rng.randrange(layer.width), rng.randrange(layer.height)
        d.line((x, y, x + rng.randrange(1, 14), y), fill=(0, 0, 0, 100), width=1)
    shadow = Image.new('RGBA', im.size)
    shadow.paste((0, 0, 0, 220), (xy[0] + 6, xy[1] + 8), layer.getchannel('A'))
    im.paste(shadow, (0, 0), shadow)
    im.paste(layer, xy, layer)


def panel(im, name, xy, width, label=None, accent=GOLD):
    shot = Image.open(ROOT / 'docs' / f'{name}.png').convert('RGB')
    h = round(shot.height * width / shot.width)
    shot = shot.resize((width, h), Image.Resampling.LANCZOS)
    x, y = xy
    d = ImageDraw.Draw(im)
    d.rectangle((x + 9, y + 12, x + width + 9, y + h + 12), fill=(3, 6, 5))
    d.rectangle((x - 3, y - 3, x + width + 3, y + h + 3), fill=(53, 62, 48))
    im.paste(shot, xy)
    for cx, cy, sx, sy in [(x-3,y-3,1,1),(x+width+3,y-3,-1,1),(x-3,y+h+3,1,-1),(x+width+3,y+h+3,-1,-1)]:
        d.line((cx, cy, cx + 20*sx, cy), fill=accent, width=3)
        d.line((cx, cy, cx, cy + 20*sy), fill=accent, width=3)
    if label:
        text(im, (x, y - 27), label, 16, accent, width=width, mono=True)


def tape(im, y, height, label):
    d = ImageDraw.Draw(im)
    d.rectangle((0, y, im.width, y + height), fill=GOLD)
    face = fitted(label, 18, im.width - 50, True)
    d.text((im.width // 2, y + height // 2), label, font=face, fill=DARK, anchor='mm')


def save(im, path, limit=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, optimize=True)
    if limit and path.stat().st_size >= limit:
        im.quantize(colors=192, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).save(path, optimize=True)
    if limit and path.stat().st_size >= limit:
        raise SystemExit(f'{path.name} exceeds upload limit')
    print(f'{path.relative_to(ROOT)}: {im.width}x{im.height}, {path.stat().st_size:,} bytes')


def main():
    preview = background((1024, 1024))
    text(preview, (57, 34), 'A PHONE MARKET FOR HOOD', 20, GOLD, mono=True)
    title(preview, (43, 70), 'BLOCK', 169, WHITE, 900)
    title(preview, (43, 235), 'EXCHANGE', 157, GREEN, 920)
    text(preview, (60, 402), 'STOCKS / CRYPTO / BAD DECISIONS', 22, WHITE, width=910, mono=True)
    panel(preview, 'market', (45, 502), 277, 'THE MARKET')
    panel(preview, 'asset', (722, 502), 257, 'THE PLAY')
    panel(preview, 'home', (318, 468), 388, accent=GREEN)
    tape(preview, 943, 45, 'YOUR BLOCK. YOUR BAG.')
    text(preview, (58, 999), 'FAN-MADE HOOD MOD  /  BLOCKX', 13, DIM, mono=True)
    save(preview, ROOT / 'block_exchange' / 'preview.png', 1_000_000)

    banner = background((1600, 600))
    text(banner, (47, 35), 'HOOD / THE CURB HAS A TICKER NOW', 19, GOLD, width=700, mono=True)
    title(banner, (30, 88), 'BLOCK', 160, WHITE, 715)
    title(banner, (30, 247), 'EXCHANGE', 143, GREEN, 710)
    text(banner, (49, 421), 'Stocks. Crypto. Street tips.', 22, WHITE, width=680, mono=True)
    text(banner, (49, 458), 'Dividends to degen. All on your phone.', 18, DIM, width=690, mono=True)
    panel(banner, 'market', (786, 124), 234, 'TRADE', accent=GOLD)
    panel(banner, 'asset', (1320, 124), 234, 'WATCH', accent=GOLD)
    panel(banner, 'home', (1041, 78), 260, 'BLOCKX / LIVE', accent=GREEN)
    tape(banner, 541, 43, 'YOUR BLOCK. YOUR BAG.  //  A FAN-MADE MOD FOR HOOD')
    save(banner, ROOT / 'docs' / 'banner.png')


if __name__ == '__main__':
    main()
