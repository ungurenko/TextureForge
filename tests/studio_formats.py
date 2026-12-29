"""Blender-side fixtures for tests/studio.py --formats. Only export the generated shield."""
import sys
from pathlib import Path

import bpy


def export(folder):
    meshes = [item for item in bpy.context.scene.objects if item.type == "MESH" and not item.hide_render]
    assert len(meshes) == 6 and sum(len(obj.data.polygons) for obj in meshes) == 7296
    bpy.ops.object.select_all(action="DESELECT")
    for obj in meshes:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    for extension, mode in (("glb", "GLB"), ("gltf", "GLTF_SEPARATE")):
        result = bpy.ops.export_scene.gltf(
            filepath=str(folder / f"sun.{extension}"), export_format=mode, use_selection=True,
            export_materials="PLACEHOLDER", export_animations=False)
        assert "FINISHED" in result
    result = bpy.ops.export_scene.fbx(
        filepath=str(folder / "sun.fbx"), use_selection=True, bake_anim=False, path_mode="STRIP")
    assert "FINISHED" in result
    result = bpy.ops.wm.obj_export(
        filepath=str(folder / "sun.obj"), export_selected_objects=True, export_materials=True, export_uv=True)
    assert "FINISHED" in result


if __name__ == "__main__":
    export(Path(sys.argv[sys.argv.index("--") + 1]))
