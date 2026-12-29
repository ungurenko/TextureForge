"""Headless, deterministic inspection of every exported variant under one rig."""
from pathlib import Path
import argparse
import sys
import bpy
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from preview import aim, studio
from textureforge_blender.kits import import_kit, entries


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--kit", required=True, type=Path)
    parser.add_argument("--light", choices=("studio", "day", "sunset", "night", "rim", "game"), default="studio")
    parser.add_argument("--save", action="store_true")
    parser.add_argument("--samples", type=int, default=12)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    root = args.kit.resolve(strict=True)
    out = root / "renders"
    out.mkdir(exist_ok=False)
    for variant in entries(root):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        objects = import_kit(root, variant)
        bpy.context.view_layer.update()
        points = [Vector(v) for obj in objects for v in obj.bound_box]
        lo = Vector([min(p[k] for p in points) for k in range(3)])
        hi = Vector([max(p[k] for p in points) for k in range(3)])
        centre = (hi + lo) / 2
        scale = 2.15 / max(.0001, max(hi-lo))
        for obj in objects:
            obj.scale *= scale
            obj.location = -centre * scale
        studio(args.light)
        scene = bpy.context.scene
        bpy.ops.object.camera_add(location=(1.03,-5.5,.7))
        cam = bpy.context.object
        aim(cam, (0,0,0))
        scene.camera = cam
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = 2.7
        scene.render.engine = "CYCLES"
        scene.cycles.device = "CPU"
        scene.cycles.seed = 1904
        scene.cycles.samples = args.samples
        scene.cycles.use_denoising = True
        scene.render.resolution_x = scene.render.resolution_y = 768
        scene.render.resolution_percentage = 100
        scene.render.image_settings.file_format = "PNG"
        scene.view_settings.view_transform = "AgX"
        scene.render.filepath = str(out / (variant + ".png"))
        if args.save:
            bpy.ops.file.pack_all()
            bpy.ops.wm.save_as_mainfile(filepath=str(out / (variant + ".blend")))
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
