"""TextureForge map import and non-destructive Blender material assignment."""
import array
import hashlib
import json
from pathlib import Path
import bpy

MAPS = {
    'basecolor': True, 'normal': False, 'roughness': False, 'metallic': False,
    'height': False, 'ao': False, 'emission': True, 'opacity': False,
    'subsurface': False, 'thickness': False, 'anisotropy': False, 'flow': False,
}
TAG = 'textureforge_generated'
STATE = 'textureforge_slots'


def read_recipe(directory):
    directory = Path(directory).expanduser().resolve()
    recipe = json.loads((directory / 'recipe.json').read_text())
    if recipe.get('version') != 1 or not isinstance(recipe.get('name'), str):
        raise ValueError('Expected a TextureForge version 1 recipe with a name')
    for key in ('roughness', 'metallic', 'depth', 'glow'):
        value = recipe.get(key)
        if not isinstance(value, (int, float)) or not 0 <= value <= 1:
            raise ValueError(f'Invalid recipe value: {key}')
    return directory, recipe


def load_map(path, color):
    # Load a fresh data-block on every application so an updated file never
    # changes a material that is still in use elsewhere.
    image = bpy.data.images.load(str(path.resolve()), check_existing=False)
    image.colorspace_settings.name = 'sRGB' if color else 'Non-Color'
    image[TAG] = True
    return image


def clean_images():
    for image in list(bpy.data.images):
        if image.get(TAG) and image.users == 0:
            bpy.data.images.remove(image)


def build_material(directory, *, normal_strength=1.0, displacement=0.0, use_ao=True,
                   uv_scale=(1.0, 1.0), uv_offset=(0.0, 0.0), extension='REPEAT',
                   vertex_color='', vertex_mix=.35):
    directory, recipe = read_recipe(directory)
    paths = {key: directory / (key + '.png') for key in MAPS}
    required = ('basecolor', 'normal', 'roughness', 'metallic', 'height')
    missing = [key for key in required if not paths[key].is_file()]
    if missing:
        raise ValueError('Missing maps: ' + ', '.join(missing))
    if extension not in ('REPEAT', 'EXTEND', 'CLIP', 'MIRROR'):
        raise ValueError('Invalid image extension')
    if normal_strength < 0 or displacement < 0:
        raise ValueError('Strength and displacement must be nonnegative')
    # Load before creating a material so an invalid file cannot leave an
    # incomplete material assigned to an object.
    images = {key: load_map(path, MAPS[key]) for key, path in paths.items() if path.is_file()}
    mat = bpy.data.materials.new('TF · ' + recipe['name'])
    mat[TAG] = True
    mat['textureforge_recipe'] = str(directory / 'recipe.json')
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    nodes.clear()
    out = nodes.new('ShaderNodeOutputMaterial')
    out.location = (850, 100)
    shader = nodes.new('ShaderNodeBsdfPrincipled')
    shader.location = (530, 100)
    links.new(shader.outputs['BSDF'], out.inputs['Surface'])
    coords = nodes.new('ShaderNodeTexCoord')
    coords.location = (-1050, 100)
    mapping = nodes.new('ShaderNodeMapping')
    mapping.location = (-1050, -180)
    mapping.vector_type = 'POINT'
    mapping.inputs['Scale'].default_value = (*uv_scale, 1)
    mapping.inputs['Location'].default_value = (*uv_offset, 0)
    links.new(coords.outputs['UV'], mapping.inputs['Vector'])
    tex = {}
    for i, (key, image) in enumerate(images.items()):
        node = nodes.new('ShaderNodeTexImage')
        node.image = image
        node.extension = extension
        node.label = key
        node.location = (-800, 360 - i * 270)
        links.new(mapping.outputs['Vector'], node.inputs['Vector'])
        tex[key] = node
    if use_ao and 'ao' in tex:
        multiply = nodes.new('ShaderNodeMixRGB')
        multiply.blend_type = 'MULTIPLY'
        multiply.inputs[0].default_value = 1.0
        multiply.location = (-120, 470)
        links.new(tex['basecolor'].outputs['Color'], multiply.inputs[1])
        links.new(tex['ao'].outputs['Color'], multiply.inputs[2])
        color = multiply.outputs[0]
    else:
        color = tex['basecolor'].outputs['Color']
    if vertex_color:
        attr = nodes.new('ShaderNodeVertexColor')
        attr.layer_name = vertex_color
        attr.location = (-400, 680)
        mix = nodes.new('ShaderNodeMixRGB')
        mix.blend_type = 'MIX'
        mix.inputs[0].default_value = vertex_mix
        mix.location = (100, 520)
        links.new(color, mix.inputs[1])
        links.new(attr.outputs['Color'], mix.inputs[2])
        color = mix.outputs[0]
    links.new(color, shader.inputs['Base Color'])
    for key, socket in (('roughness', 'Roughness'), ('metallic', 'Metallic'), ('opacity', 'Alpha')):
        if key in tex:
            links.new(tex[key].outputs['Color'], shader.inputs[socket])
    normal = nodes.new('ShaderNodeNormalMap')
    normal.location = (-90, -100)
    normal.space = 'TANGENT'  # TextureForge exports OpenGL (+Y) normals.
    normal.inputs['Strength'].default_value = normal_strength
    links.new(tex['normal'].outputs['Color'], normal.inputs['Color'])
    links.new(normal.outputs['Normal'], shader.inputs['Normal'])
    if 'emission' in tex:
        links.new(tex['emission'].outputs['Color'], shader.inputs['Emission Color'])
        shader.inputs['Emission Strength'].default_value = 1.0  # Glow is already baked into emission.png
    if 'subsurface' in tex:
        links.new(tex['subsurface'].outputs['Color'], shader.inputs['Subsurface Weight'])
        shader.inputs['Subsurface Scale'].default_value = 0.006
    if 'thickness' in tex:
        # A thickness map controls the scattering distance in scene units.
        scale = nodes.new('ShaderNodeMath')
        scale.operation = 'MULTIPLY'
        scale.inputs[1].default_value = 0.006
        scale.location = (-80, -460)
        links.new(tex['thickness'].outputs['Color'], scale.inputs[0])
        links.new(scale.outputs[0], shader.inputs['Subsurface Scale'])
    if 'anisotropy' in tex:
        links.new(tex['anisotropy'].outputs['Color'], shader.inputs['Anisotropic'])
    if 'flow' in tex and 'anisotropy' in tex:
        # RG encodes a unit direction in the UV tangent frame. The Principled
        # input takes rotations in turns, not radians or greyscale intensity.
        tangent = nodes.new('ShaderNodeTangent')
        tangent.direction_type = 'UV_MAP'
        tangent.location = (315, -965)
        links.new(tangent.outputs['Tangent'], shader.inputs['Tangent'])
        split = nodes.new('ShaderNodeSeparateXYZ')
        split.location = (-565, -965)
        links.new(tex['flow'].outputs['Color'], split.inputs[0])
        angle = nodes.new('ShaderNodeMath')
        angle.operation = 'ARCTAN2'
        angle.location = (-140, -965)
        for i, channel in enumerate(('Y', 'X')):
            signed = nodes.new('ShaderNodeMath')
            signed.operation = 'SUBTRACT'
            signed.inputs[1].default_value = .5
            signed.location = (-355, -940 - 160*i)
            links.new(split.outputs[channel], signed.inputs[0])
            links.new(signed.outputs[0], angle.inputs[i])
        turns = nodes.new('ShaderNodeMath')
        turns.operation = 'MULTIPLY'
        turns.inputs[1].default_value = 1 / 6.283185307179586
        turns.location = (67, -965)
        links.new(angle.outputs[0], turns.inputs[0])
        links.new(turns.outputs[0], shader.inputs['Anisotropic Rotation'])
    # Height is always available as a bump detail. Physical displacement is
    # opt-in because it depends on object scale and render tessellation.
    if displacement > 0:
        mat.displacement_method = 'BOTH'
        disp = nodes.new('ShaderNodeDisplacement')
        disp.location = (530, -450)
        disp.inputs['Scale'].default_value = displacement
        disp.inputs['Midlevel'].default_value = 0.5
        links.new(tex['height'].outputs['Color'], disp.inputs['Height'])
        links.new(disp.outputs[0], out.inputs['Displacement'])
    else:
        bump = nodes.new('ShaderNodeBump')
        bump.location = (200, -160)
        bump.inputs['Strength'].default_value = 0.18 * recipe['depth']
        bump.inputs['Distance'].default_value = 0.002
        links.new(tex['height'].outputs['Color'], bump.inputs['Height'])
        links.new(normal.outputs['Normal'], bump.inputs['Normal'])
        links.new(bump.outputs['Normal'], shader.inputs['Normal'])
    return mat


def _state(obj):
    try:
        return json.loads(obj.get(STATE, '{}'))
    except (ValueError, TypeError):
        raise ValueError(f'Invalid TextureForge state on {obj.name}')


def _mesh_signature(mesh):
    def values(collection, prop, kind, count):
        data = array.array(kind, [0]) * count
        collection.foreach_get(prop, data)
        return data.tobytes()

    digest = hashlib.sha256()
    digest.update(f'{len(mesh.vertices)}:{len(mesh.edges)}:{len(mesh.polygons)}:{len(mesh.loops)}'.encode())
    digest.update(values(mesh.vertices, 'co', 'f', len(mesh.vertices) * 3))
    digest.update(values(mesh.loops, 'vertex_index', 'i', len(mesh.loops)))
    digest.update(values(mesh.polygons, 'loop_start', 'i', len(mesh.polygons)))
    digest.update(values(mesh.polygons, 'loop_total', 'i', len(mesh.polygons)))
    for layer in mesh.uv_layers:
        digest.update(layer.name.encode())
        digest.update(values(layer.data, 'uv', 'f', len(mesh.loops) * 2))
    digest.update(str(len(mesh.shape_keys.key_blocks) if mesh.shape_keys else 0).encode())
    return digest.hexdigest()


def apply_material(obj, directory, slots=None, **options):
    if obj.type != 'MESH':
        raise ValueError('Select a mesh object')
    empty = not obj.material_slots
    count = max(1, len(obj.material_slots))
    indices = list(range(count)) if slots is None else list(dict.fromkeys(slots))
    if not indices:
        raise ValueError('Select at least one material slot')
    if any(not isinstance(i, int) or i < 0 or i >= count for i in indices):
        raise ValueError('Invalid material slot index')
    state = _state(obj)
    for i in indices:
        if str(i) in state and not (obj.material_slots[i].material and obj.material_slots[i].material.get(TAG)):
            raise ValueError(f'Slot {i} was edited after TextureForge assignment; restore or remove its state first')
    fresh = build_material(directory, **options)
    if empty:
        if obj.data.users > 1:
            # Adding a slot to shared mesh data would change every linked object.
            obj['textureforge_original_mesh'] = obj.data
            obj['textureforge_original_signature'] = _mesh_signature(obj.data)
            obj.data = obj.data.copy()
        obj.data.materials.append(None)
        obj['textureforge_empty_slot'] = True
    materials = [fresh] + [fresh.copy() for _ in indices[1:]]
    for i, mat in zip(indices, materials):
        slot = obj.material_slots[i]
        key = str(i)
        current = slot.material
        if key in state:
            original = current.get('textureforge_original')
        else:
            state[key] = {'link': slot.link}
            original = current
        if original is not None:
            mat['textureforge_original'] = original
        slot.link = 'OBJECT'
        slot.material = mat
        if current and current.get(TAG) and current.users == 0:
            bpy.data.materials.remove(current)
    obj[STATE] = json.dumps(state)
    clean_images()
    return materials


def restore_material(obj, slots=None):
    if obj.type != 'MESH':
        raise ValueError('Select a mesh object')
    state = _state(obj)
    indices = list(map(int, state)) if slots is None else list(slots)
    for i in indices:
        key = str(i)
        if key not in state or i >= len(obj.material_slots):
            continue
        slot = obj.material_slots[i]
        generated = slot.material
        if not generated or not generated.get(TAG):
            state.pop(key)  # Keep the intervening manual edit.
            continue
        original = generated.get('textureforge_original')
        link = state.pop(key)['link']
        slot.link = link
        if link == 'OBJECT':
            slot.material = original
        if generated.users == 0:
            bpy.data.materials.remove(generated)
    if state:
        obj[STATE] = json.dumps(state)
    elif STATE in obj:
        del obj[STATE]

    clean_images()
    if not state and obj.get('textureforge_empty_slot'):
        if (len(obj.material_slots) == 1 and obj.material_slots[0].material is None
                and obj.data.users == 1):
            with bpy.context.temp_override(object=obj, active_object=obj):
                bpy.ops.object.material_slot_remove()
        original_mesh = obj.get('textureforge_original_mesh')
        signature = obj.get('textureforge_original_signature')
        if (original_mesh is not None and original_mesh != obj.data
                and signature == _mesh_signature(obj.data)):
            current = obj.data
            obj.data = original_mesh
            if current.users == 0:
                bpy.data.meshes.remove(current)
        for key in ('textureforge_original_mesh', 'textureforge_original_signature'):
            if key in obj:
                del obj[key]
        del obj['textureforge_empty_slot']
