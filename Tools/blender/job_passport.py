import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np
from PIL import Image, ImageDraw, ImageFont
from scene import *
from job_sprites import principled, save_rgba, key_light
from job_camera import prism, rrect_points
from paper import render_sheet
from shapes import ticket
os.makedirs('tmp', exist_ok=True)
which = sys.argv[1:] or ['pass', 'passport']

if 'pass' in which:
    # The boarding pass, tucked in: a gentle curve where the passport holds it.
    W, H = 138, 130
    def z(x, y):
        v = (y + H / 2) / H
        return 0.4 + 1.2 * math.sin(math.pi * (x + W / 2) / W) * 0.6 + 2.0 * max(0, 0.45 - v)
    render_sheet('pass-flight-passport', W, H, 12, ticket(W, H, None, corner=8), z, nx=220)

if 'passport' in which:
    W, H, T, pad = 152.0, 214.0, 4.0, 14
    s = reset(); world(0.25)
    camera(W, H, pad); floor(); key_light(364)
    soft = area(600, (-40, 60, 480), 1.0e5, target=(-40, 60, 0), shape='RECTANGLE', size_y=80)
    soft.rotation_euler = (0, 0, math.radians(-35))
    # Gold foil artwork, top-left origin in points.
    Qx = 8
    art = Image.new('L', (int(W * Qx), int(H * Qx)), 0); d = ImageDraw.Draw(art)
    f = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf', int(11 * Qx))
    word = 'PASSPORT'; x = W / 2 * Qx - sum(d.textlength(c, font=f) + 3.2 * Qx for c in word) / 2
    for c in word:
        d.text((x, 21 * Qx), c, font=f, fill=255, anchor='lm'); x += d.textlength(c, font=f) + 3.2 * Qx
    # A generic globe: circle, meridians, parallels.
    cx, cy, r = W / 2 * Qx, 54 * Qx, 17 * Qx; lw = int(1.1 * Qx)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=255, width=lw)
    for k in (0.35, 0.7):
        d.ellipse((cx - r * k, cy - r, cx + r * k, cy + r), outline=255, width=int(lw * 0.8))
    d.line((cx, cy - r, cx, cy + r), fill=255, width=int(lw * 0.8))
    for t in (-0.5, 0, 0.5):
        yy = cy + r * t; half = r * math.sqrt(1 - t * t)
        d.line((cx - half, yy, cx + half, yy), fill=255, width=int(lw * 0.8))
    d.ellipse((cx - r * 1.25, cy - r * 1.25, cx + r * 1.25, cy + r * 1.25), outline=255, width=int(lw * 0.6))
    # The chip mark near the bottom (hidden in the widget, there for the whole cover).
    bx, by = W / 2 * Qx, (H - 22) * Qx
    d.rounded_rectangle((bx - 9 * Qx, by - 5 * Qx, bx + 9 * Qx, by + 5 * Qx), radius=2 * Qx, outline=255, width=lw)
    d.ellipse((bx - 3 * Qx, by - 3 * Qx, bx + 3 * Qx, by + 3 * Qx), outline=255, width=lw)
    ap = os.path.abspath('tmp/passport-foil.png'); art.save(ap)
    m, b = principled('Cover', (0.025, 0.045, 0.11), 0.55, spec=0.35)
    n = m.node_tree.nodes; L = m.node_tree.links
    tc = n.new('ShaderNodeTexCoord')
    foil = image_node(n, ap); L.new(tc.outputs['Generated'], foil.inputs['Vector'])
    # Leather grain.
    vor = n.new('ShaderNodeTexVoronoi'); vor.inputs['Scale'].default_value = 1.1
    L.new(tc.outputs['Object'], vor.inputs['Vector'])
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 2.5; nz.inputs['Detail'].default_value = 8
    L.new(tc.outputs['Object'], nz.inputs['Vector'])
    h = n.new('ShaderNodeMath'); L.new(vor.outputs['Distance'], h.inputs[0]); L.new(nz.outputs['Fac'], h.inputs[1])
    # Foil is pressed in: lower where the art is.
    press = n.new('ShaderNodeMath'); press.operation = 'MULTIPLY'; press.inputs[1].default_value = -2.5
    L.new(foil.outputs['Color'], press.inputs[0])
    hh = n.new('ShaderNodeMath'); L.new(h.outputs[0], hh.inputs[0]); L.new(press.outputs[0], hh.inputs[1])
    bp = n.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 0.4; bp.inputs['Distance'].default_value = 0.25
    L.new(hh.outputs[0], bp.inputs['Height']); L.new(bp.outputs[0], b.inputs['Normal'])
    # Mix in gold where the foil is.
    gold, gb = principled('Gold', (0.83, 0.63, 0.3), 0.28, spec=0.5); gb.inputs['Metallic'].default_value = 1
    gn = gold.node_tree.nodes['Principled BSDF']
    mix = n.new('ShaderNodeMixShader')
    g2 = n.new('ShaderNodeBsdfPrincipled'); g2.inputs['Base Color'].default_value = (0.83, 0.63, 0.3, 1)
    g2.inputs['Metallic'].default_value = 1; g2.inputs['Roughness'].default_value = 0.3
    L.new(bp.outputs[0], g2.inputs['Normal'])
    L.new(foil.outputs['Color'], mix.inputs['Fac']); L.new(b.outputs[0], mix.inputs[1]); L.new(g2.outputs[0], mix.inputs[2])
    L.new(mix.outputs[0], n['Material Output'].inputs['Surface'])
    prism(rrect_points(0, 0, W, H, 9), 0.5, 0.5 + T, m, bevel=1.4, name='Passport')
    img = render(os.path.abspath('tmp/passport.png'))
    save_rgba('out/passport.png', img)
