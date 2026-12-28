"""Run with blender -b [input.blend] -P background.py -- COMMAND [options]."""
import argparse
from pathlib import Path
import sys
import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from textureforge_blender.materials import apply_material, restore_material
from textureforge_blender.masks import MASKS, bake_masks


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest='command', required=True)
    apply = commands.add_parser('apply')
    apply.add_argument('--object', required=True)
    apply.add_argument('--material', required=True)
    apply.add_argument('--slots', type=int, nargs='+')
    apply.add_argument('--normal', type=float, default=1)
    apply.add_argument('--displacement', type=float, default=0)
    apply.add_argument('--no-ao', action='store_true')
    apply.add_argument('--uv-scale', type=float, nargs=2, default=(1, 1))
    apply.add_argument('--uv-offset', type=float, nargs=2, default=(0, 0))
    apply.add_argument('--extension', choices=('REPEAT','EXTEND','CLIP','MIRROR'), default='REPEAT')
    apply.add_argument('--vertex-color', default='')
    apply.add_argument('--vertex-mix', type=float, default=.35)
    apply.add_argument('--pack', action='store_true', help='Pack imported maps into the new blend')
    restore = commands.add_parser('restore')
    restore.add_argument('--object', required=True)
    restore.add_argument('--slots', type=int, nargs='+')
    for cmd in (apply, restore):
        cmd.add_argument('--save', required=True, help='New blend file')
    masks = commands.add_parser('masks')
    masks.add_argument('--object', required=True)
    masks.add_argument('--out', required=True)
    masks.add_argument('--size', type=int, default=512)
    masks.add_argument('--distance', type=float, default=.02)
    masks.add_argument('--kinds', choices=MASKS, nargs='+', default=MASKS)
    render = commands.add_parser('render')
    render.add_argument('--out', required=True, help='New PNG file, uses scene camera')
    render.add_argument('--samples', type=int, default=32)
    render.add_argument('--width', type=int, default=1024)
    render.add_argument('--height', type=int, default=768)
    args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
    if args.command in ('apply', 'restore'):
        target = Path(args.save).expanduser().resolve()
        if target.exists() or target.suffix.lower() != '.blend':
            raise ValueError('Save must be a new .blend file')
        obj = bpy.data.objects[args.object]
        if args.command == 'apply':
            apply_material(obj, args.material, args.slots, normal_strength=args.normal,
                           displacement=args.displacement, use_ao=not args.no_ao,
                           uv_scale=args.uv_scale, uv_offset=args.uv_offset, extension=args.extension,
                           vertex_color=args.vertex_color, vertex_mix=args.vertex_mix)
            if args.pack:
                for image in bpy.data.images:
                    if image.get('textureforge_generated') and image.users:
                        image.pack()
        else:
            restore_material(obj, args.slots)
        target.parent.mkdir(parents=True, exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=str(target))
    elif args.command == 'masks':
        paths = bake_masks(bpy.data.objects[args.object], args.out, args.kinds,
                           args.size, args.distance)
        print('Baked:', *paths, sep='\n')
    else:
        target = Path(args.out).expanduser().resolve()
        if target.exists() or target.suffix.lower() != '.png':
            raise ValueError('Render output must be a new .png file')
        scene = bpy.context.scene
        if not scene.camera:
            raise ValueError('The scene needs a camera')
        if min(args.samples, args.width, args.height) <= 0:
            raise ValueError('Render dimensions and samples must be positive')
        target.parent.mkdir(parents=True, exist_ok=True)
        scene.render.engine = 'CYCLES'
        scene.cycles.samples = args.samples
        scene.cycles.use_denoising = True
        scene.render.resolution_x = args.width
        scene.render.resolution_y = args.height
        scene.render.resolution_percentage = 100
        scene.render.image_settings.file_format = 'PNG'
        scene.render.filepath = str(target)
        bpy.ops.render.render(write_still=True)


if __name__ == '__main__':
    main()
