"""Integration checks. Run with Blender in background and --python-exit-code 1."""
from pathlib import Path
import json
import sys
import tempfile
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import textureforge_blender
from textureforge_blender.materials import apply_material, restore_material, TAG
from textureforge_blender.masks import bake_masks


def main():
    textureforge_blender.register()
    assert hasattr(bpy.types.Scene, 'textureforge')
    textureforge_blender.unregister()
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        recipe = dict(version=1, name='Fixture', roughness=.4, metallic=.2, depth=.5, glow=.2)
        (folder / 'recipe.json').write_text(json.dumps(recipe))
        for name in ('basecolor', 'normal', 'roughness', 'metallic', 'height', 'ao',
                     'emission', 'opacity', 'subsurface', 'thickness', 'anisotropy'):
            image = bpy.data.images.new(name, 32, 32, alpha=False)
            image.generated_color = (.5, .5, 1, 1) if name == 'normal' else (.3, .3, .3, 1)
            image.filepath_raw = str(folder / (name + '.png'))
            image.file_format = 'PNG'
            image.save()
            bpy.data.images.remove(image)
        bpy.ops.mesh.primitive_cube_add()
        obj = bpy.context.object
        original = bpy.data.materials.new('Original')
        other = bpy.data.materials.new('Other')
        obj.data.materials.append(original)
        obj.data.materials.append(other)
        obj.data.materials.append(None)
        shared = bpy.data.objects.new('Shared mesh', obj.data)
        bpy.context.collection.objects.link(shared)
        obj.material_slots[1].link = 'OBJECT'
        obj.material_slots[1].material = other
        mats = apply_material(obj, folder, [0, 1, 2])
        assert all(m.get(TAG) for m in mats)
        assert shared.material_slots[0].material == original
        assert mats[0]['textureforge_original'] == original
        assert mats[1]['textureforge_original'] == other
        assert 'textureforge_original' not in mats[2]
        shader = mats[0].node_tree.nodes.get('Principled BSDF')
        assert all(shader.inputs[s].is_linked for s in ('Base Color', 'Normal', 'Roughness', 'Metallic',
                   'Alpha', 'Subsurface Weight', 'Subsurface Scale', 'Anisotropic', 'Emission Color'))
        apply_material(obj, folder, [0, 1, 2], displacement=.01)
        assert any(n.bl_idname == 'ShaderNodeDisplacement' for n in obj.material_slots[0].material.node_tree.nodes)
        name = obj.name
        path = str(folder / 'roundtrip.blend')
        bpy.ops.wm.save_as_mainfile(filepath=path)
        bpy.ops.wm.open_mainfile(filepath=path)
        obj = bpy.data.objects[name]
        restore_material(obj)
        assert obj.material_slots[0].material.name == 'Original'
        assert obj.material_slots[1].material.name == 'Other'
        assert obj.material_slots[2].material is None
        assert obj.material_slots[0].link == 'DATA'
        assert obj.material_slots[1].link == 'OBJECT'
        obj.data.polygons[0].material_index = 1
        active = bpy.context.view_layer.objects.active
        old_engine = bpy.context.scene.render.engine
        files = bake_masks(obj, folder / 'masks', size=32, distance=.1)
        assert len(files) == 5 and all(Path(f).stat().st_size > 50 for f in files)
        mask = bpy.data.images.load(str(folder / 'masks/material_id.png'))
        mask.colorspace_settings.name = 'Non-Color'
        import numpy as np
        pixels = np.array(mask.pixels[:]).reshape((-1, 4))
        assert np.ptp(pixels[:, 0]) > .2, 'Expected distinct material IDs'
        bpy.data.images.remove(mask)
        assert bpy.context.view_layer.objects.active == active
        assert bpy.context.scene.render.engine == old_engine
        try:
            bake_masks(obj, folder / 'masks', size=32)
            raise AssertionError('Expected existing output to be rejected')
        except ValueError:
            pass
        bpy.ops.mesh.primitive_cube_add()
        blank = bpy.context.object
        assert not blank.material_slots
        apply_material(blank, folder)
        restore_material(blank)
        assert not blank.material_slots
        linked_mesh = bpy.data.meshes.new('Shared empty slots')
        linked_mesh.from_pydata([(0, 0, 0), (1, 0, 0), (0, 1, 0)], [], [(0, 1, 2)])
        linked_mesh.update()
        first = bpy.data.objects.new('First linked', linked_mesh)
        second = bpy.data.objects.new('Second linked', linked_mesh)
        bpy.context.collection.objects.link(first)
        bpy.context.collection.objects.link(second)
        apply_material(first, folder)
        assert len(first.material_slots) == 1 and len(second.material_slots) == 0
        restore_material(first)
        assert len(first.material_slots) == 0 and len(second.material_slots) == 0
        assert first.data == second.data
        apply_material(first, folder)
        first.data.vertices[0].co.x += 0.25
        restore_material(first)
        assert len(first.material_slots) == 0 and len(second.material_slots) == 0
        assert abs(first.data.vertices[0].co.x - 0.25) < 1e-5 and first.data != second.data
        assert Path(bake_masks(blank, folder / 'blank-masks', kinds=('height',), size=32)[0]).is_file()
        try:
            apply_material(obj, folder, [99])
            raise AssertionError('Expected invalid slot to be rejected')
        except ValueError:
            pass
    print('TEXTUREFORGE BLENDER CHECKS PASSED', flush=True)


main()
