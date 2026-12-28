"""Verify installed TextureForge opacity through a transparent Cycles render."""
import argparse
import json
from pathlib import Path
import sys
import bpy
import numpy as np

parser = argparse.ArgumentParser()
parser.add_argument('--material', type=Path, required=True, help='A material with opacity variation')
parser.add_argument('--out', type=Path, required=True, help='New output directory')
args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
out = args.out.resolve()
if out.exists():
    raise ValueError('Choose a new output directory')
out.mkdir(parents=True)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
bpy.ops.mesh.primitive_plane_add(size=2)
scene = bpy.context.scene
scene.textureforge.directory = str(args.material.resolve())
assert bpy.ops.textureforge.apply() == {'FINISHED'}
bpy.ops.object.camera_add(location=(0,0,4))
camera = bpy.context.object
camera.rotation_euler = (0,0,0)
camera.data.type = 'ORTHO'
camera.data.ortho_scale = 3
scene.camera = camera
scene.render.engine = 'CYCLES'
scene.cycles.samples = 64
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = 256
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGBA'
scene.render.filepath = str(out / 'alpha.png')
bpy.ops.render.render(write_still=True)
image = bpy.data.images.load(str(out / 'alpha.png'), check_existing=False)
pixels = np.array(image.pixels[:]).reshape((256,256,4))
alpha = pixels[44:212,44:212,3]
opacity = bpy.data.images.load(str((args.material / 'opacity.png').resolve()), check_existing=False)
opacity.colorspace_settings.name = 'Non-Color'
expected = np.array(opacity.pixels[:]).reshape((-1,4))[:,0]
result = {'render_alpha_mean': float(alpha.mean()), 'map_alpha_mean': float(expected.mean()),
          'render_alpha_min': float(alpha.min()), 'render_alpha_max': float(alpha.max())}
assert abs(result['render_alpha_mean'] - result['map_alpha_mean']) < .06, result
(out / 'result.json').write_text(json.dumps(result, indent=2))
print('ALPHA CHECK PASSED', result)
