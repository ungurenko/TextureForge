"""Read the indexed Studio exchange mesh. No OBJ sidecar or script is loaded."""
from pathlib import Path
import json
import math
import re
import struct
import bpy
from .materials import build_material


def valid(value):
    return isinstance(value, str) and re.fullmatch(r"[a-zA-Z0-9_-]{1,64}", value)


def entries(directory):
    root = Path(directory).resolve(strict=True)
    kit = json.loads((root / "kit.json").read_text())
    if kit.get("version") != 1 or kit.get("draft") or not 1 <= len(kit.get("entries", [])) <= 2048:
        raise ValueError("Expected a complete Material Studio export")
    variants = {}
    for entry in kit["entries"]:
        part, variant, path = (entry[key] for key in ("part", "variant", "directory"))
        if not valid(part) or not valid(variant) or path not in (part, f"{variant}/{part}"):
            raise ValueError("Invalid Studio surface")
        folder = (root / path).resolve(strict=True)
        slots = variants.setdefault(variant, {})
        if not folder.is_relative_to(root) or part in slots:
            raise ValueError("Untrusted or duplicate material directory")
        slots[part] = folder
    return variants


def read_parts(file):
    with open(file, "rb") as stream:
        def count(limit):
            value, = struct.unpack("<I", stream.read(4))
            if not 0 < value <= limit:
                raise ValueError("Invalid Studio data size")
            return value

        if stream.read(4) != b"TF04":
            raise ValueError("Missing Material Studio mesh")
        vertices_left = indices_left = 6000000
        seen = set()
        for _ in range(count(128)):
            part = stream.read(count(64)).decode("ascii")
            if not valid(part) or part in seen:
                raise ValueError("Invalid mesh ID")
            seen.add(part)
            n, m = count(vertices_left), count(indices_left)
            vertices_left -= n
            indices_left -= m
            points, normals, uv = [], [], []
            for x, y, z, nx, ny, nz, u, v in struct.iter_unpack("<8f", stream.read(32*n)):
                if not all(map(math.isfinite, (x, y, z, nx, ny, nz, u, v))) or not (0 <= u <= 1 and 0 <= v <= 1):
                    raise ValueError("Invalid Studio vertex")
                points.append((x, -z, y))
                normals.append((nx, -nz, ny))
                uv.append((u, v))
            faces = list(struct.iter_unpack("<3I", stream.read(4*m)))
            if len(points) != n or len(faces)*3 != m or any(max(tri) >= n for tri in faces):
                raise ValueError("Invalid Studio triangle stream")
            yield part, points, normals, uv, faces
        if stream.read(1):
            raise ValueError("Unexpected trailing mesh data")


def import_kit(directory, variant=None):
    """Build new objects in a collection. Leave existing artwork and slots intact."""
    directory = Path(directory).resolve(strict=True)
    variants = entries(directory)
    variant = variant or next(iter(variants))
    if variant not in variants:
        raise ValueError("Available variants: " + ", ".join(variants))
    slots = variants[variant]
    collection = bpy.data.collections.new("TextureForge · " + variant)
    objects, meshes, materials = [], [], []
    try:
        for part, vertices, normals, uv, faces in read_parts(directory / "source" / "paint.tfm"):
            if part not in slots:
                raise ValueError("Export the complete kit for this variant")
            mesh = bpy.data.meshes.new(part)
            meshes.append(mesh)
            mesh.from_pydata(vertices, [], faces)
            mesh.update()
            mapping = mesh.uv_layers.new(name="Studio")
            mapping.data.foreach_set("uv", [val for loop in mesh.loops for val in uv[loop.vertex_index]])
            for face in mesh.polygons:
                face.use_smooth = True
            mesh.normals_split_custom_set_from_vertices(normals)
            obj = bpy.data.objects.new(part, mesh)
            objects.append(obj)
            obj["textureforge_part"] = part
            obj["textureforge_variant"] = variant
            collection.objects.link(obj)
            mat = build_material(slots[part], extension='EXTEND')
            materials.append(mat)
            mat.name = variant + " · " + part
            mesh.materials.append(mat)
        if len(objects) != len(slots):
            raise ValueError("Surface count mismatch")
        bpy.context.scene.collection.children.link(collection)
        return objects
    except Exception:
        for group, items in [(bpy.data.objects, objects), (bpy.data.meshes, meshes), (bpy.data.materials, materials)]:
            for item in items:
                group.remove(item, do_unlink=True)
        bpy.data.collections.remove(collection)
        raise
