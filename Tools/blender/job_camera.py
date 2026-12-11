import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, bmesh, numpy as np
from PIL import Image, ImageDraw, ImageFont
from scene import *
from job_sprites import principled, save_rgba, key_light
os.makedirs('tmp', exist_ok=True)

def rrect_points(cx, cy, w, h, r, seg=10):
    pts = []
    for (ox, oy, a0) in [(w/2 - r, h/2 - r, 0), (-w/2 + r, h/2 - r, 90), (-w/2 + r, -h/2 + r, 180), (w/2 - r, -h/2 + r, 270)]:
        for k in range(seg + 1):
            a = math.radians(a0 + 90 * k / seg)
            pts.append((cx + ox + r * math.cos(a), cy + oy + r * math.sin(a)))
    return pts

def prism(pts, z0, z1, mat, bevel=0.0, name='P'):
    me = bpy.data.meshes.new(name); bm = bmesh.new()
    bot = [bm.verts.new((x, y, z0)) for x, y in pts]
    top = [bm.verts.new((x, y, z1)) for x, y in pts]
    bm.faces.new(top); bm.faces.new(list(reversed(bot)))
    n = len(pts)
    for i in range(n):
        bm.faces.new([bot[i], bot[(i + 1) % n], top[(i + 1) % n], top[i]])
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    o.data.materials.append(mat)
    if bevel:
        md = o.modifiers.new('B', 'BEVEL'); md.width = bevel; md.segments = 5; md.limit_method = 'ANGLE'
        md.angle_limit = math.radians(50)
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    bpy.ops.object.shade_auto_smooth(angle=math.radians(40)) if hasattr(bpy.ops.object, 'shade_auto_smooth') else None
    o.select_set(False)
    return o

def disc(cx, cy, r, z0, z1, mat, bevel=0.0, name='D'):
    pts = [(cx + r * math.cos(2 * math.pi * k / 96), cy + r * math.sin(2 * math.pi * k / 96)) for k in range(96)]
    return prism(pts, z0, z1, mat, bevel, name)

def camera_render(name, bw, bh, wide):
    pad = 0.06 * min(bw, bh) + 6
    s = reset(); world(0.25)
    camera(bw, bh, pad); floor(); key_light(364)
    soft = area(900, (-60, 60, 520), 1.6e5, target=(-60, 60, 0), shape='RECTANGLE', size_y=120)
    soft.rotation_euler = (0, 0, math.radians(-38))
    m = min(bw, bh) / 0.91  # the widget's short side
    # Layout, image coordinates (top-left origin), as FramePainter.CameraLayout.
    sx, sy = bw * 0.06, bh * 0.21; sw, sh = bw * (0.6 if wide else 0.62), bh * 0.71
    li = m * 0.03; lcd = (sx + li, sy + li, sw - 2 * li, sh - 2 * li)
    eye = (sx + sw * 0.06, bh * 0.035, sw * 0.3, bh * 0.14)
    colx = (sx + sw + bw) / 2; room = bw - (sx + sw)
    dial_r = min(room * 0.36, bh * 0.2); dial = (colx, bh * 0.56)
    btn_r = min(room * 0.12, bh * 0.06)
    buttons = [('Q', colx - dial_r * 0.6, bh * 0.2), ('AF', colx + dial_r * 0.6, bh * 0.2),
               ('▶', colx - dial_r * 0.6, bh * 0.88), ('✕', colx + dial_r * 0.6, bh * 0.88)]
    lamp = (bw - room * 0.16, bh * 0.06)
    B = lambda x, y: (x - bw / 2, bh / 2 - y)  # image -> blender
    T = 16.0  # body top
    # Labels printed on the body.
    Qx = 8
    lab = Image.new('RGBA', (int(bw * Qx), int(bh * Qx)), (0, 0, 0, 0)); d = ImageDraw.Draw(lab)
    f = lambda sz: ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', max(8, int(sz * Qx)))
    u = m / 170
    d.text(((eye[0] + eye[2] + 10 * u) * Qx, (eye[1] + eye[3] / 2) * Qx), 'MENU', font=f(6.5 * u), fill=(235, 235, 235, 220), anchor='lm')
    menu_w = d.textlength('MENU', font=f(6.5 * u)) / Qx
    d.text(((eye[0] + eye[2] + 10 * u + menu_w + 7 * u) * Qx, (eye[1] + eye[3] / 2) * Qx), 'INFO', font=f(6.5 * u), fill=(235, 235, 235, 220), anchor='lm')
    for t, x, y in buttons:
        d.text(((x) * Qx, (y + btn_r + 4.5 * u) * Qx), t, font=f(max(3, btn_r * 0.75)), fill=(235, 235, 235, 200), anchor='mm')
    lp = os.path.abspath(f'tmp/{name}-labels.png'); lab.save(lp)
    # Body: textured black plastic, labels printed on top.
    body_m, bb = principled('Body', (0.035, 0.035, 0.037), 0.5, spec=0.45)
    n = body_m.node_tree.nodes; L = body_m.node_tree.links
    tc = n.new('ShaderNodeTexCoord')
    vor = n.new('ShaderNodeTexVoronoi'); vor.inputs['Scale'].default_value = 1.4
    L.new(tc.outputs['Object'], vor.inputs['Vector'])
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 3; nz.inputs['Detail'].default_value = 8
    L.new(tc.outputs['Object'], nz.inputs['Vector'])
    add = n.new('ShaderNodeMath'); L.new(vor.outputs['Distance'], add.inputs[0]); L.new(nz.outputs['Fac'], add.inputs[1])
    bp = n.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 0.35; bp.inputs['Distance'].default_value = 0.3
    L.new(add.outputs[0], bp.inputs['Height']); L.new(bp.outputs[0], bb.inputs['Normal'])
    li_n = image_node(n, lp, non_color=False)
    L.new(tc.outputs['Generated'], li_n.inputs['Vector'])
    mx = n.new('ShaderNodeMix'); mx.data_type = 'RGBA'
    mx.inputs['A'].default_value = (0.035, 0.035, 0.037, 1)
    L.new(li_n.outputs['Alpha'], mx.inputs['Factor']); L.new(li_n.outputs['Color'], mx.inputs['B'])
    L.new(mx.outputs['Result'], bb.inputs['Base Color'])
    body = prism(rrect_points(0, 0, bw, bh, min(bw, bh) * 0.11), 0, T, body_m, bevel=3.5, name='Body')
    # Screen: glass over a black panel, in a slightly raised bezel.
    bez_m, _ = principled('Bezel', (0.012, 0.012, 0.014), 0.25, spec=0.5)
    cx, cy = B(sx + sw / 2, sy + sh / 2)
    prism(rrect_points(cx, cy, sw, sh, 4 * u), T - 1, T + 0.8, bez_m, bevel=0.8, name='Bezel')
    glass_m, gb = principled('Glass', (0, 0, 0), 0.03, spec=0.5)
    lx, ly = B(lcd[0] + lcd[2] / 2, lcd[1] + lcd[3] / 2)
    prism(rrect_points(lx, ly, lcd[2], lcd[3], 1.0), T + 0.8, T + 0.9, glass_m, name='Glass')
    # Viewfinder: rubber eyepiece with dark glass.
    rub_m, rb = principled('Rubber', (0.02, 0.02, 0.022), 0.8, spec=0.3)
    ex, ey = B(eye[0] + eye[2] / 2, eye[1] + eye[3] / 2)
    prism(rrect_points(ex, ey, eye[2], eye[3], eye[3] * 0.3), T - 1, T + 5, rub_m, bevel=1.5, name='Eye')
    vg_m, vgb = principled('VGlass', (0.04, 0.05, 0.08), 0.05, spec=0.6)
    prism(rrect_points(ex, ey, eye[2] * 0.56, eye[3] * 0.56, eye[3] * 0.1), T + 3.5, T + 5.2, vg_m, name='VG')
    # Dial: knurled metal ring around a four-way pad, SET in the middle.
    dial_m, dmb = principled('Dial', (0.25, 0.25, 0.27), 0.3, spec=0.5); dmb.inputs['Metallic'].default_value = 0.85
    nd = dial_m.node_tree.nodes; Ld = dial_m.node_tree.links
    tc2 = nd.new('ShaderNodeTexCoord'); wv = nd.new('ShaderNodeTexWave'); wv.wave_type = 'RINGS'
    wv.inputs['Scale'].default_value = 0.6; wv.inputs['Distortion'].default_value = 0
    Ld.new(tc2.outputs['Object'], wv.inputs['Vector'])
    bp2 = nd.new('ShaderNodeBump'); bp2.inputs['Strength'].default_value = 0.15
    Ld.new(wv.outputs['Fac'], bp2.inputs['Height']); Ld.new(bp2.outputs[0], dmb.inputs['Normal'])
    dx, dy = B(*dial)
    disc(dx, dy, dial_r * 1.06, T - 1, T + 0.3, rub_m, name='Recess')
    disc(dx, dy, dial_r, T, T + 3.2, dial_m, bevel=0.9, name='Dial')
    pad_m, _ = principled('Pad', (0.05, 0.05, 0.055), 0.45, spec=0.4)
    disc(dx, dy, dial_r * 0.8, T + 3.2, T + 3.6, pad_m, bevel=0.3, name='PadFace')
    disc(dx, dy, dial_r * 0.4, T + 3.0, T + 4.8, pad_m, bevel=1.0, name='Set')
    # Arrows and SET on the pad: small raised marks.
    mark_m, _ = principled('Mark', (0.85, 0.85, 0.85), 0.5)
    for k in range(4):
        a = k * math.pi / 2; c = (dx + math.cos(a) * dial_r * 0.62, dy + math.sin(a) * dial_r * 0.62); sz = dial_r * 0.1
        tri = [(c[0] + math.cos(a) * sz, c[1] + math.sin(a) * sz), (c[0] + math.cos(a + 2.2) * sz, c[1] + math.sin(a + 2.2) * sz),
               (c[0] + math.cos(a - 2.2) * sz, c[1] + math.sin(a - 2.2) * sz)]
        prism(tri, T + 3.6, T + 3.7, mark_m, name='Arrow')
    bpy.ops.object.text_add(location=(dx, dy, T + 4.85)); tx = bpy.context.object
    tx.data.body = 'SET'; tx.data.align_x = 'CENTER'; tx.data.align_y = 'CENTER'; tx.data.size = dial_r * 0.26
    tx.data.materials.append(mark_m)
    # Buttons.
    btn_m, _ = principled('Btn', (0.06, 0.06, 0.065), 0.35, spec=0.5)
    for t, x, y in buttons:
        bx, by = B(x, y)
        disc(bx, by, btn_r * 1.15, T - 1, T + 0.2, rub_m, name='Well')
        disc(bx, by, btn_r, T, T + 2.6, btn_m, bevel=btn_r * 0.35, name='Btn')
    # Access lamp.
    led_m = bpy.data.materials.new('LED'); led_m.use_nodes = True
    em = led_m.node_tree.nodes.new('ShaderNodeEmission'); em.inputs['Color'].default_value = (1, 0.15, 0.08, 1)
    em.inputs['Strength'].default_value = 6
    led_m.node_tree.links.new(em.outputs[0], led_m.node_tree.nodes['Material Output'].inputs['Surface'])
    lx2, ly2 = B(*lamp)
    disc(lx2, ly2, 1.4 * u, T, T + 0.6, led_m, name='LED')
    full = render(os.path.abspath(f'tmp/{name}.png'))
    # Under: everything, with the screen cut out. Over: the glass's reflections.
    P = pad * PX
    x0, y0 = int(round(P + lcd[0] * PX)), int(round(P + lcd[1] * PX))
    x1, y1 = int(round(P + (lcd[0] + lcd[2]) * PX)), int(round(P + (lcd[1] + lcd[3]) * PX))
    under = full.copy(); under[y0:y1, x0:x1, 3] = 0
    over = np.zeros_like(full)
    from PIL import ImageFilter
    lum = full[y0:y1, x0:x1, :3].mean(-1)
    lum = np.asarray(Image.fromarray((np.clip(lum, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(10))) / 255.0
    over[y0:y1, x0:x1, :3] = 1; over[y0:y1, x0:x1, 3] = np.clip(lum * 0.9, 0, 0.22)
    # A soft shade along the top and left inside edges of the bezel.
    hh, ww = y1 - y0, x1 - x0
    yy = np.arange(hh)[:, None]; xx = np.arange(ww)[None, :]
    sh = np.clip(1 - yy / (hh * 0.05), 0, 1) * 0.35 + np.clip(1 - xx / (ww * 0.03), 0, 1) * 0.2
    a = over[y0:y1, x0:x1, 3]; rgb = over[y0:y1, x0:x1, :3]
    tot = np.clip(a + sh, 0, 1)
    over[y0:y1, x0:x1, :3] = (rgb * a[..., None] / np.maximum(tot, 1e-4)[..., None])
    over[y0:y1, x0:x1, 3] = tot
    save_rgba(f'out/{name}-under.png', under); save_rgba(f'out/{name}-over.png', over)
    print('LAYOUT', name, 'body', bw, bh, 'pad', pad, 'lcd', [round(v / bw, 5) if i % 2 == 0 else round(v / bh, 5) for i, v in enumerate(lcd)])

if __name__ == '__main__':
    which = sys.argv[1:] or ['wide', 'square']
    if 'wide' in which: camera_render('camera-wide', 340.0, 151.0, True)
    if 'square' in which: camera_render('camera-square', 340.0, 340.0, False)
