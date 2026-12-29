// Copy next to TextureForgeImporter.cs in an Editor folder.
// Imports an editable rest-pose prefab, without opening or modifying a scene.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using UnityEditor;
using UnityEngine;
using UnityEngine.Rendering;
using Object = UnityEngine.Object;

namespace TextureForgeIntegration
{
    public static class TextureForgeKits
    {
#pragma warning disable 0649
        [Serializable] sealed class Entry
        {
            public string part, variant, directory;
        }

        [Serializable] sealed class Kit
        {
            public int version;
            public bool draft;
            public string name;
            public Entry[] entries;
        }
#pragma warning restore 0649

        static bool ValidId(string id) =>
            !string.IsNullOrEmpty(id) && Regex.IsMatch(id, @"\A[A-Za-z0-9_-]{1,64}\z");

        static Kit ReadKit(string source)
        {
            Kit kit = JsonUtility.FromJson<Kit>(File.ReadAllText(Path.Combine(source, "kit.json")));
            if (kit == null || kit.version != 1 || kit.draft || kit.entries == null ||
                kit.entries.Length == 0 || kit.entries.Length > 2048)
                throw new InvalidDataException("Select a complete Material Studio export.");
            var keys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var e in kit.entries)
            {
                if (e == null || !ValidId(e.part) || !ValidId(e.variant) || !keys.Add(e.variant + "/" + e.part) ||
                    (e.directory != e.part && e.directory != e.variant + "/" + e.part))
                    throw new InvalidDataException("Invalid kit path or duplicate part.");
            }
            return kit;
        }

        static int Count(BinaryReader file, int maximum)
        {
            int value = file.ReadInt32();
            if (value <= 0 || value > maximum) throw new InvalidDataException("Invalid Studio mesh count.");
            return value;
        }

        static Vector3 Point(BinaryReader input)
        {
            // Source OBJ is right-handed Y up. Reflect Z and reverse winding together.
            var p = new Vector3(input.ReadSingle(), input.ReadSingle(), -input.ReadSingle());
            if (!float.IsFinite(p.sqrMagnitude)) throw new InvalidDataException("Invalid position or normal.");
            return p;
        }

        static Mesh ReadMesh(string source, out string[] ids)
        {
            using var reader = new BinaryReader(File.OpenRead(Path.Combine(source, "source", "paint.tfm")));
            if (reader.ReadUInt32() != 0x34304654) throw new InvalidDataException("Expected a TF04 mesh.");
            ids = new string[Count(reader, 128)];
            var vertices = new List<Vector3>();
            var normals = new List<Vector3>();
            var mapping = new List<Vector2>();
            var faces = new int[ids.Length][];
            int remaining = 6000000;
            for (int i = 0; i < ids.Length; ++i)
            {
                string key = Encoding.ASCII.GetString(reader.ReadBytes(Count(reader, 64)));
                if (!ValidId(key) || ids.Contains(key)) throw new InvalidDataException("Bad surface ID.");
                ids[i] = key;
                int first = vertices.Count;
                int points = Count(reader, 6000000 - first);
                int count = Count(reader, remaining);
                remaining -= count;
                if (count % 3 != 0) throw new InvalidDataException("Invalid triangle count.");
                for (int j = 0; j < points; ++j)
                {
                    vertices.Add(Point(reader));
                    normals.Add(Point(reader));
                    var uv = new Vector2(reader.ReadSingle(), reader.ReadSingle());
                    if (!(uv.x >= 0 && uv.x <= 1 && uv.y >= 0 && uv.y <= 1))
                        throw new InvalidDataException("UV outside the paint chart.");
                    mapping.Add(uv);
                }
                faces[i] = new int[count];
                for (int j = 0; j < count; ++j)
                {
                    int local = reader.ReadInt32();
                    if ((uint)local >= (uint)points) throw new InvalidDataException("Vertex outside the part.");
                    faces[i][j - j%3 + 2 - j%3] = first + local;
                }
            }
            if (reader.BaseStream.Position != reader.BaseStream.Length)
                throw new InvalidDataException("Unexpected Studio mesh payload.");
            var mesh = new Mesh
            {
                name = "Studio", indexFormat = vertices.Count > 65535 ? IndexFormat.UInt32 : IndexFormat.UInt16
            };
            mesh.SetVertices(vertices);
            mesh.SetNormals(normals);
            mesh.SetUVs(0, mapping);
            mesh.subMeshCount = ids.Length;
            for (int i = 0; i < ids.Length; ++i) mesh.SetTriangles(faces[i], i, false);
            mesh.RecalculateBounds();
            mesh.RecalculateTangents();
            return mesh;
        }

        public static string[] Variants(string source) =>
            ReadKit(source).entries.Select(e => e.variant).Distinct().ToArray();

        // Ownership is attached to each generated file's .meta. A renamed or
        // unrelated target without this label must never be treated as ours.
        const string Owner = "TextureForge.Studio.v1";

        static IEnumerable<string> Paths(string folder, IEnumerable<string> ids)
        {
            yield return folder + "/Studio.asset";
            yield return folder + "/Studio.prefab";
            foreach (string id in ids)
            {
                string child = folder + "/" + id;
                yield return child + "/TextureForge.mat";
                if (!Directory.Exists(child)) continue;
                foreach (string path in Directory.EnumerateFiles(child))
                    if (path.EndsWith(".png", StringComparison.OrdinalIgnoreCase))
                        yield return child + "/" + Path.GetFileName(path);
            }
        }

        static void CheckDestinations(string folder, IEnumerable<string> ids)
        {
            foreach (string child in ids.Select(id => folder + "/" + id))
            {
                for (string at = child; at != "Assets"; at = Path.GetDirectoryName(at).Replace('\\','/'))
                {
                    if (File.Exists(at) || (Directory.Exists(at) && (File.GetAttributes(at) & FileAttributes.ReparsePoint) != 0))
                        throw new IOException("Choose a dedicated folder without links: " + at);
                    if (Directory.Exists(at) && at == child && Directory.EnumerateDirectories(at).Any(p =>
                        p.EndsWith(".png", StringComparison.OrdinalIgnoreCase)))
                        throw new IOException("A generated texture conflicts with a directory: " + at);
                }
            }
            foreach (string path in Paths(folder, ids))
            {
                if (Directory.Exists(path) || (!File.Exists(path) && File.Exists(path + ".meta")))
                    throw new IOException("Studio destination conflict: " + path);
                if (!File.Exists(path)) continue;
                var obj = AssetDatabase.LoadMainAssetAtPath(path);
                if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0 ||
                    !obj || !AssetDatabase.GetLabels(obj).Contains(Owner))
                    throw new IOException("Studio will not replace an unowned asset. Select a different folder: " + path);
            }
        }

        static void MarkOwned(string folder, IEnumerable<string> ids)
        {
            foreach (string path in Paths(folder, ids))
            {
                var obj = AssetDatabase.LoadMainAssetAtPath(path);
                if (!obj) throw new IOException("Studio output was not imported: " + path);
                var labels = AssetDatabase.GetLabels(obj);
                if (!labels.Contains(Owner)) AssetDatabase.SetLabels(obj, labels.Concat(new[] { Owner }).ToArray());
            }
        }

        // Preflight each binding before touching an existing .mat or prefab.
        public static GameObject Import(string source, string destination, string variant, TextureProfile profile)
        {
            if (!ValidId(variant) || string.IsNullOrEmpty(destination) ||
                !destination.StartsWith("Assets/", StringComparison.Ordinal) || destination.Contains("\\") ||
                destination.Split('/').Any(s => s == ".." || s == "." || s == "" || s.Contains(":")))
                throw new ArgumentException("Choose a variant and an Assets-relative folder.");
            var kit = ReadKit(source);
            var targets = kit.entries.Where(x => x.variant == variant).ToDictionary(x => x.part);
            var geometry = ReadMesh(source, out string[] ids);
            GameObject root = null;
            try
            {
                if (ids.Length != targets.Count || ids.Any(id => !targets.ContainsKey(id)))
                    throw new InvalidDataException("A whole-character import needs every part of the selected variant.");
                foreach (string id in ids)
                {
                    string dir = Path.Combine(source, targets[id].directory);
                    TextureForgeImporter.CheckSource(dir, profile);
                }
                var materials = new Material[ids.Length];
                string folder = destination + "/" + variant;
                CheckDestinations(folder, ids);
                for (int i = 0; i < ids.Length; ++i)
                {
                    string dir = Path.Combine(source, targets[ids[i]].directory);
                    materials[i] = TextureForgeImporter.Import(dir, folder + "/" + ids[i], profile);
                }
                string modelPath = folder + "/Studio.asset";
                var previous = AssetDatabase.LoadAssetAtPath<Mesh>(modelPath);
                if (previous)
                {
                    EditorUtility.CopySerialized(geometry, previous);
                    EditorUtility.SetDirty(previous);
                }
                else
                {
                    AssetDatabase.CreateAsset(geometry, modelPath);
                    previous = geometry;
                    geometry = null;
                }
                root = new GameObject("Material Studio " + variant);
                root.AddComponent<MeshFilter>().sharedMesh = previous;
                root.AddComponent<MeshRenderer>().sharedMaterials = materials;
                string path = folder + "/Studio.prefab";
                var prefab = PrefabUtility.SaveAsPrefabAsset(root, path, out bool ok);
                if (!ok || prefab == null) throw new IOException("Failed to save " + path);
                MarkOwned(folder, ids);
                AssetDatabase.SaveAssets();
                return prefab;
            }
            finally
            {
                if (geometry) Object.DestroyImmediate(geometry);
                if (root) Object.DestroyImmediate(root);
            }
        }

        // Rebind existing models only on explicit request. Artists may provide
        // their own slot names, but the model must already use the paint UVs.
        public static void Apply(Renderer renderer, string folder, IReadOnlyList<string> partIds)
        {
            if (!renderer || EditorUtility.IsPersistent(renderer) || renderer.sharedMaterials.Length != partIds.Count)
                throw new ArgumentException("Select a scene renderer and provide one ID per slot.");
            var materials = new Material[partIds.Count];
            for (int i = 0; i < materials.Length; ++i)
            {
                string id = partIds[i];
                if (!ValidId(id)) throw new ArgumentException("Invalid surface ID.");
                materials[i] = AssetDatabase.LoadAssetAtPath<Material>(folder + "/" + id + "/TextureForge.mat");
                if (!materials[i]) throw new InvalidDataException("Missing imported material for " + id);
            }
            Undo.RecordObject(renderer, "Apply Material Studio variant");
            renderer.sharedMaterials = materials;
            PrefabUtility.RecordPrefabInstancePropertyModifications(renderer);
        }

        [MenuItem("Tools/TextureForge/Import material kit…")]
        public static void Choose()
        {
            string path = EditorUtility.OpenFilePanel("Select the exported kit.json", "", "json");
            if (string.IsNullOrEmpty(path)) return;
            string source = Path.GetDirectoryName(path);
            if (Path.GetFileName(path) != "kit.json") throw new ArgumentException("Choose kit.json.");
            string selected = EditorUtility.SaveFolderPanel("Dedicated asset folder", Application.dataPath, "Outfit");
            if (string.IsNullOrEmpty(selected)) return;
            string destination = FileUtil.GetProjectRelativePath(selected);
            if (!destination.StartsWith("Assets/", StringComparison.Ordinal))
                throw new ArgumentException("Choose a dedicated subfolder of Assets.");
            var variants = Variants(source);
            if (variants.Any(v => Directory.Exists(Path.Combine(selected, v))) &&
                !EditorUtility.DisplayDialog("Update material kit?",
                    "Existing generated materials and prefabs in this folder will be updated in place.", "Update", "Cancel"))
                return;
            var kit = ReadKit(source);
            foreach (string variant in variants)
            {
                var entries = kit.entries.Where(x => x.variant == variant).ToArray();
                CheckDestinations(destination + "/" + variant, entries.Select(e => e.part));
                foreach (var entry in entries)
                    TextureForgeImporter.CheckSource(Path.Combine(source, entry.directory), TextureProfile.High);
            }
            foreach (var variant in variants) Selection.activeObject = Import(source, destination, variant, TextureProfile.High);
        }
    }
}
