"""Run in Blender with -- <directory containing the five exported studio cards>."""
import sys
from pathlib import Path
import bpy

root = Path(sys.argv[sys.argv.index("--")+1])
for kind in ("locks","wisps","lashes","brows","fur"):
    for file, count in (("card.obj",32), ("card_lod1.obj",8), ("card_lod2.obj",2)):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        assert bpy.ops.wm.obj_import(filepath=str(root/kind/file)) == {"FINISHED"}
        mesh = bpy.context.selected_objects[0].data
        assert len(mesh.polygons) == count and mesh.uv_layers.active
        assert min(f.area for f in mesh.polygons) > 0
        assert min(f.normal.dot(mesh.polygons[0].normal) for f in mesh.polygons) > .999
        assert len(mesh.materials) == 1
        images = {Path(node.image.filepath).name for node in mesh.materials[0].node_tree.nodes
                  if node.type == "TEX_IMAGE" and node.image and node.image.size[0] > 0}
        assert {"basecolor.png","opacity.png"}.issubset(images), images
print("PASS 15 Hair Studio cards with UV, geometry, material and opacity")
