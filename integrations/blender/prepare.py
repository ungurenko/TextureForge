"""Convert a local Blender-supported model to a portable Material Studio kit.

Run in a new factory-startup process. The artist's file and UV sets are never
saved back. Generate a separate paint chart per object and material slot.
"""
from collections import defaultdict
import json
from pathlib import Path
import re
import sys
import unicodedata

import bpy
from mathutils import Vector


def load(path):
    if not path.is_file():
        raise ValueError("Missing model")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    suffix = path.suffix.lower()
    if suffix == ".blend":
        bpy.ops.wm.open_mainfile(filepath=str(path), load_ui=False, use_scripts=False)
    elif suffix == ".obj":
        bpy.ops.wm.obj_import(filepath=str(path))
    elif suffix in {".glb", ".gltf"}:
        bpy.ops.import_scene.gltf(filepath=str(path))
    elif suffix == ".fbx":
        bpy.ops.import_scene.fbx(filepath=str(path), use_anim=False)
    else:
        raise ValueError("Expected OBJ, GLB, glTF, FBX or blend")
    return [o for o in bpy.context.scene.objects if o.type == "MESH" and not o.hide_render]


def slug(title, taken):
    raw = unicodedata.normalize("NFKD", title).encode("ascii", "ignore").decode()
    base = re.sub("[^a-z0-9]+", "_", raw.lower()).strip("_")[:52] or "surface"
    candidate = base
    i = 1
    while candidate in taken or candidate in {"source", "renders", "all"}:
        i += 1
        candidate = f"{base}_{i}"
    taken.add(candidate)
    return candidate


def recipe(material, title):
    # Carry over accessible constants, not a purported reconstruction of
    # a Blender node graph or a copy of the user's referenced textures.
    color = material.diffuse_color if material else (.38, .4, .44, 1)
    metallic = material.metallic if material else 0
    rough = material.roughness if material else .44
    if material and material.use_nodes and material.node_tree:
        bsdf = next((n for n in material.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
        if bsdf:
            color = bsdf.inputs["Base Color"].default_value
            metallic = bsdf.inputs["Metallic"].default_value
            rough = bsdf.inputs["Roughness"].default_value

    def srgb(c):
        return min(255, max(0, round(255 * (12.92*c if c < .0031308 else 1.055*c**(1/2.4)-.055))))
    tint = "#" + "".join(f"{srgb(c):02x}" for c in color[:3])
    return {"version": 1, "name": title, "description": "Constant surface values from a local model",
            "category": "metal" if metallic > .5 else "fabric", "origin": "Local model",
            "generator": "metal" if metallic > .5 else "fabric",
            "pattern": "brushed" if metallic > .5 else "weave", "seed": 42,
            "color": tint, "accent": tint, "metallic": metallic, "roughness": rough,
            "scale": 12, "depth": .12, "wear": 0, "micro": .1, "rotation": 0, "glow": 0,
            "resolution": 512, "layers": [], "graph": [], "tags": [], "dependencies": []}


def unwrap(vertices, triangles):
    mesh = bpy.data.meshes.new("Studio charts")
    mesh.from_pydata(vertices, [], triangles)
    mesh.update()
    mesh.uv_layers.new(name="Studio")
    holder = bpy.data.objects.new("Studio unwrap", mesh)
    bpy.context.scene.collection.objects.link(holder)
    bpy.context.view_layer.objects.active = holder
    holder.select_set(True)
    try:
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=1.04, margin_method='FRACTION', island_margin=.005,
                                 correct_aspect=False, scale_to_bounds=True)
        bpy.ops.object.mode_set(mode="OBJECT")
        # Blender may reorder faces in edit mode. Key UVs by the source triangle.
        charts = {}
        for face in mesh.polygons:
            key = tuple(sorted(face.vertices))
            if key in charts:
                raise ValueError("Duplicate faces in one material slot. Clean the mesh first.")
            charts[key] = {mesh.loops[j].vertex_index: tuple(mesh.uv_layers.active.data[j].uv)
                           for j in face.loop_indices}
        return [[charts[tuple(sorted(tri))][i] for i in tri] for tri in triangles]
    finally:
        if holder.mode != 'OBJECT':
            bpy.ops.object.mode_set(mode='OBJECT')
        bpy.data.objects.remove(holder, do_unlink=True)
        bpy.data.meshes.remove(mesh)


def write_surface(stream, obj, mesh, faces, key, start):
    matrix = obj.matrix_world
    reverse = matrix.to_3x3().determinant() < 0
    normal_matrix = matrix.to_3x3().inverted_safe().transposed()
    vertices, triangles, normals, lookup = [], [], [], {}
    for face in faces:
        tri = []
        order = list(reversed(face.loops)) if reverse else face.loops
        for loop in order:
            idx = mesh.loops[loop].vertex_index
            if idx not in lookup:
                lookup[idx] = len(vertices)
                vertices.append(matrix @ mesh.vertices[idx].co)
            tri.append(lookup[idx])
            normals.append((normal_matrix @ mesh.corner_normals[loop].vector).normalized())
        triangles.append(tri)
    charts = unwrap(vertices, triangles)
    stream.write(f"usemtl {key}\n")
    for tri, chart in zip(triangles, charts):
        for vi, uv in zip(tri, chart):
            x, y, z = vertices[vi]
            nx, ny, nz = normals[start[1]]
            start[1] += 1
            u, v = (.008+.984*t for t in uv)
            stream.write(f"v {x:.9g} {z:.9g} {-y:.9g}\nvt {u:.9g} {v:.9g}\nvn {nx:.8g} {nz:.8g} {-ny:.8g}\n")
        stream.write("f " + " ".join(f"{j}/{j}/{j}" for j in range(start[0], start[0]+3)) + "\n")
        start[0] += 3
    start[1] = 0


def prepare(source, out):
    if out.exists() and any(out.iterdir()):
        raise ValueError("Choose an empty destination")
    objects = load(source)
    if not objects:
        raise ValueError("No visible mesh objects")
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    out.mkdir(parents=True, exist_ok=True)
    deps = bpy.context.evaluated_depsgraph_get()
    parts, materials, known = [], [], {}
    ids, material_ids = set(), set()
    start = [1, 0]
    with (out / "model.obj").open("x", encoding="utf-8") as stream:
        stream.write("# TextureForge Material Studio. Y up. Source geometry remains untouched.\n")
        for obj in objects:
            evaluated = obj.evaluated_get(deps)
            mesh = evaluated.to_mesh(preserve_all_data_layers=True, depsgraph=deps)
            try:
                mesh.calc_loop_triangles()
                slots = defaultdict(list)
                for tri in mesh.loop_triangles:
                    if tri.area > 1e-14:
                        slots[tri.material_index].append(tri)
                for index, faces in slots.items():
                    material = obj.material_slots[index].material if index < len(obj.material_slots) else None
                    name = material.name if material else obj.name
                    ref = material or obj
                    if ref not in known:
                        mid = slug(name, material_ids)
                        materials.append({"id": mid, "recipe": recipe(material, name)})
                        known[ref] = mid
                    key = slug(name, ids)
                    parts.append(dict(id=key, name=name, group=obj.name, material=known[ref], layers=[]))
                    if len(parts) > 128 or start[0] + 3*len(faces) > 2000001:
                        raise ValueError("Choose fewer surfaces or simplify the source mesh")
                    write_surface(stream, obj, mesh, faces, key, start)
            finally:
                evaluated.to_mesh_clear()
    if not parts:
        raise ValueError("No paintable faces")
    kit = dict(version=1, name=source.stem, resolution=512, model="model.obj", materials=materials, parts=parts,
               variants=[dict(id="base", name="Original", bindings=[])])
    (out / "project.json").write_text(json.dumps(kit, ensure_ascii=False, indent=2)+"\n", encoding="utf-8")


if __name__ == "__main__":
    prepare(*(Path(a).resolve() for a in sys.argv[sys.argv.index("--")+1:]))
