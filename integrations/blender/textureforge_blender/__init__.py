"""TextureForge Blender integration. Install this directory as a ZIP add-on."""
bl_info = {
    'name': 'TextureForge',
    'author': 'TextureForge',
    'version': (1, 1, 0),
    'blender': (5, 3, 0),
    'location': 'View3D > Sidebar > TextureForge',
    'description': 'Import Material Studio kits, apply PBR maps and bake geometry masks',
    'category': 'Material',
}

import bpy
from bpy.props import BoolProperty, FloatProperty, IntProperty, StringProperty, FloatVectorProperty, EnumProperty
from .materials import apply_material, restore_material
from .masks import bake_masks
from .kits import import_kit


def slots_from_text(text):
    if not text.strip():
        return None
    return [int(part.strip()) for part in text.split(',')]


class TFSettings(bpy.types.PropertyGroup):
    kit: StringProperty(name='Kit folder', subtype='DIR_PATH')
    variant: StringProperty(name='Variant', description='Leave empty to load the first exported form')
    directory: StringProperty(name='Material folder', subtype='DIR_PATH')
    slots: StringProperty(name='Slot indices', description='Comma-separated indices. Empty selects all slots')
    normal: FloatProperty(name='Normal strength', default=1.0, min=0, max=5)
    displacement: FloatProperty(name='Displacement', default=0, min=0, max=1,
                                description='Scene units. Zero uses bump instead')
    ao: BoolProperty(name='Multiply AO', default=True)
    uv_scale: FloatVectorProperty(name='UV scale', size=2, default=(1, 1))
    uv_offset: FloatVectorProperty(name='UV offset', size=2, default=(0, 0))
    vertex_color: StringProperty(name='Vertex color', description='Optional color attribute name')
    vertex_mix: FloatProperty(name='Vertex mix', default=.35, min=0, max=1)
    extension: EnumProperty(name='Image extension', items=[
        ('REPEAT', 'Repeat', 'Tile the image'), ('EXTEND', 'Extend', 'Extend edge pixels'),
        ('CLIP', 'Clip', 'Transparent outside the image'), ('MIRROR', 'Mirror', 'Mirror the tiles')])
    mask_directory: StringProperty(name='Mask folder', subtype='DIR_PATH')
    mask_size: IntProperty(name='Mask size', default=512, min=32, max=8192)
    distance: FloatProperty(name='Mask distance', default=.02, min=.00001, max=1000,
                            description='AO distance and bevel radius in scene units')


class TFApply(bpy.types.Operator):
    bl_idname = 'textureforge.apply'
    bl_label = 'Apply to selected meshes'
    bl_options = {'REGISTER', 'UNDO'}

    def execute(self, context):
        s = context.scene.textureforge
        objects = [o for o in context.selected_objects if o.type == 'MESH']
        if not objects:
            self.report({'ERROR'}, 'Select at least one mesh')
            return {'CANCELLED'}
        try:
            indices = slots_from_text(s.slots)
            for obj in objects:
                apply_material(obj, bpy.path.abspath(s.directory), indices,
                               normal_strength=s.normal, displacement=s.displacement, use_ao=s.ao,
                               uv_scale=tuple(s.uv_scale), uv_offset=tuple(s.uv_offset), extension=s.extension,
                               vertex_color=s.vertex_color, vertex_mix=s.vertex_mix)
        except (ValueError, OSError, RuntimeError) as exc:
            self.report({'ERROR'}, str(exc))
            return {'CANCELLED'}
        return {'FINISHED'}


class TFRestore(bpy.types.Operator):
    bl_idname = 'textureforge.restore'
    bl_label = 'Restore original materials'
    bl_options = {'REGISTER', 'UNDO'}

    def execute(self, context):
        try:
            indices = slots_from_text(context.scene.textureforge.slots)
            for obj in context.selected_objects:
                if obj.type == 'MESH':
                    restore_material(obj, indices)
        except (ValueError, RuntimeError) as exc:
            self.report({'ERROR'}, str(exc))
            return {'CANCELLED'}
        return {'FINISHED'}


class TFBake(bpy.types.Operator):
    bl_idname = 'textureforge.bake_masks'
    bl_label = 'Bake masks for active mesh'

    def execute(self, context):
        s = context.scene.textureforge
        if not context.object or not s.mask_directory:
            self.report({'ERROR'}, 'Choose an active mesh and an output folder')
            return {'CANCELLED'}
        try:
            bake_masks(context.object, bpy.path.abspath(s.mask_directory),
                       size=s.mask_size, distance=s.distance)
        except (ValueError, OSError, RuntimeError) as exc:
            self.report({'ERROR'}, str(exc))
            return {'CANCELLED'}
        return {'FINISHED'}


class TFImportKit(bpy.types.Operator):
    bl_idname = 'textureforge.import_kit'
    bl_label = 'Import Material Studio kit'
    bl_options = {'REGISTER', 'UNDO'}

    def execute(self, context):
        s = context.scene.textureforge
        try:
            objects = import_kit(bpy.path.abspath(s.kit), s.variant.strip() or None)
        except (ValueError, KeyError, OSError, RuntimeError) as exc:
            self.report({'ERROR'}, str(exc))
            return {'CANCELLED'}
        self.report({'INFO'}, f'Imported {len(objects)} surfaces in a new collection')
        return {'FINISHED'}


class TFPanel(bpy.types.Panel):
    bl_label = 'TextureForge'
    bl_idname = 'VIEW3D_PT_textureforge'
    bl_space_type = 'VIEW_3D'
    bl_region_type = 'UI'
    bl_category = 'TextureForge'

    def draw(self, context):
        s = context.scene.textureforge
        layout = self.layout
        for prop in ('directory', 'slots', 'normal', 'displacement', 'ao', 'uv_scale', 'uv_offset', 'extension', 'vertex_color', 'vertex_mix'):
            layout.prop(s, prop)
        layout.operator('textureforge.apply')
        layout.operator('textureforge.restore')
        layout.separator()
        for prop in ('mask_directory', 'mask_size', 'distance'):
            layout.prop(s, prop)
        layout.operator('textureforge.bake_masks')
        layout.separator()
        layout.prop(s, 'kit')
        layout.prop(s, 'variant')
        layout.operator('textureforge.import_kit')


CLASSES = (TFSettings, TFApply, TFRestore, TFBake, TFImportKit, TFPanel)


def register():
    for cls in CLASSES:
        bpy.utils.register_class(cls)
    bpy.types.Scene.textureforge = bpy.props.PointerProperty(type=TFSettings)


def unregister():
    del bpy.types.Scene.textureforge
    for cls in reversed(CLASSES):
        bpy.utils.unregister_class(cls)
