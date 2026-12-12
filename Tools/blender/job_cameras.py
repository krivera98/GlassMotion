"""Three silver compact digital cameras, one per widget size, seen from the back:
small: a squarish point-and-shoot with a slider along the top and a barcode sticker;
medium: a long slim camera with a lens block at one end, a d-pad plate and stickers;
large: a swivel-lens camera, the lens barrel across the top and the screen below.
Generic designs: no brand names or logos. Each renders an "under" layer (screen cut out),
an "over" layer (the screen glass's reflections) and, for the medium, a "decor" layer of
stickers that stays its own colors when the body is tinted."""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from scene import *
from job_sprites import principled, save_rgba, key_light
from job_camera import rrect_points, prism, disc
os.makedirs('tmp', exist_ok=True); os.makedirs('out', exist_ok=True)

BOLD = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
COND = '/usr/share/fonts/opentype/inter/Inter-SemiBold.otf'
SERIF = '/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf'


class Cam:
    def __init__(self, name, bw, bh):
        self.name, self.bw, self.bh = name, bw, bh
        self.pad = 0.06 * min(bw, bh) + 6
        s = reset(); world(0.32)
        camera(bw, bh, self.pad); floor(); key_light(364)
        soft = area(900, (-60, 60, 520), 1.4e5, target=(-60, 60, 0), shape='RECTANGLE', size_y=120)
        soft.rotation_euler = (0, 0, math.radians(-38))
        rim = area(500, (260, -200, 300), 2.5e4, target=(0, 0, 0))
        self.Q = 8
        self.ink = Image.new('RGBA', (int((bw + 2 * self.pad) * self.Q), int((bh + 2 * self.pad) * self.Q)), (0, 0, 0, 0))
        self.ink_nodes = []
        self.ink_path = os.path.abspath(f'tmp/{name}-ink.png')
        self.d = ImageDraw.Draw(self.ink)
        self.T = 14.0
        self.stickers = []

    def B(self, x, y):
        return (x - self.bw / 2, self.bh / 2 - y)

    def text(self, x, y, s, size, fill=(40, 42, 48, 235), font=BOLD, anchor='mm'):
        x += self.pad; y += self.pad
        self.d.text((x * self.Q, y * self.Q), s, font=ImageFont.truetype(font, max(6, int(size * self.Q))), fill=fill, anchor=anchor)

    def pill(self, x, y, w, h, outline=(52, 70, 160, 235), width=0.7):
        q = self.Q
        x += self.pad; y += self.pad
        self.d.rounded_rectangle((x * q, y * q, (x + w) * q, (y + h) * q), radius=h / 2 * q, outline=outline, width=max(1, int(width * q)))

    # -- materials
    def silver(self, name='Silver', color=(0.80, 0.80, 0.82), printed=True, rough=0.3):
        m, b = principled(name, color, rough, spec=0.5)
        b.inputs['Metallic'].default_value = 0.85
        n = m.node_tree.nodes; L = m.node_tree.links
        tc = n.new('ShaderNodeTexCoord')
        mp = n.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value = (0.08, 6.0, 1.0)
        L.new(tc.outputs['Object'], mp.inputs['Vector'])
        nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 3.0; nz.inputs['Detail'].default_value = 10
        L.new(mp.outputs['Vector'], nz.inputs['Vector'])
        bp = n.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 0.06; bp.inputs['Distance'].default_value = 0.2
        L.new(nz.outputs['Fac'], bp.inputs['Height']); L.new(bp.outputs[0], b.inputs['Normal'])
        rr = n.new('ShaderNodeMapRange'); rr.inputs['To Min'].default_value = rough - 0.06; rr.inputs['To Max'].default_value = rough + 0.08
        L.new(nz.outputs['Fac'], rr.inputs['Value']); L.new(rr.outputs['Result'], b.inputs['Roughness'])
        if printed:
            img = n.new('ShaderNodeTexImage'); img.extension = 'CLIP'
            self.ink_nodes.append(img)
            L.new(tc.outputs['Window'], img.inputs['Vector'])
            mx = n.new('ShaderNodeMix'); mx.data_type = 'RGBA'
            mx.inputs['A'].default_value = (*color, 1)
            L.new(img.outputs['Alpha'], mx.inputs['Factor']); L.new(img.outputs['Color'], mx.inputs['B'])
            L.new(mx.outputs['Result'], b.inputs['Base Color'])
            # Printed ink isn't metal.
            mt = n.new('ShaderNodeMath'); mt.operation = 'MULTIPLY_ADD'
            mt.inputs[1].default_value = -0.85; mt.inputs[2].default_value = 0.85
            L.new(img.outputs['Alpha'], mt.inputs[0]); L.new(mt.outputs[0], b.inputs['Metallic'])
        return m

    def mat(self, name, color, rough, metal=0.0, spec=0.5):
        m, b = principled(name, color, rough, spec=spec)
        b.inputs['Metallic'].default_value = metal
        return m

    def emit(self, name, color, strength):
        m = bpy.data.materials.new(name); m.use_nodes = True
        em = m.node_tree.nodes.new('ShaderNodeEmission'); em.inputs['Color'].default_value = (*color, 1)
        em.inputs['Strength'].default_value = strength
        m.node_tree.links.new(em.outputs[0], m.node_tree.nodes['Material Output'].inputs['Surface'])
        return m

    # -- shapes, in image coordinates (top-left origin)
    def box(self, x, y, w, h, r, z0, z1, mat, bevel=0.0, name='Box'):
        cx, cy = self.B(x + w / 2, y + h / 2)
        return prism(rrect_points(cx, cy, w, h, max(0.01, min(r, w / 2 - 0.01, h / 2 - 0.01))), z0, z1, mat, bevel, name)

    def circle(self, x, y, r, z0, z1, mat, bevel=0.0, name='Disc'):
        cx, cy = self.B(x, y)
        return disc(cx, cy, r, z0, z1, mat, bevel, name)

    def poly(self, pts, z0, z1, mat, bevel=0.0, name='Poly'):
        return prism([self.B(x, y) for x, y in pts], z0, z1, mat, bevel, name)

    def body(self, r, mat):
        return self.box(0, 0, self.bw, self.bh, r, 0, self.T, mat, bevel=3.2, name='Body')

    def screen(self, x, y, w, h, bezel_b=0.0, bezel=4.0, r=5.0):
        """A black bezel with the glass inset; `bezel_b` adds room at the bottom."""
        bz = self.mat('Bezel', (0.012, 0.012, 0.014), 0.3)
        self.box(x - bezel, y - bezel, w + bezel * 2, h + bezel * 2 + bezel_b, r, self.T - 1, self.T + 0.9, bz, bevel=0.8, name='Bezel')
        gl = self.mat('Glass', (0, 0, 0), 0.03, spec=0.6)
        self.box(x, y, w, h, 1.0, self.T + 0.9, self.T + 1.0, gl, name='Glass')
        self.lcd = (x, y, w, h)

    def sticker(self, obj):
        self.stickers.append(obj)
        return obj

    def heart(self, x, y, s, angle, color, z, name='Heart'):
        pts = []
        for k in range(80):
            t = 2 * math.pi * k / 80
            hx = 16 * math.sin(t) ** 3
            hy = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
            px, py = hx / 17 * s, -hy / 17 * s
            a = math.radians(angle)
            pts.append((x + px * math.cos(a) - py * math.sin(a), y + px * math.sin(a) + py * math.cos(a)))
        m = self.mat(name + 'M', color, 0.12, spec=0.8)
        return self.sticker(self.poly(pts, self.T, z, m, bevel=0.5, name=name))

    def star(self, x, y, s, angle, color, z, points=5, inner=0.45, metal=0.0, name='Star'):
        pts = []
        for k in range(points * 2):
            r = s if k % 2 == 0 else s * inner
            a = math.radians(angle) + math.pi * k / points - math.pi / 2
            pts.append((x + r * math.cos(a), y + r * math.sin(a)))
        m = self.mat(name + 'M', color, 0.15, metal=metal, spec=0.9)
        return self.sticker(self.poly(pts, self.T, z, m, bevel=0.35, name=name))

    def finish(self):
        self.ink.save(self.ink_path)
        image = bpy.data.images.load(self.ink_path)
        for node in self.ink_nodes: node.image = image
        full = render(os.path.abspath(f'tmp/{self.name}.png'))
        P = self.pad * PX
        x, y, w, h = self.lcd
        x0, y0 = int(round(P + x * PX)), int(round(P + y * PX))
        x1, y1 = int(round(P + (x + w) * PX)), int(round(P + (y + h) * PX))
        decor = np.zeros_like(full)
        if self.stickers:
            for o in self.stickers: o.hide_render = True
            plain = render(os.path.abspath(f'tmp/{self.name}-plain.png'))
            for o in self.stickers: o.hide_render = False
            diff = np.abs(full[..., :3] - plain[..., :3]).max(-1)
            mask = np.clip((diff - 0.02) * 12, 0, 1)
            mask = np.asarray(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) / 255.0
            decor[..., :3] = full[..., :3]; decor[..., 3] = mask * full[..., 3]
            under = plain.copy()
        else:
            under = full.copy()
        under[y0:y1, x0:x1, 3] = 0
        over = np.zeros_like(full)
        lum = full[y0:y1, x0:x1, :3].mean(-1)
        lum = np.asarray(Image.fromarray((np.clip(lum, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(10))) / 255.0
        over[y0:y1, x0:x1, :3] = 1; over[y0:y1, x0:x1, 3] = np.clip(lum * 0.9, 0, 0.22)
        hh, ww = y1 - y0, x1 - x0
        yy = np.arange(hh)[:, None]; xx = np.arange(ww)[None, :]
        sh = np.clip(1 - yy / (hh * 0.05), 0, 1) * 0.35 + np.clip(1 - xx / (ww * 0.03), 0, 1) * 0.2
        a = over[y0:y1, x0:x1, 3]; rgb = over[y0:y1, x0:x1, :3]
        tot = np.clip(a + sh, 0, 1)
        over[y0:y1, x0:x1, :3] = rgb * a[..., None] / np.maximum(tot, 1e-4)[..., None]
        over[y0:y1, x0:x1, 3] = tot
        save_rgba(f'out/{self.name}-under.png', under); save_rgba(f'out/{self.name}-over.png', over)
        if self.stickers: save_rgba(f'out/{self.name}-decor.png', decor)
        check = Image.new('RGBA', (full.shape[1], full.shape[0]), (205, 205, 210, 255))
        check.alpha_composite(Image.fromarray((np.clip(full, 0, 1) * 255).astype(np.uint8), 'RGBA'))
        check.save(f'tmp/{self.name}-check.png')
        print('LAYOUT', self.name, 'body', self.bw, self.bh, 'pad', round(self.pad, 3), 'lcd',
              [round(x / self.bw, 5), round(y / self.bh, 5), round(w / self.bw, 5), round(h / self.bh, 5)])


def small():
    c = Cam('camera-small', 300.0, 290.0)
    bw, bh, T = c.bw, c.bh, c.T
    body = c.silver()
    c.body(30, body)
    dark = c.mat('Dark', (0.03, 0.03, 0.035), 0.4)
    trim = c.silver('Trim', (0.72, 0.72, 0.75), rough=0.22)
    # Viewfinder window, top left, in a raised silver surround.
    c.box(10, 10, 50, 40, 10, T - 0.5, T + 3.0, trim, bevel=1.6, name='VFring')
    c.box(17, 17, 36, 26, 3, T + 2.0, T + 3.3, dark, name='VF')
    vg = c.mat('VFglass', (0.05, 0.06, 0.09), 0.05, spec=0.7)
    c.box(22, 21, 26, 18, 2, T + 3.3, T + 3.4, vg, name='VFg')
    # Mode slider rail with a yellow-green tab; small buttons to the right.
    c.box(78, 31, 140, 18, 9, T - 0.5, T + 1.2, trim, bevel=0.8, name='Rail')
    c.box(80, 33, 12, 14, 4, T + 1.2, T + 2.6, c.mat('Tab', (0.78, 0.92, 0.12), 0.3), bevel=0.6, name='Tab')
    c.box(118, 33, 26, 14, 7, T + 1.2, T + 3.6, trim, bevel=1.5, name='Knob')
    for i, x in enumerate([226, 252]):
        c.box(x, 31, 22, 18, 3, T - 0.5, T + 2.6, trim, bevel=1.0, name=f'Mb{i}')
    for x, s in [(110, '▶'), (128, '●'), (148, '▣'), (237, '◁'), (263, '▷')]:
        c.text(x, 22, s, 8, fill=(170, 40, 50, 230) if s == '●' else (45, 48, 56, 230))
    c.text(258, 61, 'DIGITAL ZOOM', 7.5, fill=(45, 48, 56, 235), font=COND)
    # Printed blue pills: DISP | BACK | MENU/OK.
    for x, w, t in [(28, 44, 'DISP'), (74, 44, 'BACK'), (120, 64, 'MENU/OK')]:
        c.pill(x, 58, w, 13)
        c.text(x + w / 2, 64.5, t, 7, fill=(52, 70, 160, 240), font=COND)
    # Three flat buttons under them.
    for i, x in enumerate([28, 76, 124]):
        c.box(x, 80, 44, 11, 5, T - 0.5, T + 1.8, trim, bevel=1.0, name=f'Fb{i}')
    # Screen.
    c.screen(34, 116, 128, 104, bezel_b=16, bezel=7, r=10)
    # Barcode sticker beside the screen, turned on its side.
    stk = c.mat('Label', (0.93, 0.93, 0.9), 0.6)
    c.box(182, 112, 30, 70, 1.5, T, T + 0.3, stk, name='Label')
    bars = [1, 2, 1, 1, 3, 1, 2, 1, 1, 2, 3, 1, 1, 2, 1, 3, 1, 1, 2, 1]
    yb = 118
    for i, wbar in enumerate(bars):
        if i % 2 == 0:
            c.box(185, yb, 13, wbar * 0.9, 0.05, T + 0.3, T + 0.35, dark, name='Bar')
        yb += wbar * 0.9 + 0.6
    bpy.ops.object.text_add(location=(*c.B(205, 147), T + 0.35)); tx = bpy.context.object
    tx.data.body = '001712'; tx.data.align_x = 'CENTER'; tx.data.align_y = 'CENTER'; tx.data.size = 6.5
    tx.rotation_euler = (0, 0, math.radians(90)); tx.data.materials.append(dark)
    # A long groove, and the strap lug on the right edge.
    c.box(230, 112, 16, 110, 8, T - 0.5, T + 2.2, trim, bevel=2.4, name='Groove')
    c.box(bw - 12, 150, 20, 26, 6, 2, T - 2, dark, bevel=1.5, name='Lug')
    c.finish()


def medium():
    c = Cam('camera-medium', 360.0, 132.0)
    bw, bh, T = c.bw, c.bh, c.T
    body = c.silver()
    c.body(12, body)
    trim = c.silver('Trim', (0.74, 0.74, 0.77), rough=0.2)
    dark = c.mat('Dark', (0.03, 0.03, 0.035), 0.4)
    # Lens block at the left end: a raised slab with a white label.
    c.box(4, 46, 92, 82, 8, T - 1, T + 6, trim, bevel=2.2, name='LensBlock')
    lab = c.mat('LensLabel', (0.94, 0.94, 0.92), 0.5)
    c.box(14, 60, 74, 50, 3, T + 6, T + 6.25, lab, name='LensLabelPlate')
    blue = c.mat('LabelBlue', (0.05, 0.22, 0.62), 0.45)
    c.box(17, 70, 28, 30, 2, T + 6.25, T + 6.35, blue, name='LabelBlue')
    for (txt, x, y, size, col) in [('AF', 31, 85, 10, (1, 1, 1)), ('6.5mm', 66, 74, 7, (0.08, 0.08, 0.1)),
                                    ('1:2.8', 66, 86, 9, (0.75, 0.08, 0.08)), ('LENS', 66, 98, 6, (0.08, 0.08, 0.1))]:
        bpy.ops.object.text_add(location=(*c.B(x, y), T + 6.4)); tx = bpy.context.object
        tx.data.body = txt; tx.data.align_x = 'CENTER'; tx.data.align_y = 'CENTER'; tx.data.size = size
        tx.data.materials.append(c.mat('T' + txt, col, 0.5))
    # Screen in the middle, a little raised from the body.
    c.screen(108, 22, 118, 82, bezel_b=12, bezel=6, r=7)
    c.text(167, 119, 'DIGITAL  4R', 6.5, fill=(55, 58, 66, 230), font=COND)
    # Control plate on the right: brushed, recessed, with a d-pad and buttons.
    plate = c.silver('Plate', (0.70, 0.70, 0.73), rough=0.18)
    c.box(238, 8, 112, 116, 10, T - 1.5, T + 0.2, plate, bevel=1.5, name='Plate')
    px, py = 296, 66
    pad_m = c.silver('Pad', (0.85, 0.85, 0.87), rough=0.25)
    arm = 15
    cross = [(px - arm * 0.62, py - arm * 1.9), (px + arm * 0.62, py - arm * 1.9), (px + arm * 0.62, py - arm * 0.62),
             (px + arm * 1.9, py - arm * 0.62), (px + arm * 1.9, py + arm * 0.62), (px + arm * 0.62, py + arm * 0.62),
             (px + arm * 0.62, py + arm * 1.9), (px - arm * 0.62, py + arm * 1.9), (px - arm * 0.62, py + arm * 0.62),
             (px - arm * 1.9, py + arm * 0.62), (px - arm * 1.9, py - arm * 0.62), (px - arm * 0.62, py - arm * 0.62)]
    c.poly(cross, T + 0.2, T + 3.2, pad_m, bevel=2.0, name='Cross')
    c.circle(px, py, 11.5, T + 3.0, T + 5.2, c.mat('Red', (0.75, 0.06, 0.07), 0.2, spec=0.7), bevel=1.6, name='OK')
    for x, y in [(256, 30), (256, 104)]:
        c.circle(x, y, 9, T + 0.2, T + 3.4, trim, bevel=1.8, name='RBtn')
    for x, y in [(318, 20), (318, 112)]:
        c.box(x - 14, y - 5, 28, 10, 5, T + 0.2, T + 2.6, trim, bevel=1.2, name='OBtn')
    # Mode strip: black with little icons.
    c.box(334, 32, 13, 52, 3, T + 0.2, T + 0.6, dark, name='ModeStrip')
    c.text(256, 18, 'MENU', 6, font=COND); c.text(256, 118, 'SCENE', 6, font=COND)
    c.text(270, 66, '−', 9); c.text(323, 66, '+', 9)
    # Stickers: hearts, stars and a sparkle (their own layer, untinted).
    c.heart(338, 16, 9, -12, (0.06, 0.28, 0.85), T + 1.4, name='HeartBlue')
    c.heart(350, 30, 6, 10, (0.1, 0.55, 0.62), T + 1.3, name='HeartTeal')
    c.heart(122, 12, 6.5, -8, (0.72, 0.55, 0.92), T + 1.3, name='HeartLilac')
    c.star(232, 112, 8, 12, (0.95, 0.75, 0.2), T + 1.3, metal=0.7, name='StarGold')
    c.star(100, 22, 7, -6, (0.85, 0.88, 0.95), T + 1.2, points=4, inner=0.3, metal=0.9, name='Sparkle')
    c.star(355, 56, 5, 8, (0.92, 0.85, 0.98), T + 1.2, points=4, inner=0.3, metal=0.9, name='Sparkle2')
    c.finish()


def large():
    c = Cam('camera-large', 340.0, 284.0)
    bw, bh, T = c.bw, c.bh, c.T
    body = c.silver()
    c.body(16, body)
    trim = c.silver('Trim', (0.75, 0.75, 0.78), rough=0.22)
    dark = c.mat('Dark', (0.03, 0.03, 0.035), 0.4)
    # The swivel lens barrel across the top, over a dark gap.
    c.box(14, 84, 226, 16, 4, T - 0.5, T + 0.4, dark, bevel=0.6, name='Gap')
    barrel = c.silver('Barrel', (0.82, 0.82, 0.84), rough=0.25)
    c.box(10, 6, 232, 78, 18, T + 0.5, T + 13, barrel, bevel=6.0, name='Barrel')
    c.box(36, 22, 148, 56, 28, T + 12.6, T + 13.4, trim, bevel=1.0, name='BarrelFace')
    # Flash window, a small sensor, a second small lens, and the main lens.
    fl = c.mat('Flash', (0.85, 0.85, 0.82), 0.15, spec=0.8)
    c.box(46, 36, 40, 22, 3, T + 13.2, T + 14.2, fl, bevel=0.6, name='Flash')
    c.circle(112, 34, 6, T + 13.2, T + 14.4, c.mat('Sensor', (0.3, 0.25, 0.2), 0.2, spec=0.7), bevel=0.8, name='Sensor')
    c.circle(112, 60, 12, T + 13.2, T + 15.0, dark, bevel=1.0, name='Lens2')
    c.circle(112, 60, 7, T + 15.0, T + 15.2, c.mat('L2g', (0.04, 0.05, 0.08), 0.04, spec=0.8), name='Lens2g')
    c.circle(158, 48, 26, T + 13.2, T + 17, trim, bevel=1.5, name='LensRing')
    c.circle(158, 48, 21, T + 17, T + 18, dark, bevel=0.8, name='LensBlack')
    lg = c.mat('LensGlass', (0.05, 0.06, 0.12), 0.03, spec=0.9)
    c.circle(158, 48, 14, T + 18, T + 18.3, lg, name='LensGlass')
    c.circle(158, 48, 5, T + 18.3, T + 18.4, c.mat('LensIn', (0.12, 0.1, 0.25), 0.05, spec=0.9), name='LensIn')
    bpy.ops.object.text_add(location=(*c.B(126, 15), T + 13.1)); tx = bpy.context.object
    tx.data.body = 'AF 6.5mm  1:2.8'; tx.data.align_x = 'CENTER'; tx.data.align_y = 'CENTER'; tx.data.size = 6.5
    tx.data.materials.append(c.mat('Engrave', (0.2, 0.2, 0.22), 0.5))
    # Right column: a raised block with the zoom rocker, a knurled wheel on the edge.
    c.box(252, 6, 82, 110, 12, T - 0.5, T + 3, trim, bevel=2.0, name='Column')
    c.box(262, 66, 64, 26, 13, T + 3, T + 4.2, c.mat('RockerWell', (0.5, 0.5, 0.52), 0.4, metal=0.6), bevel=1.0, name='Well')
    c.box(265, 69, 28, 20, 9, T + 4.2, T + 6.8, trim, bevel=1.8, name='RockW')
    c.box(295, 69, 28, 20, 9, T + 4.2, T + 6.8, trim, bevel=1.8, name='RockT')
    c.text(279, 79, 'W', 8, fill=(60, 62, 70, 240)); c.text(309, 79, 'T', 8, fill=(60, 62, 70, 240))
    c.text(294, 58, 'ZOOM', 7, fill=(70, 72, 80, 235), font=COND)
    wheel = c.silver('Wheel', (0.7, 0.7, 0.72), rough=0.3)
    c.box(bw - 8, 70, 14, 56, 4, 2, T - 1, wheel, bevel=1.2, name='Wheel')
    # The screen, bottom left.
    c.screen(28, 136, 140, 104, bezel_b=0, bezel=8, r=8)
    # Round control pad with a cross, icons around it.
    px, py, R = 262, 176, 42
    c.circle(px, py, R, T - 0.5, T + 1.4, trim, bevel=1.4, name='Ring')
    c.circle(px, py, R * 0.62, T + 1.4, T + 1.6, c.mat('RingIn', (0.45, 0.45, 0.47), 0.35, metal=0.7), name='RingIn')
    pad_m = c.silver('PadX', (0.86, 0.86, 0.88), rough=0.28)
    a = R * 0.2
    cross = [(px - a, py - a * 2.6), (px + a, py - a * 2.6), (px + a, py - a), (px + a * 2.6, py - a), (px + a * 2.6, py + a),
             (px + a, py + a), (px + a, py + a * 2.6), (px - a, py + a * 2.6), (px - a, py + a), (px - a * 2.6, py + a),
             (px - a * 2.6, py - a), (px - a, py - a)]
    c.poly(cross, T + 1.6, T + 4.6, pad_m, bevel=2.0, name='Cross')
    c.circle(px, py, 3, T + 4.6, T + 5.0, trim, name='Dot')
    c.text(px, py - R - 7, 'ϟ', 10); c.text(px - R - 8, py, '⟲', 9); c.text(px + R + 8, py, '✿', 9); c.text(px, py + R + 7, '◷', 9)
    c.text(px - 36, py - R + 2, '−', 9); c.text(px + 36, py - R + 2, '+', 9)
    # Two buttons with labels, a little Li-ion sticker, and a small button.
    for x, t in [(222, 'DSPL/LCD'), (268, 'MENU')]:
        c.circle(x, 252, 9, T - 0.5, T + 3, trim, bevel=2.0, name='Btn')
        c.text(x, 271, t, 6.5, fill=(45, 48, 56, 235), font=COND)
    c.text(245, 250, 'ON/\nOFF', 5.5, fill=(45, 48, 56, 230), font=COND)
    stk = c.mat('Li', (0.95, 0.95, 0.93), 0.6)
    c.box(308, 142, 26, 30, 3, T, T + 0.25, stk, name='LiLabel')
    for txt, y, size in [('Li-ion', 151, 5.5), ('RECYCLE', 163, 3.6)]:
        bpy.ops.object.text_add(location=(*c.B(321, y), T + 0.3)); tx = bpy.context.object
        tx.data.body = txt; tx.data.align_x = 'CENTER'; tx.data.align_y = 'CENTER'; tx.data.size = size
        tx.data.materials.append(dark)
    c.circle(312, 252, 10, T - 0.5, T + 2.5, c.mat('Brass', (0.78, 0.66, 0.45), 0.3, metal=0.9), bevel=2.0, name='Brass')
    c.finish()


if __name__ == '__main__':
    which = sys.argv[1:] or ['small', 'medium', 'large']
    for w in which: {'small': small, 'medium': medium, 'large': large}[w]()
