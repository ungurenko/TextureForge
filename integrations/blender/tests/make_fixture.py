"""Create an original torus study for the background CLI checks."""
from pathlib import Path
import sys
import bpy
from mathutils import Vector

path = Path(sys.argv[sys.argv.index('--') + 1]).resolve()
if path.exists() or path.suffix != '.blend':
    raise ValueError('Choose a new .blend output')
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
bpy.ops.mesh.primitive_torus_add(major_radius=1, minor_radius=.38,
                               major_segments=96, minor_segments=48)
obj = bpy.context.object
obj.name = 'Mask torus'
for poly in obj.data.polygons:
    poly.use_smooth = True
bpy.ops.object.camera_add(location=(2.8, -4.5, 3.2))
camera = bpy.context.object
camera.rotation_euler = (-camera.location).to_track_quat('-Z', 'Y').to_euler()
camera.data.type = 'ORTHO'
camera.data.ortho_scale = 3.4
bpy.context.scene.camera = camera
bpy.ops.object.light_add(type='AREA', location=(-2, -3, 4))
light = bpy.context.object
light.rotation_euler = (-light.location).to_track_quat('-Z', 'Y').to_euler()
light.data.energy = 500
light.data.shape = 'DISK'
light.data.size = 3
path.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=str(path))
