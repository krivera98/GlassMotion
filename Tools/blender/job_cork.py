import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
from scene import *
from job_sprites import principled, save_rgba, key_light
s = reset(); world(0.2); s.render.film_transparent = False
W, H = 400, 400
camera(W, H, 0)
o = grid(W + 40, H + 40, 4, 4)
key_light(364)
m, b = principled('Cork', (0.6, 0.42, 0.25), 0.8, spec=0.2)
n = m.node_tree.nodes; L = m.node_tree.links
tc = n.new('ShaderNodeTexCoord')
v1 = n.new('ShaderNodeTexVoronoi'); v1.inputs['Scale'].default_value = 0.7; v1.inputs['Randomness'].default_value = 1
L.new(tc.outputs['Object'], v1.inputs['Vector'])
v2 = n.new('ShaderNodeTexVoronoi'); v2.inputs['Scale'].default_value = 0.35
L.new(tc.outputs['Object'], v2.inputs['Vector'])
nz = n.new('ShaderNodeTexNoise'); nz.inputs['Scale'].default_value = 0.05; nz.inputs['Detail'].default_value = 6
L.new(tc.outputs['Object'], nz.inputs['Vector'])
ramp = n.new('ShaderNodeValToRGB')
e = ramp.color_ramp.elements
e[0].position = 0.0; e[0].color = (0.1, 0.05, 0.02, 1)
e[1].position = 1.0; e[1].color = (0.72, 0.52, 0.3, 1)
mid = e.new(0.55); mid.color = (0.42, 0.26, 0.12, 1)
mix = n.new('ShaderNodeMath'); mix.operation = 'MULTIPLY'
L.new(v1.outputs['Color'], mix.inputs[0]) if False else None
c = n.new('ShaderNodeMath'); c.operation = 'ADD'
m1 = n.new('ShaderNodeMath'); m1.operation = 'MULTIPLY'; m1.inputs[1].default_value = 1.0
L.new(v1.outputs['Distance'], m1.inputs[0]); L.new(m1.outputs[0], c.inputs[0])
m2 = n.new('ShaderNodeMath'); m2.operation = 'MULTIPLY'; m2.inputs[1].default_value = 0.5
L.new(nz.outputs['Fac'], m2.inputs[0]); L.new(m2.outputs[0], c.inputs[1])
L.new(c.outputs[0], ramp.inputs['Fac']); L.new(ramp.outputs['Color'], b.inputs['Base Color'])
h = n.new('ShaderNodeMath'); h.operation = 'ADD'
L.new(v1.outputs['Distance'], h.inputs[0]); L.new(v2.outputs['Distance'], h.inputs[1])
bp = n.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 0.9; bp.inputs['Distance'].default_value = 0.6
L.new(h.outputs[0], bp.inputs['Height']); L.new(bp.outputs[0], b.inputs['Normal'])
o.data.materials.append(m)
img = render(os.path.abspath('tmp/cork.png'))
from PIL import Image
Image.open('tmp/cork.png').convert('RGB').save('out/cork.jpg', quality=88)
