// Copied only to the isolated project by tests/unity-vfx/run.sh.
using System;
using System.IO;
using System.Linq;
using TextureForge.VFX;
using TextureForge.VFX.Editor;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEditor.Rendering;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using Object = UnityEngine.Object;

#if UNITY_6000_7_OR_NEWER
[Unity.Scripting.LifecycleManagement.NoAutoStaticsCleanup]
#endif
public static class VfxChecks
{
    private static Camera camera;
    private static string renders;
    private static readonly Color Night = new Color(.057f, .073f, .117f);
    private const string Source = "Assets/Exports/";

    private static void Lab()
    {
        string path = Environment.GetEnvironmentVariable("TF_LAB");
        Check(!string.IsNullOrEmpty(path) && Path.Combine(path, "Unity", "Assets") == Application.dataPath,
            "Run in the disposable TF_LAB project only.");
        renders = Path.Combine(path, "renders");
        Directory.CreateDirectory(renders);
    }

    private static void Check(bool flag, string message)
    {
        if (!flag) throw new InvalidOperationException(message);
    }

    public static void Prepare()
    {
        Lab();
        PlayerSettings.colorSpace = ColorSpace.Linear;
        AssetDatabase.SaveAssets();
    }

    private static void Studio()
    {
        Lab();
        Check(QualitySettings.activeColorSpace == ColorSpace.Linear, "Use linear rendering.");
        EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
        ShaderUtil.allowAsyncCompilation = false;
        const string asset = "Assets/Studio.asset";
        var pipeline = AssetDatabase.LoadAssetAtPath<UniversalRenderPipelineAsset>(asset);
        if (!pipeline)
        {
            var renderer = ScriptableObject.CreateInstance<UniversalRendererData>();
            AssetDatabase.CreateAsset(renderer, "Assets/StudioRenderer.asset");
            pipeline = ScriptableObject.CreateInstance<UniversalRenderPipelineAsset>();
            var settings = new SerializedObject(pipeline);
            var list = settings.FindProperty("m_RendererDataList");
            list.arraySize = 1;
            list.GetArrayElementAtIndex(0).objectReferenceValue = renderer;
            settings.ApplyModifiedPropertiesWithoutUndo();
            AssetDatabase.CreateAsset(pipeline, asset);
        }
        pipeline.msaaSampleCount = 4;
        GraphicsSettings.defaultRenderPipeline = pipeline;
        QualitySettings.renderPipeline = pipeline;
        AssetDatabase.SaveAssets();
        camera = new GameObject("Camera").AddComponent<Camera>();
        camera.orthographic = true;
        camera.allowMSAA = true;
        camera.clearFlags = CameraClearFlags.SolidColor;
        camera.backgroundColor = Night;
        camera.nearClipPlane = .005f;
        camera.farClipPlane = 100;
        camera.GetUniversalAdditionalCameraData().renderPostProcessing = false;
    }

    private static Color32[] Render(string path, Vector3 focus, float halfHeight, float yaw = 0, float pitch = 13, int width = 576)
    {
        camera.transform.rotation = Quaternion.Euler(pitch, yaw, 0);
        camera.transform.position = focus - camera.transform.forward * (halfHeight * 6);
        camera.orthographicSize = halfHeight;
        var target = RenderTexture.GetTemporary(width, width, 24, RenderTextureFormat.ARGB32, RenderTextureReadWrite.Default, 4);
        var previous = RenderTexture.active;
        var image = new Texture2D(width, width, TextureFormat.RGB24, false);
        try
        {
            camera.targetTexture = target;
            var request = new UniversalRenderPipeline.SingleCameraRequest { destination = target };
            RenderPipeline.SubmitRenderRequest(camera, request);
            RenderPipeline.SubmitRenderRequest(camera, request);
            RenderTexture.active = target;
            image.ReadPixels(new Rect(0, 0, width, width), 0, 0);
            image.Apply();
            File.WriteAllBytes(Path.Combine(renders, path + ".png"), image.EncodeToPNG());
            Color32[] pixels = image.GetPixels32();
            Check(pixels.Count(p => p.r > 245 && p.g < 10 && p.b > 245) < 20, "Error shader " + path);
            return pixels;
        }
        finally
        {
            RenderTexture.active = previous;
            camera.targetTexture = null;
            RenderTexture.ReleaseTemporary(target);
            Object.DestroyImmediate(image);
        }
    }

    private static void CheckShaders()
    {
        foreach (string name in new[] { "Layers", "Orb", "Facet", "Shield", "Composer" })
        {
            var shader = Resources.Load<Shader>(name == "Composer" ? "TFComposer" : "TFVfx" + name);
            Check(shader && shader.isSupported && !ShaderUtil.ShaderHasError(shader),
                name + " shader " + (shader ? string.Join("\n", ShaderUtil.GetShaderMessages(shader).Select(m => m.message)) : "missing"));
        }
    }

    public static void Composer()
    {
        Studio();
        foreach (var id in new[] { "sky_chorus", "abyssal_bloom", "furnace_bite" })
        {
            string path = "Assets/Compositions/" + id + "/manifest.json";
            string guid = AssetDatabase.AssetPathToGUID(AssetDatabase.GetAssetPath(ForgeCompositionImporter.Create(path)));
            var prefab = ForgeCompositionImporter.Create(path);
            Check(guid.Length > 0 && guid == AssetDatabase.AssetPathToGUID(AssetDatabase.GetAssetPath(prefab)), "Changed GUID");
            var root = (GameObject)PrefabUtility.InstantiatePrefab(prefab);
            try
            {
                var player = root.GetComponent<ForgeComposition>();
                string markers = "";
                player.Marker += name => markers += "/" + name;
                float hit = player.CueTime("hit");
                Vector3 a = Vector3.zero, b = Vector3.right * .35f;
                Color32[] Picture(string name) => Render(id + name, Vector3.up * .83f, 3.8f);
                player.Sample(hit, a, b, 0);
                var pixels = Picture("");
                player.Sample(.71f, a, b);
                player.Sample(hit, a, b, hit);
                Check(markers == "/release/hit", id + " marker order or duplicates");
                Check(pixels.SequenceEqual(Picture("-seek")), id + " seek diverged");
                player.Stop();
                Check(pixels.Zip(Picture("-off"), (x,y) => !x.Equals(y)).Count(d => d) > 400, id + " invisible");
                player.reducedDetail = true;
                player.Sample(hit, a, b);
                Picture("-mobile");
                player.Sample(player.Duration, a, b, hit);
                Check(markers == "/release/hit/settle" && !player.IsPlaying, "Missing final event");
            }
            finally { Object.DestroyImmediate(root); }
        }
        CheckShaders();
        Debug.Log("TF_PASS Composer prefab reimport, markers, deterministic seek, quality and stop.");
    }

    public static void Compile()
    {
        Studio();
        foreach (string name in new[] { "Layers", "Orb", "Facet", "Shield", "Composer" })
        {
            var shader = Resources.Load<Shader>(name == "Composer" ? "TFComposer" : "TFVfx" + name);
            var pass = ShaderUtil.GetShaderData(shader).GetSubshader(0).GetPass(0);
            foreach (var backend in new[] { ShaderCompilerPlatform.Metal, ShaderCompilerPlatform.Vulkan, ShaderCompilerPlatform.GLES3x })
            {
                bool metal = backend == ShaderCompilerPlatform.Metal;
                // This editor exposes Android pass data through the vertex request.
                var stages = metal ? new[] { ShaderType.Vertex, ShaderType.Fragment } : new[] { ShaderType.Vertex };
                foreach (var stage in stages)
                {
                    var variant = pass.CompileVariant(stage, Array.Empty<string>(), backend,
                        metal ? BuildTarget.StandaloneOSX : BuildTarget.Android);
                    Check(variant.Success && variant.ShaderData.Length > 0, backend + " " + name + " " +
                        string.Join(", ", variant.Messages.Select(m => m.message)));
                    Debug.Log($"TF_COMPILED {name} {stage} {backend}");
                }
            }
        }
        Debug.Log("TF_PASS Metal, Vulkan and OpenGL ES 3 compile.");
    }

    public static void Orb()
    {
        Studio();
        const string input = "Assets/Exports/ice_orb/effect.json";
        var prefab = ForgeEffectImporter.Create(input);
        var instance = (GameObject)PrefabUtility.InstantiatePrefab(prefab);
        try
        {
            var player = instance.GetComponent<ForgeEffect>();
            player.AutoPlay = false;
            player.UseLight = false;
            Vector3 source = new Vector3(.3f, .81f, -.155f);
            Vector3 target = new Vector3(1.38f, 1.03f, -.08f);
            player.Sample(1.13f, source, target);
            Check((player.Center - source - Vector3.up * .17f).magnitude < 1e-5f, "Wrong socket lift");
            Check(player.Stage == ForgeStage.Hold && Mathf.Abs(player.Energy - 1.25f) < 1e-5f, "Wrong stage");
            var reference = Render("ice_orb", player.Center, .217f, width: 864);
            CheckShaders();
            Render("ice_orb-3q", player.Center, .217f, 58, 24, 864);
            Render("ice_orb-side", player.Center, .217f, 93, -20);
            Render("ice_orb-back", player.Center, .217f, 178, 9);
            Render("ice_orb-distance", player.Center, 1.26f);
            camera.backgroundColor = new Color(.7f, .68f, .63f);
            Render("ice_orb-day", player.Center, .217f);
            camera.backgroundColor = Night;
            foreach (float time in new[] { .12f, .39f, .71f, 2.37f, 2.75f, 2.98f, 3f, 3.04f, 3.13f, 3.34f, 3.65f, 3.91f })
            {
                player.Sample(time, source, target);
                Render("ice_orb-" + Mathf.RoundToInt(time * 1000), player.Center, time > 2.5f ? .53f : .217f);
            }
            player.Sample(3.069f, source, target);
            var shell = ActiveLayers<MeshRenderer>().Single(r => r.sharedMaterial.name == "Shell").sharedMaterial;
            Check(shell.HasProperty("_DepthWrite") && shell.GetFloat("_DepthWrite") == 0, "Fading orb occludes the flash.");
            var flash = Render("ice_orb-flash", player.Center, .28f);
            shell.SetFloat("_DepthWrite", 1);
            var occluded = Render("ice_orb-flash-control", player.Center, .28f);
            int center = 288 * 576 + 288;
            Check(flash[center].r > occluded[center].r + 10, "Depth change had no visible effect on the impact.");
            player.Sample(1.13f, source, target);
            Check(shell.GetFloat("_DepthWrite") == 1, "Depth not restored after seeking.");
            Check(reference.SequenceEqual(Render("ice_orb-seek", player.Center, .217f, width: 864)), "Random seek diverged.");
            Debug.Log("TF_PASS ice_orb render, seek and stages.");
        }
        finally { Object.DestroyImmediate(instance); }
    }

#pragma warning disable CS0649
    [Serializable]
    private sealed class Recipe
    {
        public string id, generator, quality;
        public float diameter, lift;
        public Timing timeline;
    }

    [Serializable]
    private sealed class Timing
    {
        public float appear, charge, hold, release, flight, impact;
    }
#pragma warning restore CS0649

    public static void Run()
    {
        Studio();
        string[] paths = Directory.GetDirectories(Source).OrderBy(p => p).ToArray();
        Check(paths.Length == 54, "Expected 50 presets and four additional quality exports.");
        Selection.activeObject = AssetDatabase.LoadAssetAtPath<TextAsset>(Source + "ice_orb/effect.json");
        Check(EditorApplication.ExecuteMenuItem("Tools/TextureForge/Create VFX Prefab"), "VFX menu unavailable.");
        Check(Selection.activeObject is GameObject prefab && prefab.GetComponent<ForgeEffect>(),
            "The menu did not create and select a prefab.");
        ColorCheck();
        foreach (string path in paths)
        {
            CheckExport(path);
            Check(!Resources.FindObjectsOfTypeAll<GameObject>().Any(
                go => go.name.StartsWith("TextureForge VFX ", StringComparison.Ordinal)), "Leftover VFX instance " + path);
        }
        CheckShaders();
        CheckOwnership();
        Debug.Log("TF_PASS 50 rendered presets, 5 quality tiers, stable prefab GUID and invalid input handling.");
    }

    private static void ColorCheck()
    {
        // Unlit linear-space sample of the same shader property path as the
        // main shell. The centre of a halo should reproduce the sRGB input.
        var item = new GameObject("VFX color check");
        var mesh = new Mesh();
        var material = new Material(Resources.Load<Shader>("TFVfxLayers"));
        try
        {
            mesh.vertices = new Vector3[4];
            mesh.normals = new[] { new Vector3(-1, -1), new Vector3(1, -1), new Vector3(-1, 1), new Vector3(1, 1) };
            mesh.SetUVs(0, new[] { new Vector4(-1, -1, 2), new Vector4(1, -1, 2), new Vector4(-1, 1, 2), new Vector4(1, 1, 2) });
            mesh.SetUVs(1, Enumerable.Repeat(new Vector4(1, 0, 0, 1), 4).ToArray());
            mesh.triangles = new[] { 0, 1, 2, 1, 3, 2 };
            mesh.bounds = new Bounds(Vector3.zero, 2 * Vector3.one);
            item.AddComponent<MeshFilter>().sharedMesh = mesh;
            item.AddComponent<MeshRenderer>().sharedMaterial = material;
            material.SetColor("_Color", new Color32(53, 157, 251, 255));
            material.SetFloat("_Opacity", 1);
            material.SetFloat("_Energy", 1);
            camera.backgroundColor = Color.black;
            Color32 center = Render("color", Vector3.zero, 1, 0, 0, 240)[120 * 240 + 120];
            Debug.Log($"TF_COLOR requested=53,157,251 read={center.r},{center.g},{center.b}");
            Check(Mathf.Abs(center.r - 53) <= 2 && Mathf.Abs(center.g - 157) <= 2
                && Mathf.Abs(center.b - 251) <= 2, "Incorrect sRGB conversion.");
        }
        finally
        {
            camera.backgroundColor = Night;
            Object.DestroyImmediate(item);
            Object.DestroyImmediate(mesh);
            Object.DestroyImmediate(material);
        }
    }

    private static void CheckExport(string path)
    {
        string label = Path.GetFileName(path);
        string effectPath = path + "/effect.json";
        var r = JsonUtility.FromJson<Recipe>(File.ReadAllText(effectPath));
        GameObject prefab = ForgeEffectImporter.Create(effectPath);
        var map = (TextureImporter)AssetImporter.GetAtPath(path + "/field.png");
        Check(!map.sRGBTexture && !map.alphaIsTransparency && map.wrapMode == TextureWrapMode.Repeat
            && map.textureCompression == TextureImporterCompression.Uncompressed && map.mipmapEnabled, "Field import " + label);
        var instance = (GameObject)PrefabUtility.InstantiatePrefab(prefab);
        try
        {
            instance.transform.localScale = new Vector3(.012f, .22f, 4.7f);
            instance.transform.rotation = Quaternion.Euler(12, 42, 17);
            var player = instance.GetComponent<ForgeEffect>();
            Check(player.AutoPlay && player.EffectId == r.id && player.Quality == r.quality, "Prefab data " + label);
            player.AutoPlay = false;
            const float scale = 1.37f;
            player.SizeMultiplier = scale;
            var origin = new Vector3(.13f, -.21f, .47f);
            float d = r.diameter * scale;
            var target = origin + Vector3.right * (d * 4);
            var timing = r.timeline;
            float seconds = timing.appear + timing.charge + timing.hold * .44f;
            if (timing.hold == 0) seconds += timing.release + timing.flight + timing.impact * .15f;
            player.Sample(seconds, origin, target);
            Check(player.Energy > 0, "Empty stage " + label);
            if (timing.flight == 0 || timing.hold > 0)
                Check((player.Center - origin - Vector3.up * (r.lift * scale)).magnitude < 1e-4f, "Drift " + label);

            bool column = r.generator == "smoke" || r.generator == "fire";
            Vector3 center = player.Center + (column ? Vector3.up * (d * .32f) : Vector3.zero);
            float angle = r.generator == "vortex" ? 37 : 17;
            float half = d * (r.generator == "impact" ? 1.85f : 1.1f);
            var pixels = Render("preset-" + label, center, half, 12, angle, 480);
            Color32 bg = pixels[0];
            int coverage = pixels.Count(p => Mathf.Abs(p.r - bg.r) + Mathf.Abs(p.g - bg.g) + Mathf.Abs(p.b - bg.b) > 15);
            Check(coverage > 180, "Visually empty render " + label);
            foreach (float t in new[] { .001f, .14f, .5f, .75f, .93f, .99f })
            {
                player.SampleNormalized(t, origin, target);
                if (timing.flight == 0)
                    Check((player.Center - origin - Vector3.up * (r.lift * scale)).magnitude < 1e-4f, "Stationary flight " + label);
            }
            player.SampleNormalized(1, origin, target);
            Check(player.Energy == 0 && !player.IsPlaying, "Terminal frame " + label);
            player.Bind(instance.transform);
            player.Play(true);
            Check(player.IsPlaying, "Play " + label);
            player.Release(target);
            player.Stop();
            Check(!player.IsPlaying && player.Energy == 0, "Failed stop " + label);
            if (label == "ice_orb")
            {
                CheckIce(player, origin, target);
                CheckAllocation(player, origin, target);
            }
            Debug.Log($"TF_RENDER {label} {coverage} pixels, duration {player.Duration:F3}");
        }
        finally { Object.DestroyImmediate(instance); }
    }

    private static T[] ActiveLayers<T>() where T : Component
    {
        return Resources.FindObjectsOfTypeAll<T>().Where(item => item.gameObject.activeInHierarchy &&
            item.transform.root.name.StartsWith("TextureForge VFX ", StringComparison.Ordinal)).ToArray();
    }

    private static void CheckIce(ForgeEffect player, Vector3 origin, Vector3 target)
    {
        float[] times = { .09f, .54f, 1.5f, 2.37f, 2.78f, 3f, 3.48f, 3.75f };
        for (int i = 0; i < times.Length; i++)
        {
            player.Sample(times[i], origin, target);
            Check((int)player.Stage == i && player.StageProgress >= 0 && player.StageProgress <= 1,
                "Unexpected stage " + player.Stage + " at " + times[i]);
        }
        Check((player.Center - target).magnitude < 1e-5f, "Final impact centre.");
        player.Sample(1, origin, target);
        var layers = ActiveLayers<MeshRenderer>();
        var shell = layers.Single(r => r.sharedMaterial.name == "Shell");
        Check(Mathf.Abs(shell.transform.lossyScale.x - .21f * player.SizeMultiplier) < 1e-5f,
            "The rig distorted the shell.");
        Check(layers.Length == 4, "Unexpected number of visible layers.");
        bool rejected = false;
        try { player.Configure(null, null, null, null); }
        catch (ArgumentException) { rejected = true; }
        Check(rejected && player.Energy > 0, "Invalid reconfigure disrupted playback.");
        player.Stop();
        Check(ActiveLayers<MeshRenderer>().Length == 0 &&
            ActiveLayers<Light>().Length == 0, "Residual layers or lights.");
    }

    private static void CheckAllocation(ForgeEffect player, Vector3 origin, Vector3 target)
    {
        for (int i = 0; i < 80; i++) player.Sample(.01f + .046f * i, origin, target);
        var sw = System.Diagnostics.Stopwatch.StartNew();
        long start = GC.GetAllocatedBytesForCurrentThread();
        const int frames = 1000;
        for (int i = 0; i < frames; i++) player.Sample(.01f + .016f * (i % 238), origin, target);
        long bytes = GC.GetAllocatedBytesForCurrentThread() - start;
        sw.Stop();
        Check(bytes == 0, "Sampling allocated " + bytes + " bytes.");
        Debug.Log($"TF_COST {frames} samples main thread allocations={bytes} bytes, updates={sw.Elapsed.TotalMilliseconds:F3} ms.");
    }

    private static void CheckOwnership()
    {
        const string input = Source + "ice_orb/effect.json";
        const string output = Source + "ice_orb/ice_orb.prefab";
        string before = AssetDatabase.AssetPathToGUID(output);
        var original = PrefabUtility.LoadPrefabContents(output);
        try
        {
            original.GetComponent<ForgeEffect>().UseLight = false;
            PrefabUtility.SaveAsPrefabAsset(original, output);
        }
        finally { PrefabUtility.UnloadPrefabContents(original); }
        var result = ForgeEffectImporter.Create(input);
        Check(!string.IsNullOrEmpty(before) && AssetDatabase.AssetPathToGUID(output) == before &&
            !result.GetComponent<ForgeEffect>().UseLight, "Reimport reset a prefab setting or GUID.");
        original = PrefabUtility.LoadPrefabContents(output);
        try
        {
            original.GetComponent<ForgeEffect>().UseLight = true;
            PrefabUtility.SaveAsPrefabAsset(original, output);
        }
        finally { PrefabUtility.UnloadPrefabContents(original); }

        bool rejected = false;
        try { ForgeEffectImporter.Create("Assets/../effect.json"); }
        catch (ArgumentException) { rejected = true; }
        Check(rejected, "Accepted an invalid asset path.");

        const string foreign = "Assets/Occupied";
        if (!AssetDatabase.IsValidFolder(foreign)) AssetDatabase.CreateFolder("Assets", "Occupied");
        foreach (string file in new[] { "effect.json", "timeline.json", "particles.json", "field.png" })
            if (!File.Exists(foreign + "/" + file))
                Check(AssetDatabase.CopyAsset(Source + "ice_orb/" + file, foreign + "/" + file), "Missing test fixture.");
        string occupied = foreign + "/ice_orb.prefab";
        var unrelated = new GameObject("Hand-made prefab");
        try { PrefabUtility.SaveAsPrefabAsset(unrelated, occupied); }
        finally { Object.DestroyImmediate(unrelated); }
        byte[] bytes = File.ReadAllBytes(occupied);
        rejected = false;
        try { ForgeEffectImporter.Create(foreign + "/effect.json"); }
        catch (IOException) { rejected = true; }
        Check(rejected && bytes.SequenceEqual(File.ReadAllBytes(occupied)), "Overwrote an unrelated prefab.");
    }
}
