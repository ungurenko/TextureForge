"""Build the offline Material Library swatches from real TextureForge exports.

blender --background --factory-startup --python-exit-code 1 --python integrations/blender/library.py -- MAPS OUTPUT
"""
import argparse
import json
import math
from pathlib import Path
import sys
import bpy

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from preview import aim, grid
from textureforge_blender.materials import build_material, clean_images


def softbox(name, xyz, size, height, power, color):
    data = bpy.data.lights.new(name, 'AREA')
    lamp = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(lamp)
    data.energy, data.color = power, color
    data.shape, data.size, data.size_y = 'RECTANGLE', size, height
    lamp.location = xyz
    aim(lamp, (0, 0, 0))


def setup(size, samples, metal):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    if metal:
        prefs = bpy.context.preferences.addons['cycles'].preferences
        prefs.compute_device_type = 'METAL'
        prefs.refresh_devices()
        for device in prefs.devices:
            device.use = device.type == 'METAL'
        if not any(d.use for d in prefs.devices):
            raise RuntimeError("Blender Cycles found no Metal device")
        scene.cycles.device = 'GPU'
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.cycles.transparent_max_bounces = 6
    scene.cycles.seed = 113
    scene.render.resolution_x = scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = 'JPEG'
    scene.render.image_settings.quality = 94
    scene.view_settings.view_transform = 'AgX'
    scene.view_settings.look = 'AgX - Medium High Contrast'
    scene.world = bpy.data.worlds.new("Neutral room")
    scene.world.color = (.145, .158, .177)
    bpy.ops.object.camera_add(location=(0, -6.5, 1.15))
    scene.camera = camera = bpy.context.object
    aim(camera, (0, 0, -.02))
    camera.data.type = 'ORTHO'
    camera.data.ortho_scale = 2.44
    softbox("Window", (-3.8,-3.5,4.4), 3.25, 5.2, 485, (1,.94,.85))
    softbox("Cool edge", (3.15,.85,1.8), 1.25, 4.4, 225, (.71,.86,1))
    softbox("Overhead", (-.6,2.7,4.7), 4.1, 1.45, 340, (1,.95,.9))
    softbox("Fill", (3.6,-4.6,-.45), 5.8, 5.3, 125, (.79,.87,1))
    bpy.ops.mesh.primitive_plane_add(size=128, location=(0,0,-1.005))
    ground = bpy.context.object
    mat = bpy.data.materials.new("Graphite stage")
    mat.use_nodes = True
    shader = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    shader.inputs['Base Color'].default_value = (.063,.075,.09,1)
    shader.inputs['Roughness'].default_value = .92
    shader.inputs['Specular IOR Level'].default_value = .07
    ground.data.materials.append(mat)
    return scene


def complexion_sample():
    """A closed-eye relief, UV landmarks aligned to portrait.blood's default mask."""
    def face(u, v):
        # Unwrap the front of a rounded oval. Keep the nose and the inner
        # canthi in the middle of the map and leave enough space for the ears.
        y = 2 * v - 1
        theta = 2.85 * (u - .5)
        jaw = .734 + .124 * math.tanh(2.70 * (y + .22))
        radius = math.sqrt(max(.0001, 1 - .99993 * y * y))
        x = jaw * radius * math.sin(theta)
        x *= 1 - .105 * math.exp(-((y - .26) / .31)**2) + .022 * math.exp(-((y + .11) / .24)**2)
        z = y
        d = .67 * radius * math.cos(theta) - .069 * math.exp(-((y - .03) / .43)**2)
        a = abs(x)
        def mound(at, level, width, height):
            return math.exp(-((a - at) / width)**2 - ((z - level) / height)**2)

        # Brow, orbital rim, relaxed eyelids and malar pads.
        d += .065 * mound(.30, .30 - .9 * (a - .31)**2, .238, .098)
        d += .04 * mound(.02, .285, .13, .15)
        d -= .093 * mound(.285, .14, .216, .128)
        d += .081 * mound(.308, .118, .151, .095)
        d -= .035 * mound(.311, .082 + 1.28 * (a - .286)**2 + .029 * a, .146, .013)
        d -= .013 * mound(.325, .190 - 1.05 * (a - .32)**2, .162, .017)
        d += .066 * mound(.427, -.071, .246, .17)
        d += .034 * mound(.274, -.128, .18, .19)
        # Bridge, tip and wings of the nose.
        d += .174 * mound(0, .051, .10, .236)
        d += .191 * mound(0, -.09, .092, .081)
        d += .073 * mound(.117, -.126, .065, .061)
        d -= .043 * mound(.086, -.155, .041, .023)
        d -= .02 * mound(.17, -.127, .021, .055)
        # Philtrum, lips and chin.
        d += .112 * mound(0, -.334, .284, .207)
        d += .014 * mound(.033, -.249, .026, .089)
        d += .052 * mound(0, -.339 + .019 * math.exp(-((a-.055)/.032)**2), .162, .042)
        d += .062 * mound(0, -.414, .142, .047)
        d -= .032 * mound(0, -.378 + .012 * math.cos(23 * a) + .75 * a*a, .205, .014)
        d -= .022 * mound(.209, -.355, .023, .033)
        d += .153 * mound(0, -.628, .235, .173)
        # Bring the chin up towards the lower lip without pinching the neck.
        z += .2 * math.pow(max(0., -y), 3) - .086
        return x * .945, .09-d, z*1.092
    obj = grid("Complexion relief", 180, 216, face)
    obj.rotation_euler = (-.128, -.059, .46)
    return obj, (1., 1.)


def lip_sample():
    def contour(u,v):
        x = 2*u - 1
        falloff = max(.0001,1-x*x)**.75
        line = .026*math.cos(x*7) + .032*x*x
        upper = .213 + .103*math.exp(-((abs(x)-.242)/.21)**2)
        depth = (.264*math.sin(math.pi*v)**.57 - .08*math.exp(-((v-.51)/.056)**2))
        return x, .32*x*x-depth*falloff, line + (v-.5)*2*(upper if v>.5 else .326)*falloff
    return grid("Vermilion relief",156,80,contour), (1.,1.)


def sample(recipe):
    kind = recipe['generator']
    if kind == 'skin':
        return lip_sample() if recipe['pattern'] == 'lips' else complexion_sample()
    if kind == 'eye':
        bpy.ops.mesh.primitive_uv_sphere_add(segments=144, ring_count=96)
        ball = bpy.context.object
        for face in ball.data.polygons:
            face.use_smooth = True
            for index in face.loop_indices:
                p = ball.data.vertices[ball.data.loops[index].vertex_index].co
                ball.data.uv_layers.active.data[index].uv = (.5+.465*p.x, .5+.465*p.z)
        ball.rotation_euler.x = -.175
        return ball, (1.,1.)
    if kind in ('fabric', 'textile', 'embroidery', 'lace'):
        def fold(u,v):
            # A broad free fold under a smaller diagonal return, with a slight curl at the hem.
            q = math.tau*(u + .15*v -.11*v*v)
            y = .215*math.sin(1.49*q + 1.66*v) + .062*math.sin(3.0*q - 1.25*v)
            return (2.04*(u-.5), y+.35*(v-.5), 1.96*(v-.5)+.055*math.sin(q+.8)*v)
        obj = grid('Draped sample',128,80,fold)
        return obj, (1.,1.)
    if kind in ('hair', 'masonry', 'wood', 'bark', 'feather', 'leaf', 'mail'):
        def panel(u,v):
            x = 2*u-1
            return (x, .35*x*x+.28*(v-.5), 2*v-1)
        return grid("Curved sample",96,24,panel),(1.,1.)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=144, ring_count=96)
    ball = bpy.context.object
    for face in ball.data.polygons:
        face.use_smooth = True
    return ball, (2.,1.)


def render(scene, folder, path):
    recipe = json.loads((folder/'recipe.json').read_text())
    obj, scale = sample(recipe)
    backdrop = None
    if recipe['generator'] == 'hair':
        # Read fine transparent strands and dark lashes on a lighter neutral card.
        bpy.ops.mesh.primitive_plane_add(size=10, location=(0, .86, .4), rotation=(1.396, 0, 0))
        backdrop = bpy.context.object
        bpy.data.objects['Plane'].hide_render = True
        backdrop.data.materials.append(bpy.data.materials['Graphite stage'])
        stage = next(n for n in backdrop.active_material.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
        tone = stage.inputs['Base Color']
        previous = tuple(tone.default_value)
        tone.default_value = (.40, .445, .49, 1.)
    mat = build_material(folder, uv_scale=scale)
    obj.data.materials.append(mat)
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    mesh = obj.data
    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.meshes.remove(mesh)
    if backdrop is not None:
        bpy.data.objects['Plane'].hide_render = False
        tone.default_value = previous
        backing_mesh = backdrop.data
        bpy.data.objects.remove(backdrop, do_unlink=True)
        bpy.data.meshes.remove(backing_mesh)
    bpy.data.materials.remove(mat)
    clean_images()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('maps', type=Path)
    parser.add_argument('out', type=Path)
    parser.add_argument('--size', type=int, default=416)
    parser.add_argument('--samples', type=int, default=28)
    parser.add_argument('--metal', action='store_true')
    parser.add_argument('--only', nargs='*')
    args = parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    scene = setup(args.size,args.samples,args.metal)
    args.out.mkdir(exist_ok=True,parents=True)
    for folder in sorted(args.maps.iterdir()):
        if not (folder/'recipe.json').is_file() or (args.only and folder.name not in args.only):
            continue
        path = args.out.resolve()/(folder.name+'.jpg')
        if path.exists():
            raise ValueError(f'Output already exists: {path}')
        render(scene,folder,path)
        print('Library',path.name,flush=True)


if __name__ == '__main__':
    main()
