import sys, math, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from paper import render_sheet
from shapes import *
which = sys.argv[1:] or ['polaroid', 'print', 'old']
def smooth(t): t = max(0.0, min(1.0, t)); return t * t * (3 - 2 * t)

CW = 300  # card width in points; the app scales the images
def curl(w, h, corner, lift, bow, wave=0.0, seed=0):
    def z(x, y):
        u = (x + w / 2) / w; v = (y + h / 2) / h  # v = 0 at the bottom
        cu, cv = corner
        du = abs(u - cu); dv = abs(v - cv)
        zz = 0.3 + 2 * wave + lift * smooth(1 - du / 0.6) ** 2 * smooth(1 - dv / 0.6) ** 2
        zz += bow * math.sin(math.pi * u) * math.sin(math.pi * v)
        if wave:
            zz += wave * (math.sin(u * 9 + seed) * math.sin(v * 7 + seed * 2) + 0.5 * math.sin(u * 23 + v * 17 + seed))
        return zz
    return z

if 'polaroid' in which:
    b = 0.055 * CW; slot = CW - 2 * b; H = b + slot + 0.2 * CW
    box = (b, b, b + slot, b + slot)
    for i, (corner, lift) in enumerate([((1, 0), 9), ((0, 0), 7)], 1):
        render_sheet(f'polaroid-{i}', CW, H, 0.16 * CW, rect(CW, H, (0, 0, CW, H), corner=CW * 0.01),
                     curl(CW, H, corner, lift, 2.0), gloss_img=rect(CW, H, box), recess_img=rect(CW, H, box),
                     nx=300, paper_rough=0.6, gloss_rough=0.08)
if 'print' in which:
    for name, aspect in [('land', 1.5), ('port', 0.75)]:
        b = 0.045 * CW; sw = CW - 2 * b; sh = sw / aspect; H = sh + 2 * b
        render_sheet(f'print-{name}', CW, H, 0.16 * CW, rect(CW, H, (0, 0, CW, H), corner=CW * 0.01),
                     curl(CW, H, (1, 0), 6, 2.5), gloss_img=rect(CW, H, (0, 0, CW, H)),
                     nx=300, paper_rough=0.3, gloss_rough=0.1, bump=0.25)
if 'old' in which:
    for name, aspect in [('land', 1.5), ('port', 0.75)]:
        b = 0.045 * CW; sw = CW - 2 * b; sh = sw / aspect; H = sh + 2 * b
        render_sheet(f'old-{name}', CW, H, 0.16 * CW, deckle(CW, H, CW * 0.03),
                     curl(CW, H, (0, 1), 5, 3.0, wave=1.2, seed=3), gloss_img=rect(CW, H, (b, b, b + sw, b + sh)),
                     nx=300, paper_rough=0.75, gloss_rough=0.35, bump=0.8, shine=0.6)
