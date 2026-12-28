"""Bake geometry masks on a temporary mesh and restore the Blender context."""
import colorsys
from pathlib import Path
import bpy

MASKS = ('occlusion', 'height', 'up', 'material_id', 'curvature')


def _mask_shader(kind, index, distance):
    mat = bpy.data.materials.new('TF bake temporary')
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    link = mat.node_tree.links.new
    nodes.clear()
    out = nodes.new('ShaderNodeOutputMaterial')
    emission = nodes.new('ShaderNodeEmission')
    link(emission.outputs[0], out.inputs['Surface'])
    if kind == 'material_id':
        rgb = colorsys.hsv_to_rgb((index * 0.61803398875) % 1, .72, .85)
        emission.inputs['Color'].default_value = (*rgb, 1)
    elif kind == 'occlusion':
        ao = nodes.new('ShaderNodeAmbientOcclusion')
        ao.inputs['Distance'].default_value = distance
        ao.samples = 32
        link(ao.outputs['AO'], emission.inputs['Color'])
    elif kind == 'height':
        coord = nodes.new('ShaderNodeTexCoord')
        sep = nodes.new('ShaderNodeSeparateXYZ')
        link(coord.outputs['Generated'], sep.inputs[0])
        link(sep.outputs['Z'], emission.inputs['Color'])
    elif kind == 'up':
        geo = nodes.new('ShaderNodeNewGeometry')
        sep = nodes.new('ShaderNodeSeparateXYZ')
        link(geo.outputs['Normal'], sep.inputs[0])
        scale = nodes.new('ShaderNodeMath')
        scale.operation = 'MULTIPLY_ADD'
        scale.inputs[1].default_value = .5
        scale.inputs[2].default_value = .5
        link(sep.outputs['Z'], scale.inputs[0])
        link(scale.outputs[0], emission.inputs['Color'])
    elif kind == 'curvature':
        # Normal change over a small bevel radius highlights edges.
        geo = nodes.new('ShaderNodeNewGeometry')
        bevel = nodes.new('ShaderNodeBevel')
        bevel.samples = 8
        bevel.inputs['Radius'].default_value = distance
        diff = nodes.new('ShaderNodeVectorMath')
        diff.operation = 'DISTANCE'
        link(geo.outputs['Normal'], diff.inputs[0])
        link(bevel.outputs['Normal'], diff.inputs[1])
        gain = nodes.new('ShaderNodeMath')
        gain.operation = 'MULTIPLY'
        gain.use_clamp = True
        gain.inputs[1].default_value = 4
        link(diff.outputs['Value'], gain.inputs[0])
        link(gain.outputs[0], emission.inputs['Color'])
    return mat


def bake_masks(obj, directory, kinds=MASKS, size=512, distance=.02, margin=8):
    if obj.type != 'MESH' or not obj.data.uv_layers:
        raise ValueError('A mesh with an active UV map is required')
    if bpy.context.mode != 'OBJECT':
        raise ValueError('Switch to Object Mode before baking')
    if not kinds or any(k not in MASKS for k in kinds):
        raise ValueError('Unknown mask type')
    if not 32 <= size <= 8192 or distance <= 0 or margin < 0:
        raise ValueError('Invalid bake size, distance or margin')
    directory = Path(directory).expanduser().resolve()
    directory.mkdir(parents=True, exist_ok=True)
    for kind in kinds:
        if (directory / (kind + '.png')).exists():
            raise ValueError(f'Output already exists: {kind}.png')
    scene = bpy.context.scene
    engine = scene.render.engine
    selected = list(bpy.context.selected_objects)
    active = bpy.context.view_layer.objects.active
    visibility = [(o, o.hide_render) for o in scene.objects]
    samples = scene.cycles.samples
    duplicate = None
    mesh = None
    temporary_materials = []
    images = []
    try:
        # The source mesh, slots and visibility are restored even on failure.
        mesh = obj.data.copy()
        duplicate = obj.copy()
        duplicate.name = 'TF bake temporary'
        duplicate.data = mesh
        duplicate.parent = None
        duplicate.matrix_world = obj.matrix_world.copy()
        scene.collection.objects.link(duplicate)
        duplicate.hide_render = False
        duplicate.hide_viewport = False
        duplicate.hide_set(False)
        for o, _ in visibility:
            o.hide_render = True
        for o in bpy.context.selected_objects:
            o.select_set(False)
        duplicate.select_set(True)
        bpy.context.view_layer.objects.active = duplicate
        scene.render.engine = 'CYCLES'
        scene.cycles.samples = 16
        slot_count = max(1, len(mesh.materials))
        face_indices = [p.material_index for p in mesh.polygons]
        mesh.materials.clear()
        for kind in dict.fromkeys(kinds):
            image = bpy.data.images.new('TF ' + kind, width=size, height=size, alpha=False, float_buffer=True)
            image.colorspace_settings.name = 'Non-Color'
            images.append(image)
            mesh.materials.clear()
            for index in range(slot_count):
                mat = _mask_shader(kind, index, distance)
                temporary_materials.append(mat)
                mesh.materials.append(mat)
                duplicate.material_slots[index].link = 'DATA'
                target = mat.node_tree.nodes.new('ShaderNodeTexImage')
                target.image = image
                mat.node_tree.nodes.active = target
            for polygon, index in zip(mesh.polygons, face_indices):
                polygon.material_index = index
            bpy.ops.object.bake(type='EMIT', margin=margin, use_clear=True)
            image.filepath_raw = str(directory / (kind + '.png'))
            image.file_format = 'PNG'
            image.save()
        return [str(directory / (k + '.png')) for k in dict.fromkeys(kinds)]
    finally:
        if duplicate:
            bpy.data.objects.remove(duplicate, do_unlink=True)
        if mesh and mesh.users == 0:
            bpy.data.meshes.remove(mesh)
        for mat in temporary_materials:
            if mat.users == 0:
                bpy.data.materials.remove(mat)
        for image in images:
            if image.users == 0:
                bpy.data.images.remove(image)
        for o, hidden in visibility:
            o.hide_render = hidden
        for o in bpy.context.selected_objects:
            o.select_set(False)
        for o in selected:
            o.select_set(True)
        bpy.context.view_layer.objects.active = active
        scene.cycles.samples = samples
        scene.render.engine = engine
