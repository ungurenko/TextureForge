using System;
using System.IO;
using System.Collections.Generic;
using UnityEditor;
using UnityEngine;

namespace TextureForge.VFX.Editor
{
    public static class ForgeCompositionImporter
    {
        [MenuItem("Tools/TextureForge/Create Composer Prefab")]
        private static void Selected()
        {
            try
            {
                var prefab = Create(AssetDatabase.GetAssetPath(Selection.activeObject));
                Selection.activeObject = prefab;
                EditorGUIUtility.PingObject(prefab);
            }
            catch (Exception ex) { EditorUtility.DisplayDialog("TextureForge Composer",ex.Message,"OK"); }
        }

        public static GameObject Create(string path)
        {
            const string file = "manifest.json";
            if (EditorApplication.isPlayingOrWillChangePlaymode)
                throw new InvalidOperationException("Exit Play mode first.");
            if (string.IsNullOrEmpty(path) || !path.StartsWith("Assets/",StringComparison.Ordinal)
                || !path.EndsWith("/"+file,StringComparison.Ordinal) || path.Contains("/../")
                || path.Contains("/./") || path.Contains('\\'))
                throw new ArgumentException("Select the Composer manifest.json under Assets.");
            var manifest = Load<TextAsset>(path);
            string folder = path.Substring(0,path.Length-file.Length);
            var ids = ForgeComposition.BundledLayers(manifest);
            string output = folder+JsonUtility.FromJson<Identity>(manifest.text).id+".prefab";
            bool exists = File.Exists(output);
            if (exists)
            {
                var current = Load<GameObject>(output).GetComponent<ForgeComposition>();
                if (!current || current.Manifest != manifest)
                    throw new IOException("An unrelated asset occupies "+output);
            }
            var layers = new List<ForgeComposition.Bundle>();
            foreach (string id in ids)
            {
                string dir = folder+id+"/";
                layers.Add(new ForgeComposition.Bundle { id=id, effect=Load<TextAsset>(dir+"effect.json"),
                    particles=Load<TextAsset>(dir+"particles.json"), timeline=Load<TextAsset>(dir+"timeline.json"),
                    field=Load<Texture2D>(dir+"field.png") });
            }
            var root = exists ? PrefabUtility.LoadPrefabContents(output) : new GameObject(Path.GetFileNameWithoutExtension(output));
            try
            {
                var player = exists ? root.GetComponent<ForgeComposition>() : root.AddComponent<ForgeComposition>();
                player.Configure(manifest,layers.ToArray());
                foreach (var layer in layers)
                {
                    string field = folder+layer.id+"/field.png";
                    ForgeEffectImporter.PrepareField(field);
                    layer.field = Load<Texture2D>(field);
                }
                player.Configure(manifest,layers.ToArray());
                var prefab = PrefabUtility.SaveAsPrefabAsset(root,output,out bool ok);
                if (!ok || !prefab) throw new IOException("Cannot save "+output);
                return prefab;
            }
            finally
            {
                if (exists) PrefabUtility.UnloadPrefabContents(root);
                else UnityEngine.Object.DestroyImmediate(root);
            }
        }

        [Serializable] private sealed class Identity { public string id = ""; }
        private static T Load<T>(string path) where T : UnityEngine.Object
        {
            var asset = AssetDatabase.LoadAssetAtPath<T>(path);
            if (!asset) throw new FileNotFoundException("Missing Composer asset "+path);
            return asset;
        }
    }
}
