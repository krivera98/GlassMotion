"""Render a sheet of paper (ticket, card, photo) lying on a table, and turn it into one
overlay image: the shadow around it, and the light and shade across it (black for shade,
white for shine), to lay over the sheet as the app draws it."""
import bpy, math, numpy as np
from PIL import Image, ImageFilter
from scene import *

def material(mask_path, gloss_path=None, paper_rough=0.85, gloss_rough=0.12, bump=0.6, fiber_scale=1.0,
             recess_path=None):
    m = bpy.data.materials.new('P'); m.use_nodes = True
    nt = m.node_tree; n = nt.nodes; L = nt.links
    out = n['Material Output']; bsdf = n['Principled BSDF']
    bsdf.inputs['Base Color'].default_value = (0.8, 0.8, 0.8, 1)
    bsdf.inputs['Specular IOR Level'].default_value = 0.0
    mask = image_node(n, mask_path)
    mix = n.new('ShaderNodeMixShader'); tr = n.new('ShaderNodeBsdfTransparent')
    L.new(mask.outputs['Color'], mix.inputs['Fac'])
    L.new(tr.outputs[0], mix.inputs[1]); L.new(bsdf.outputs[0], mix.inputs[2])
    L.new(mix.outputs[0], out.inputs['Surface'])
    # Paper fibers: fine noise, stretched a little.
    tc = n.new('ShaderNodeTexCoord'); mp = n.new('ShaderNodeMapping')
    mp.inputs['Scale'].default_value = (1.6 * fiber_scale, 1.0 * fiber_scale, 1)
    L.new(tc.outputs['Object'], mp.inputs['Vector'])
    nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 0.9; nz.inputs['Detail'].default_value = 12
    nz.inputs['Roughness'].default_value = 0.7
    L.new(mp.outputs[0], nz.inputs['Vector'])
    nz2 = n.new('ShaderNodeTexNoise'); nz2.inputs['Scale'].default_value = 0.08; nz2.inputs['Detail'].default_value = 4
    L.new(mp.outputs[0], nz2.inputs['Vector'])
    add = n.new('ShaderNodeMath'); add.operation = 'ADD'
    L.new(nz.outputs['Fac'], add.inputs[0]); 
    m2 = n.new('ShaderNodeMath'); m2.operation = 'MULTIPLY'; m2.inputs[1].default_value = 0.6
    L.new(nz2.outputs['Fac'], m2.inputs[0]); L.new(m2.outputs[0], add.inputs[1])
    height = add.outputs[0]
    if recess_path:
        rc = image_node(n, recess_path)
        sub = n.new('ShaderNodeMath'); sub.operation = 'SUBTRACT'
        mul = n.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; mul.inputs[1].default_value = 6.0
        L.new(rc.outputs['Color'], mul.inputs[0])
        L.new(height, sub.inputs[0]); L.new(mul.outputs[0], sub.inputs[1]); height = sub.outputs[0]
    bp = n.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = bump; bp.inputs['Distance'].default_value = 0.3
    L.new(height, bp.inputs['Height']); L.new(bp.outputs[0], bsdf.inputs['Normal'])
    if gloss_path:
        gl = image_node(n, gloss_path)
        mr = n.new('ShaderNodeMapRange')
        mr.inputs['To Min'].default_value = paper_rough; mr.inputs['To Max'].default_value = gloss_rough
        L.new(gl.outputs['Color'], mr.inputs['Value']); L.new(mr.outputs[0], bsdf.inputs['Roughness'])
    else:
        bsdf.inputs['Roughness'].default_value = paper_rough
    return m, bsdf

def build(width, height, pad, mask_path, z, gloss_path=None, recess_path=None, nx=240, ny=None, **mat):
    s = reset(); world(0.3)
    camera(width, height, pad)
    floor()
    ny = ny or max(8, int(nx * height / width))
    o = grid(width, height, nx, ny)
    deform(o, z)
    m, bsdf = material(mask_path, gloss_path, recess_path=recess_path, **mat)
    o.data.materials.append(m)
    # Main light: a big soft window up and to the left.
    S = max(width, height)
    key = area(S * 0.9, (-1.1 * S, 1.0 * S, 0.85 * S), 2.6e6 * (S / 364) ** 2)
    return s, o, bsdf, key

def overlay(light, spec, cover, shadow_strength=1.0, ref_pct=80, shine=1.0, shade=1.0):
    """light: RGBA render of white paper, no specular. spec: render with only reflections.
    cover: 0..1 how much of each pixel is paper."""
    L = light[..., :3].mean(-1); A = light[..., 3]
    paper = cover > 0.5
    ref = np.percentile(L[paper], ref_pct)
    rel = L / max(ref, 1e-4)
    dark = np.clip(1 - rel, 0, 1) * shade
    bright = np.clip(rel - 1, 0, 1) * 0.6 * shine
    S = np.clip(spec[..., :3].mean(-1) * shine + bright, 0, 1)
    a_in = np.clip(dark + S, 0, 1)
    rgb_in = np.where(a_in > 1e-4, S / np.maximum(a_in, 1e-4), 0)
    # Outside the paper the render's alpha is the shadow on the table.
    a_out = np.clip(A * shadow_strength, 0, 1)
    a = cover * a_in + (1 - cover) * a_out
    rgb = np.where(a > 1e-4, cover * a_in * rgb_in / np.maximum(a, 1e-4), 0)
    out = np.dstack([rgb, rgb, rgb, a])
    return Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8), 'RGBA')

def render_sheet(name, width, height, pad, mask_img, z, gloss_img=None, recess_img=None, outdir='out',
                 spec_strength=1.0, **kw):
    """mask_img etc: PIL 'L' images covering exactly the sheet (any resolution)."""
    import os
    os.makedirs('tmp', exist_ok=True)
    mp = os.path.abspath(f'tmp/{name}-mask.png'); mask_img.save(mp)
    gp = None
    if gloss_img is not None:
        gp = os.path.abspath(f'tmp/{name}-gloss.png'); gloss_img.save(gp)
    rp = None
    if recess_img is not None:
        rp = os.path.abspath(f'tmp/{name}-recess.png'); recess_img.save(rp)
    ov = {k: kw.pop(k) for k in list(kw) if k in ('shadow_strength', 'ref_pct', 'shine', 'shade')}
    s, o, bsdf, key = build(width, height, pad, mp, z, gp, rp, **kw)
    light = render(os.path.abspath(f'tmp/{name}-light.png'))
    # Reflections only: black paper, glossy where the gloss mask says, lit by the window and
    # a soft strip overhead.
    bsdf.inputs['Base Color'].default_value = (0, 0, 0, 1)
    bsdf.inputs['Specular IOR Level'].default_value = 0.5 * spec_strength
    S = max(width, height)
    strip = area(S * 0.25, (-0.25 * S, 0.3 * S, 1.4 * S), 1.2e6 * (S / 364) ** 2,
                 target=(-0.25 * S, 0.3 * S, 0), shape='RECTANGLE', size_y=S * 1.6)
    strip.rotation_euler = (0, 0, math.radians(-35))
    floor_obj = [x for x in bpy.data.objects if x.name.startswith('Plane')][0]
    floor_obj.hide_render = True
    spec = render(os.path.abspath(f'tmp/{name}-spec.png'))
    # Coverage at render resolution.
    W = light.shape[1]; H = light.shape[0]; P = round(pad * PX)
    cov = np.zeros((H, W), np.float32)
    m = mask_img.resize((W - 2 * P, H - 2 * P), Image.LANCZOS)
    cov[P:H - P, P:W - P] = np.asarray(m).astype(np.float32) / 255
    img = overlay(light, spec, cov, **ov)
    img.save(f'{outdir}/{name}.png', optimize=True)
    return img
