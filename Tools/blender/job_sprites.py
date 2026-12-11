import sys, os, math, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np
from PIL import Image, ImageDraw, ImageFont
from scene import *
from shapes import Q
which = (sys.argv[1:] or ['tape', 'pin', 'film']) if __name__ == '__main__' else []
os.makedirs('tmp', exist_ok=True)
def smooth(t): t = max(0.0, min(1.0, t)); return t * t * (3 - 2 * t)

def key_light(S):
    return area(S * 0.9, (-1.1 * S, 1.0 * S, 0.85 * S), 2.6e6 * (S / 364) ** 2)

def principled(name, color, rough, alpha=1.0, spec=0.5):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*color, 1); b.inputs['Roughness'].default_value = rough
    b.inputs['Alpha'].default_value = alpha; b.inputs['Specular IOR Level'].default_value = spec
    return m, b

def save_rgba(path, arr):
    Image.fromarray((np.clip(arr, 0, 1) * 255 + .5).astype(np.uint8), 'RGBA').save(path, optimize=True)

# ---------------------------------------------------------------- tape
def tape(name, length, thick, seed):
    rnd = random.Random(seed)
    s = reset(); world(0.3)
    pad = 10
    camera(length, thick, pad); floor(); key_light(364)
    o = grid(length, thick, 200, 60)
    def z(x, y):
        u = x / length
        return 0.6 + 0.25 * math.sin(u * 40 + rnd.random() * 0.01) * 0 + 0.4 * math.sin(u * 7 + seed)
    deform(o, z)
    # Torn ends.
    m = Image.new('L', (int(length * Q), int(thick * Q)), 0); d = ImageDraw.Draw(m)
    pts = []
    teeth = 9
    for i in range(teeth + 1):
        pts.append(((length - rnd.uniform(0, thick * 0.12)) * Q, thick * i / teeth * Q))
    for i in range(teeth, -1, -1):
        pts.append((rnd.uniform(0, thick * 0.12) * Q, thick * i / teeth * Q))
    d.polygon(pts, fill=255)
    mp = os.path.abspath(f'tmp/{name}-mask.png'); m.save(mp)
    mat, b = principled('T', (0.96, 0.92, 0.8), 0.6, 1.0, 0.3)
    n = mat.node_tree.nodes; L = mat.node_tree.links
    mask = image_node(n, mp)
    mul = n.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; mul.inputs[1].default_value = 0.62
    L.new(mask.outputs['Color'], mul.inputs[0]); L.new(mul.outputs[0], b.inputs['Alpha'])
    # Crinkles and paper fibers.
    tc = n.new('ShaderNodeTexCoord')
    w = n.new('ShaderNodeTexWave'); w.inputs['Scale'].default_value = 0.05; w.inputs['Distortion'].default_value = 14
    w.inputs['Detail'].default_value = 4; w.bands_direction = 'Y'
    L.new(tc.outputs['Object'], w.inputs['Vector'])
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 1.2; nz.inputs['Detail'].default_value = 10
    L.new(tc.outputs['Object'], nz.inputs['Vector'])
    wm = n.new('ShaderNodeMath'); wm.operation = 'MULTIPLY'; wm.inputs[1].default_value = 0.35; L.new(w.outputs['Fac'], wm.inputs[0])
    add = n.new('ShaderNodeMath'); L.new(wm.outputs[0], add.inputs[0]); L.new(nz.outputs['Fac'], add.inputs[1])
    bp = n.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 0.35; bp.inputs['Distance'].default_value = 0.4
    L.new(add.outputs[0], bp.inputs['Height']); L.new(bp.outputs[0], b.inputs['Normal'])
    o.data.materials.append(mat)
    img = render(os.path.abspath(f'tmp/{name}.png'))
    save_rgba(f'out/{name}.png', img)

if 'tape' in which:
    tape('tape-1', 150, 44, 1)
    tape('tape-2', 150, 44, 5)

# ---------------------------------------------------------------- pin
if 'pin' in which:
    s = reset(); world(0.35)
    R = 20  # base radius in points
    camera(8 * R, 8 * R, 0)
    floor(); key_light(364)
    plastic, b = principled('Pl', (0.62, 0.04, 0.05), 0.18, spec=0.6)
    b.inputs['Coat Weight'].default_value = 0.6; b.inputs['Coat Roughness'].default_value = 0.05
    b.inputs['Subsurface Weight'].default_value = 0.15
    metal, mb = principled('Me', (0.8, 0.8, 0.82), 0.25); mb.inputs['Metallic'].default_value = 1
    parts = []
    def cyl(r1, r2, depth, z0, mat, bevel=0.0, verts=64):
        bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth, location=(0, 0, z0 + depth / 2))
        o = bpy.context.object; o.data.materials.append(mat)
        if bevel:
            md = o.modifiers.new('B', 'BEVEL'); md.width = bevel; md.segments = 4
        bpy.ops.object.shade_smooth(); parts.append(o); return o
    cyl(0.35, 0.35, 4, -2, metal)                 # needle stub at the paper
    cyl(R * 0.62, R * 0.58, R * 0.22, 0, plastic, bevel=R * 0.06)     # flat base
    cyl(R * 0.32, R * 0.42, R * 0.95, R * 0.2, plastic, bevel=R * 0.03)  # grip, flaring
    cyl(R * 0.78, R * 0.72, R * 0.3, R * 1.1, plastic, bevel=R * 0.12)   # cap
    # Lean toward the bottom right, as if pushed in at an angle.
    bpy.ops.object.empty_add(location=(0, 0, 0)); e = bpy.context.object
    for p in parts: p.parent = e
    e.rotation_euler = (math.radians(24), math.radians(14), 0)
    img = render(os.path.abspath('tmp/pin.png'))
    save_rgba('out/pin.png', img)

# ---------------------------------------------------------------- film
def film(count):
    cw = 100.0; ch = cw / 1.5; gap = cw * 0.04; band = ch * 0.24
    L_ = count * cw + (count + 1) * gap; H_ = ch + 2 * band
    name = f'film-{count}'
    pad = 14
    # Mask (holes punched) and edge printing.
    m = Image.new('L', (int(L_ * Q), int(H_ * Q)), 255); d = ImageDraw.Draw(m)
    hh, hw, sp = band * 0.36, band * 0.48, band * 0.95
    x = sp * 0.3
    while x < L_:
        for y in (band * 0.12, H_ - band * 0.12 - hh):
            d.rounded_rectangle((x * Q, y * Q, (x + hw) * Q, (y + hh) * Q), radius=hh * 0.25 * Q, fill=0)
        x += sp
    mp = os.path.abspath(f'tmp/{name}-mask.png'); m.save(mp)
    alb = Image.new('RGB', (int(L_ * Q), int(H_ * Q)), (30, 18, 9)); da = ImageDraw.Draw(alb)
    font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf', int(band * 0.26 * Q))
    ink = (235, 140, 45)
    cells = []
    for i in range(count):
        cx = gap + i * (cw + gap); cells.append((cx, band, cw, ch))
        da.rectangle((cx * Q, band * Q, (cx + cw) * Q, (band + ch) * Q), fill=(4, 3, 3))
        da.text(((cx + band * 0.3) * Q, (H_ - band * 0.73) * Q), f'{14 + i}', font=font, fill=ink, anchor='lm')
        da.text(((cx + cw / 2) * Q, (H_ - band * 0.73) * Q), f'▸{14 + i}A', font=font, fill=ink, anchor='lm')
        if i == 0:
            da.text(((cx + band * 0.3) * Q, band * 0.73 * Q), 'SAFETY FILM 400', font=font, fill=ink, anchor='lm')
    ap = os.path.abspath(f'tmp/{name}-albedo.png'); alb.save(ap)
    s = reset(); world(0.3)
    camera(L_, H_, pad); floor(); key_light(364)
    o = grid(L_, H_, 300, 80)
    deform(o, lambda x, y: 1.0 + 2.2 * ((y / (H_ / 2)) ** 2) + 0.8 * math.sin(x / L_ * 5))
    mat, b = principled('F', (0, 0, 0), 0.1, spec=0.6)
    n = mat.node_tree.nodes; Ln = mat.node_tree.links
    at = image_node(n, ap, non_color=False); Ln.new(at.outputs['Color'], b.inputs['Base Color'])
    mk = image_node(n, mp)
    mix = n.new('ShaderNodeMixShader'); tr = n.new('ShaderNodeBsdfTransparent'); out = n['Material Output']
    Ln.new(mk.outputs['Color'], mix.inputs['Fac']); Ln.new(tr.outputs[0], mix.inputs[1]); Ln.new(b.outputs[0], mix.inputs[2])
    Ln.new(mix.outputs[0], out.inputs['Surface'])
    o.data.materials.append(mat)
    strip = area(240, (-60, 80, 500), 1.2e5, target=(-60, 80, 0), shape='RECTANGLE', size_y=60)
    strip.rotation_euler = (0, 0, math.radians(-35))
    full = render(os.path.abspath(f'tmp/{name}-full.png'))
    # Reflections only, for over the pictures.
    at.image = None
    b.inputs['Base Color'].default_value = (0, 0, 0, 1)
    Ln.remove(b.inputs['Base Color'].links[0])
    [x for x in bpy.data.objects if x.name.startswith('Plane')][0].hide_render = True
    spec = render(os.path.abspath(f'tmp/{name}-spec.png'))
    Hh, Ww = full.shape[:2]; P = pad * PX
    under = full.copy(); over = np.zeros_like(full)
    S = spec[..., :3].mean(-1)
    for (cx, cy, w, h) in cells:
        x0, y0 = int(round(P + cx * PX)), int(round(P + cy * PX)); x1, y1 = int(round(P + (cx + w) * PX)), int(round(P + (cy + h) * PX))
        under[y0:y1, x0:x1, 3] = 0
        over[y0:y1, x0:x1, :3] = 1; over[y0:y1, x0:x1, 3] = np.clip(S[y0:y1, x0:x1] * 0.8, 0, 0.55)
    save_rgba(f'out/{name}-under.png', under); save_rgba(f'out/{name}-over.png', over)

if 'film' in which:
    film(2); film(3)
