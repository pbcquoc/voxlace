"""Draws the Voxlace icon: waveform bars on the left turning into lines of text on the right, one line
highlighted in gold (a search hit), on the indigo-violet brand gradient.
Usage: python3 tool/make_icon.py -> assets/icon/icon.png (1024, opaque) and foreground.png (Android)."""
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 1024
A, B = np.array((67, 56, 202)), np.array((124, 58, 237))


def gradient(size):
    y, x = np.mgrid[0:size, 0:size]
    t = ((x * 0.5 + y) / (1.5 * (size - 1)))[..., None]
    return Image.fromarray((A + (B - A) * t).astype(np.uint8), 'RGB')


def art(size, scale=1.0, offset=(0, 0)):
    im = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    ox, oy = offset

    def P(x, y):
        return (ox + x * scale, oy + y * scale)

    sh = Image.new('RGBA', im.size, (0, 0, 0, 0))
    ds = ImageDraw.Draw(sh)
    d = ImageDraw.Draw(im)
    cy = 512
    bars = [120, 230, 360, 250, 420, 300, 180]
    x = 132
    bw = 44
    shapes = []
    for h in bars:
        shapes.append(('bar', (x, cy - h / 2, x + bw, cy + h / 2)))
        x += bw + 26
    # Lines of text.
    lx = x + 24
    lines = [(cy - 180, 250), (cy - 90, 200), (cy, 240), (cy + 90, 170), (cy + 180, 220)]
    for i, (yy, w) in enumerate(lines):
        shapes.append(('hl' if i == 2 else 'line', (lx, yy - 26, lx + w, yy + 26)))
    for kind, (x0, y0, x1, y1) in shapes:
        ds.rounded_rectangle([*P(x0, y0 + 14), *P(x1, y1 + 14)], 30 * scale, fill=(20, 10, 80, 120))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(18 * scale)))
    d = ImageDraw.Draw(im)
    for kind, (x0, y0, x1, y1) in shapes:
        fill = (255, 197, 66) if kind == 'hl' else (255, 255, 255)
        d.rounded_rectangle([*P(x0, y0), *P(x1, y1)], 30 * scale, fill=fill)
    return im


def main():
    import os
    os.makedirs('assets/icon', exist_ok=True)
    bg = gradient(S).convert('RGBA')
    bg.alpha_composite(art(S))
    bg.convert('RGB').save('assets/icon/icon.png')
    # Android adaptive foreground: art scaled into the 66% safe zone.
    fg = art(S, scale=0.62, offset=(S * 0.19, S * 0.19))
    fg.save('assets/icon/foreground.png')


main()
