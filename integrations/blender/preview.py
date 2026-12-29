"""Render a TextureForge material on a local mesh or a built-in study shape."""
import argparse
import math
from pathlib import Path
import sys
import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from textureforge_blender.materials import apply_material


def aim(obj, point):
    obj.rotation_euler = (Vector(point) - obj.location).to_track_quat('-Z', 'Y').to_euler()


def grid(name, nx, ny, position):
    verts = [position(i / nx, j / ny) for j in range(ny + 1) for i in range(nx + 1)]
    faces = []
    for j in range(ny):
        for i in range(nx):
            a = j * (nx + 1) + i
            faces.append((a, a + 1, a + nx + 2, a + nx + 1))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    uv = mesh.uv_layers.new(name='UVMap')
    for poly in mesh.polygons:
        poly.use_smooth = True
        for loop in poly.loop_indices:
            vertex = mesh.loops[loop].vertex_index
            uv.data[loop].uv = ((vertex % (nx + 1)) / nx, (vertex // (nx + 1)) / ny)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def bevel(obj, width):
    mod = obj.modifiers.new('Soft edges', 'BEVEL')
    mod.width = width
    mod.segments = 4
    obj.modifiers.new('Corner normals', 'WEIGHTED_NORMAL')


def shape(kind):
    if kind == 'sphere':
        bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=64, radius=1)
        obj = bpy.context.object
    elif kind == 'cube':
        bpy.ops.mesh.primitive_cube_add(size=1.65)
        obj = bpy.context.object
        bevel(obj, .12)
    elif kind == 'cylinder':
        bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=.84, depth=1.6)
        obj = bpy.context.object
        bevel(obj, .09)
    elif kind == 'plane':
        bpy.ops.mesh.primitive_plane_add(size=2.8)
        return [bpy.context.object]
    elif kind == 'cloth':
        obj = grid('Cloth study', 100, 100,
                   lambda u, v: ((u-.5)*2.5, (v-.5)*2.5,
                                 .19*math.sin(5*math.pi*u + .8*math.sin(3*math.pi*v))
                                 + .08*math.cos(3*math.pi*v)))
        mod = obj.modifiers.new('Hem thickness', 'SOLIDIFY')
        mod.thickness = .018
    elif kind == 'armor':
        obj = grid('Curved armor study', 80, 48,
                   lambda u, v: (1.1*(u*2-1)*(0.82+.18*math.sin(math.pi*v)),
                                 -.55*math.cos((u-.5)*math.pi)*math.sin(math.pi*(.10+.8*v)),
                                 (v-.5)*1.8))
        solid = obj.modifiers.new('Plate thickness', 'SOLIDIFY')
        solid.thickness = .055
        edge = obj.modifiers.new('Rounded rim', 'BEVEL')
        edge.width = .035
        edge.segments = 3
    else:
        raise ValueError(f'Unknown study shape: {kind}')
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return [obj]


def import_mesh(path):
    path = Path(path).expanduser().resolve()
    if not path.is_file() or path.suffix.lower() not in ('.glb', '.obj'):
        raise ValueError('Mesh must be a built-in shape or a local GLB/OBJ file')
    before = set(bpy.data.objects)
    if path.suffix.lower() == '.glb':
        bpy.ops.import_scene.gltf(filepath=str(path))
    else:
        bpy.ops.wm.obj_import(filepath=str(path))
    imported = set(bpy.data.objects) - before
    meshes = [obj for obj in imported if obj.type == 'MESH'
              and obj.visible_get() and not obj.hide_render
              and any(not collection.hide_render for collection in obj.users_collection)]
    if not meshes:
        raise ValueError('The file contains no mesh objects')
    bpy.context.view_layer.update()
    points = [obj.matrix_world @ Vector(corner) for obj in meshes for corner in obj.bound_box]
    low = Vector(tuple(min(p[i] for p in points) for i in range(3)))
    high = Vector(tuple(max(p[i] for p in points) for i in range(3)))
    extent = max(high - low)
    if extent < 1e-8:
        raise ValueError('The mesh has zero size')
    center = (low + high) * .5
    scale = 2.0 / extent
    transform = Matrix.Scale(scale, 4) @ Matrix.Translation(-center)
    # Transform only root objects to keep imported hierarchies intact.
    for obj in imported:
        if obj.parent not in imported:
            obj.matrix_world = transform @ obj.matrix_world
    return meshes


def area(name, location, color, power, size, target):
    obj = bpy.data.objects.new(name, bpy.data.lights.new(name, 'AREA'))
    bpy.context.collection.objects.link(obj)
    obj.location = location
    obj.data.energy = power
    obj.data.color = color
    obj.data.shape = 'DISK'
    obj.data.size = size
    aim(obj, target)


def studio(light):
    scene = bpy.context.scene
    world = scene.world or bpy.data.worlds.new('TextureForge world')
    scene.world = world
    world.use_nodes = True
    background = world.node_tree.nodes.get('Background')
    palettes = {
        'studio': ((.19,.22,.28), .32, [((-3,-4,4),(1,.87,.74),460,4),
                    ((3,-2,2),(.67,.79,1),250,3),((1,3,3),(.72,.83,1),360,3)]),
        'day': ((.32,.42,.55), .45, [((-3,-2,5),(1,.94,.82),650,3),
                    ((2,2,4),(.73,.85,1),180,4)]),
        'sunset': ((.28,.19,.16), .30, [((-4,-3,2),(1,.54,.28),540,3),
                    ((2,-1,3),(.60,.69,1),220,3),((1,3,2),(1,.65,.39),240,2)]),
        'night': ((.08,.12,.22), .30, [((-3,-3,3),(.49,.67,1),380,3),
                    ((2,2,2),(.45,.83,1),280,2),((2,-2,1),(1,.57,.40),90,2)]),
        'rim': ((.10,.12,.16), .22, [((0,-4,3),(.86,.91,1),200,3),
                    ((-3,2,2),(.45,.75,1),480,2),((3,2,2),(1,.62,.36),300,2)]),
        'game': ((.18,.21,.25), .36, [((-3,-4,5),(1,.88,.71),520,3.5),
                    ((2,1,4),(.62,.75,1),260,3)]),
    }
    color, strength, lights = palettes[light]
    background.inputs[0].default_value = (*color, 1)
    background.inputs[1].default_value = strength
    for i, (loc, color, power, size) in enumerate(lights):
        area('TF light ' + str(i), loc, color, power, size, (0, 0, 0))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--material', required=True, type=Path)
    parser.add_argument('--mesh', default='sphere', help='sphere, plane, cube, cylinder, cloth, armor, or local GLB/OBJ')
    parser.add_argument('--light', choices=('studio','day','sunset','night','rim','game'), default='studio')
    parser.add_argument('--out', required=True, type=Path)
    parser.add_argument('--tiles', type=float, default=1)
    parser.add_argument('--size', type=int, default=768)
    parser.add_argument('--samples', type=int, default=24)
    args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
    out = args.out.expanduser().resolve()
    if out.exists() or out.suffix.lower() != '.png':
        raise ValueError('Output must be a new PNG file')
    if args.tiles <= 0 or args.size < 32 or args.samples < 1:
        raise ValueError('Tiles, size and samples must be positive')
    if args.tiles != 1 and args.mesh != 'plane':
        raise ValueError('--tiles is supported for plane only')
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    builtins = ('sphere','plane','cube','cylinder','cloth','armor')
    meshes = shape(args.mesh) if args.mesh in builtins else import_mesh(args.mesh)
    for obj in meshes:
        if not obj.data.uv_layers:
            raise ValueError(f'Mesh {obj.name} has no UV map')
        apply_material(obj, args.material, uv_scale=(args.tiles, args.tiles))
    studio(args.light)
    scene = bpy.context.scene
    bpy.ops.object.camera_add(location=(3.1,-4.3,3.5) if args.mesh == 'plane' else (2.5,-4.8,2.4))
    cam = bpy.context.object
    aim(cam, (0,0,0))
    cam.data.type = 'ORTHO'
    cam.data.ortho_scale = 4.1 if args.mesh == 'plane' else 3.15
    if args.mesh not in builtins:
        # Fit imported geometry to the camera in its projected view.
        bpy.context.view_layer.update()
        rotation = cam.rotation_euler.to_quaternion()
        inverse = rotation.inverted()
        graph = bpy.context.evaluated_depsgraph_get()
        evaluated = [obj.evaluated_get(graph) for obj in meshes]
        projected = [inverse @ (obj.matrix_world @ Vector(corner) - cam.location)
                     for obj in evaluated for corner in obj.bound_box]
        left, right = min(p.x for p in projected), max(p.x for p in projected)
        bottom, top = min(p.y for p in projected), max(p.y for p in projected)
        cam.location += rotation @ Vector(((left + right) * .5, (bottom + top) * .5, 0))
        cam.data.ortho_scale = max(right - left, top - bottom) * 1.16
    scene.camera = cam
    scene.render.engine = 'CYCLES'
    scene.cycles.device = 'CPU'
    scene.cycles.samples = args.samples
    scene.cycles.use_denoising = True
    scene.render.resolution_x = args.size
    scene.render.resolution_y = args.size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = 'PNG'
    scene.view_settings.view_transform = 'AgX'
    out.parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(out)
    bpy.ops.render.render(write_still=True)
    print(f'TextureForge preview: {out}', flush=True)


if __name__ == '__main__':
    main()
