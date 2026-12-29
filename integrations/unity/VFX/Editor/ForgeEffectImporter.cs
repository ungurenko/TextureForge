using System;
using System.IO;
using UnityEditor;
using UnityEngine;

namespace TextureForge.VFX.Editor
{
    /// <summary>Turn a self-contained export under Assets into a reusable prefab.</summary>
    public static class ForgeEffectImporter
    {
        private const string Command = "Tools/TextureForge/Create VFX Prefab";

        [MenuItem(Command)]
        private static void CreateSelected()
        {
            try
            {
                GameObject prefab = Create(AssetDatabase.GetAssetPath(Selection.activeObject));
                Selection.activeObject = prefab;
                EditorGUIUtility.PingObject(prefab);
            }
            catch (Exception error)
            {
                EditorUtility.DisplayDialog("TextureForge VFX", error.Message, "OK");
            }
        }

        public static GameObject Create(string effectPath)
        {
            if (EditorApplication.isPlayingOrWillChangePlaymode)
                throw new InvalidOperationException("Exit Play mode before creating the VFX prefab.");
            if (string.IsNullOrEmpty(effectPath) || !effectPath.StartsWith("Assets/", StringComparison.Ordinal)
                || !effectPath.EndsWith("/effect.json", StringComparison.Ordinal) || effectPath.Contains("/../")
                || effectPath.Contains('\\') || effectPath.Contains("/./"))
                throw new ArgumentException("Select the exported effect.json under Assets in the Project window.");

            string folder = effectPath.Substring(0, effectPath.Length - "effect.json".Length);
            var effect = Load<TextAsset>(effectPath);
            var particles = Load<TextAsset>(folder + "particles.json");
            var timeline = Load<TextAsset>(folder + "timeline.json");
            string fieldPath = folder + "field.png";
            var field = Load<Texture2D>(fieldPath);
            var probe = new GameObject("TextureForge VFX") { hideFlags = HideFlags.HideAndDontSave };
            string id;
            try
            {
                var player = probe.AddComponent<ForgeEffect>();
                player.Configure(effect, field, particles, timeline);
                id = player.EffectId;
            }
            finally { UnityEngine.Object.DestroyImmediate(probe); }

            string path = folder + id + ".prefab";
            bool existing = File.Exists(path);
            if (existing)
            {
                var prefab = Load<GameObject>(path);
                var player = prefab.GetComponent<ForgeEffect>();
                if (!player || new SerializedObject(player).FindProperty("effect").objectReferenceValue != effect)
                    throw new IOException("An unrelated asset occupies " + path + ". Use a dedicated export folder.");
            }

            PrepareField(fieldPath);

            GameObject root = existing ? PrefabUtility.LoadPrefabContents(path) : new GameObject(id);
            try
            {
                var player = existing ? root.GetComponent<ForgeEffect>() : root.AddComponent<ForgeEffect>();
                player.Configure(effect, Load<Texture2D>(fieldPath), particles, timeline);
                var result = PrefabUtility.SaveAsPrefabAsset(root, path, out bool ok);
                if (!ok || !result) throw new IOException("Unable to save " + path);
                return result;
            }
            finally
            {
                if (existing) PrefabUtility.UnloadPrefabContents(root);
                else UnityEngine.Object.DestroyImmediate(root);
            }
        }

        internal static void PrepareField(string fieldPath)
        {
            var importer = (TextureImporter)AssetImporter.GetAtPath(fieldPath);
            importer.textureType = TextureImporterType.Default;
            importer.textureShape = TextureImporterShape.Texture2D;
            importer.sRGBTexture = false;
            importer.alphaSource = TextureImporterAlphaSource.FromInput;
            importer.alphaIsTransparency = false;
            importer.mipmapEnabled = true;
            importer.wrapMode = TextureWrapMode.Repeat;
            importer.filterMode = FilterMode.Trilinear;
            importer.textureCompression = TextureImporterCompression.Uncompressed;
            importer.maxTextureSize = 1024;
            importer.SaveAndReimport();
        }

        private static T Load<T>(string path) where T : UnityEngine.Object
        {
            var asset = AssetDatabase.LoadAssetAtPath<T>(path);
            if (!asset) throw new FileNotFoundException("Missing VFX asset " + path);
            return asset;
        }
    }
}
