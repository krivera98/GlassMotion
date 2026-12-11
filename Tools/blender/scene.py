"""Shared Blender scene helpers: 1 Blender unit = 1 point; the image is rendered at 2 px/pt."""
import bpy, math, numpy as np, os
from PIL import Image

PX = 2

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = 'CYCLES'
    s.cycles.device = 'CPU'
    s.cycles.samples = int(os.environ.get('SAMPLES', '96'))
    s.cycles.use_denoising = True
    s.render.film_transparent = True
    s.view_settings.view_transform = 'Standard'
    s.view_settings.look = 'None'
    s.render.image_settings.file_format = 'PNG'
    s.render.image_settings.color_mode = 'RGBA'
    s.render.image_settings.color_depth = '8'
    s.cycles.max_bounces = 6
    return s

def world(strength=0.35, color=(1, 1, 1)):
    w = bpy.data.worlds.new('W'); bpy.context.scene.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes['Background']
    bg.inputs['Color'].default_value = (*color, 1); bg.inputs['Strength'].default_value = strength
    return w

def camera(width, height, pad, tilt=0.0, target=(0, 0, 0)):
    """Orthographic, looking straight down at a box `width` x `height` points plus `pad`."""
    s = bpy.context.scene
    cam = bpy.data.cameras.new('C'); cam.type = 'ORTHO'
    W, H = width + 2 * pad, height + 2 * pad
    cam.ortho_scale = max(W, H)
    o = bpy.data.objects.new('C', cam); s.collection.objects.link(o); s.camera = o
    o.location = (target[0], target[1] - math.sin(tilt) * 2000, 2000 * math.cos(tilt))
    o.rotation_euler = (tilt, 0, 0)
    cam.clip_end = 5000
    s.render.resolution_x = round(W * PX); s.render.resolution_y = round(H * PX)
    s.render.resolution_percentage = 100
    return o

def area(size, location, energy, target=(0, 0, 0), shape='DISK', size_y=None):
    l = bpy.data.lights.new('A', 'AREA'); l.shape = shape; l.size = size
    if size_y: l.size_y = size_y
    l.energy = energy
    o = bpy.data.objects.new('A', l); bpy.context.scene.collection.objects.link(o)
    o.location = location
    d = np.array(target) - np.array(location)
    o.rotation_euler = (0, 0, 0)
    import mathutils
    o.rotation_euler = mathutils.Vector(d).to_track_quat('-Z', 'Y').to_euler()
    return o

def floor(catcher=True, size=5000):
    bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, -0.01))
    f = bpy.context.object; f.is_shadow_catcher = catcher
    return f

def grid(width, height, nx, ny):
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=nx, y_subdivisions=ny, size=1, calc_uvs=True)
    o = bpy.context.object; o.scale = (width, height, 1)
    bpy.ops.object.transform_apply(scale=True)
    return o

def deform(o, fn):
    for v in o.data.vertices:
        v.co.z = fn(v.co.x, v.co.y)
    o.data.update()
    bpy.ops.object.shade_smooth()

def image_node(nodes, path, non_color=True):
    t = nodes.new('ShaderNodeTexImage')
    t.image = bpy.data.images.load(path)
    if non_color: t.image.colorspace_settings.name = 'Non-Color'
    t.interpolation = 'Cubic'
    return t

def render(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return np.asarray(Image.open(path)).astype(np.float32) / 255.0
