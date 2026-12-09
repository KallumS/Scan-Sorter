import numpy as np
from PIL import Image, ImageDraw, ImageFilter
rng = np.random.default_rng(1)
def photo(w, h, border=0, seed=0):
    r = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:h, 0:w]
    img = np.zeros((h, w, 3), float)
    for c in range(3):
        img[..., c] = 80 + 100*np.sin(xx/(30+r.random()*60)+r.random()*6)*np.cos(yy/(40+r.random()*50)) + r.normal(0, 8, (h, w))
    # bright sky region at top
    img[:h//4] = 235 + r.normal(0, 4, (h//4, w, 3))
    img = np.clip(img, 0, 255).astype(np.uint8)
    im = Image.fromarray(img)
    if border:
        b = Image.new('RGB', (w+2*border, h+2*border), (246, 244, 238))
        b.paste(im, (border, border)); im = b
    return im
def scan(bg, specs, name, W=2480, H=3508):
    base = Image.new('RGB', (W, H), bg)
    for (w, h, cx, cy, ang, border, seed) in specs:
        p = photo(w, h, border, seed).convert('RGBA')
        p = p.rotate(ang, expand=True, resample=Image.BICUBIC)
        # shadow edge for realism
        base.paste(p, (int(cx - p.width/2), int(cy - p.height/2)), p)
    a = np.asarray(base).astype(float) + rng.normal(0, 3, (H, W, 3))
    Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).save(name, quality=95)
specs = [(1200, 800, 700, 600, 3, 0, 1), (800, 1200, 1800, 1000, -6, 0, 2), (1500, 1000, 1200, 2600, 0.5, 0, 3)]
scan((250, 250, 250), specs, 'white3.jpg')
scan((8, 8, 8), specs, 'black3.jpg')
scan((250, 250, 250), [(1200, 800, 610, 410, 0, 10, 4), (1000, 700, 1600, 2000, 12, 40, 5)], 'corner_border.jpg')
