// Run only in the disposable URP project created by tests/unity/run.sh.
using System;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEditor.Rendering;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using TextureForgeIntegration;
using Object = UnityEngine.Object;

#if UNITY_6000_7_OR_NEWER
[Unity.Scripting.LifecycleManagement.NoAutoStaticsCleanup]
#endif
public static class ShaderChecks
{
    static string lab;
    static Camera camera;
    static Light key;
    static Renderer background;
    static UniversalRenderPipelineAsset pipeline;
    const int Size = 480;

    public static void Prepare()
    {
        CheckLab();
        PlayerSettings.colorSpace = ColorSpace.Linear;
        AssetDatabase.SaveAssets();
    }

    static void CheckLab()
    {
        lab = Environment.GetEnvironmentVariable("TF_LAB");
        if (string.IsNullOrEmpty(lab) || Path.GetFullPath(Path.Combine(lab, "Unity", "Assets")) != Application.dataPath)
            throw new InvalidOperationException("Run the shader checks in TF_LAB/Unity only.");
    }

    public static void Run()
    {
        CheckLab();
        Require(QualitySettings.activeColorSpace == ColorSpace.Linear, "Use linear rendering.");
        Directory.CreateDirectory(Path.Combine(lab, "renders"));
        EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
        ShaderUtil.allowAsyncCompilation = false;
        var sizes = new[] { TextureProfile.Cinematic, TextureProfile.High, TextureProfile.Medium,
                            TextureProfile.Low, TextureProfile.Mobile }.Select(TextureForgeImporter.MaxSize);
        Require(sizes.SequenceEqual(new[] { 8192, 4096, 2048, 1024, 1024 }), "Texture size limits");
        Studio();
        string fixtures = Path.Combine(lab, "fixtures");
        var paths = Directory.GetDirectories(fixtures).Where(d => File.Exists(Path.Combine(d, "shader.json")))
            .OrderBy(d => d).ToArray();
        Require(paths.Length == 17, "Expected 17 input sets.");
        foreach (string source in paths) CheckProfile(source);
        CheckKits();
        Debug.Log("TF_PASS 17 profiles, three shader tiers, legacy Lit, GUID stability and render comparisons.");
    }

    static void CheckKits()
    {
        const string folder = "Assets/Atelier";
        string source = Path.Combine(lab, "outfit");
        var variants = TextureForgeKits.Variants(source);
        Require(variants.SequenceEqual(new[]{"sun","moon"}), "Studio variants");
        const string occupied = "Assets/Occupied/sun/grip";
        Directory.CreateDirectory(occupied);
        string file = occupied + "/basecolor.png";
        File.Copy(Path.Combine(source, "sun/shield/basecolor.png"), file, true);
        byte[] before = File.ReadAllBytes(file);
        AssetDatabase.Refresh(ImportAssetOptions.ForceSynchronousImport);
        bool protectedAsset = false;
        try { TextureForgeKits.Import(source, "Assets/Occupied", "sun", TextureProfile.High); }
        catch (IOException) { protectedAsset = true; }
        Require(protectedAsset && before.SequenceEqual(File.ReadAllBytes(file)) &&
            !File.Exists("Assets/Occupied/sun/shield/TextureForge.mat"), "Studio overwrote foreign assets");
        var sun = TextureForgeKits.Import(source, folder, "sun", TextureProfile.High);
        var brushed = AssetDatabase.LoadAssetAtPath<Material>(folder + "/sun/rim/TextureForge.mat");
        Require(brushed.IsKeywordEnabled("_TF_METAL") && brushed.GetTexture("_FlowMap") &&
                brushed.GetFloat("_UseFlow") == 1, "Missing Studio directional material");
        string guid = AssetDatabase.AssetPathToGUID(folder + "/sun/shield/TextureForge.mat");
        string meshGuid = AssetDatabase.AssetPathToGUID(folder + "/sun/Studio.asset");
        string prefabGuid = AssetDatabase.AssetPathToGUID(folder + "/sun/Studio.prefab");
        Require(!string.IsNullOrEmpty(guid) && !string.IsNullOrEmpty(meshGuid) && !string.IsNullOrEmpty(prefabGuid), "Studio asset GUIDs");
        sun = TextureForgeKits.Import(source, folder, "sun", TextureProfile.High);
        Require(guid == AssetDatabase.AssetPathToGUID(folder + "/sun/shield/TextureForge.mat") &&
            meshGuid == AssetDatabase.AssetPathToGUID(folder + "/sun/Studio.asset") &&
            prefabGuid == AssetDatabase.AssetPathToGUID(folder + "/sun/Studio.prefab"), "Studio reimport changed GUIDs");
        TextureForgeKits.Import(source, folder, "moon", TextureProfile.High);
        var instance = (GameObject)PrefabUtility.InstantiatePrefab(sun);
        try
        {
            var renderer = instance.GetComponent<MeshRenderer>();
            var mesh = instance.GetComponent<MeshFilter>().sharedMesh;
            Require(mesh.subMeshCount == 6 && mesh.triangles.Length == 7296*3, "Missing Studio geometry");
            Require(renderer.sharedMaterials.Length == 6 && renderer.sharedMaterials.All(m => m && m.GetTexture("_BaseMap")), "Studio maps");
            var first = Render("atelier-day", renderer.sharedMaterial);
            string[] ids = { "shield", "fillet", "rim", "back", "studs", "grip" };
            TextureForgeKits.Apply(renderer, folder+"/moon", ids);
            var second = Render("atelier-night", renderer.sharedMaterial);
            Require(Difference(first, second) > .5, "Variant did not render on the shield");
            Undo.FlushUndoRecordObjects();
            Undo.PerformUndo();
            Require(Difference(first, Render("atelier-undo", renderer.sharedMaterial)) < .1, "Studio undo failed");
            bool rejected = false;
            try { TextureForgeKits.Import(source, folder, "../sun", TextureProfile.High); }
            catch (ArgumentException) { rejected = true; }
            Require(rejected, "Unsafe variant name");
        }
        finally { Object.DestroyImmediate(instance); }
        Debug.Log("TF_PASS Material Studio: two rendered variants, six slots, painted flow, stable GUIDs, undo, ownership and path validation.");
    }

    static void Require(bool ok, string error)
    {
        if (!ok) throw new InvalidOperationException(error);
    }

    static void Studio()
    {
        const string asset = "Assets/Studio.asset";
        pipeline = AssetDatabase.LoadAssetAtPath<UniversalRenderPipelineAsset>(asset);
        if (pipeline == null)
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
        pipeline.supportsCameraOpaqueTexture = true;
        pipeline.msaaSampleCount = 4;
        GraphicsSettings.defaultRenderPipeline = pipeline;
        QualitySettings.renderPipeline = pipeline;
        AssetDatabase.SaveAssets();

        camera = new GameObject("Camera").AddComponent<Camera>();
        camera.transform.position = new Vector3(0, 0, -4);
        camera.orthographic = true;
        camera.allowMSAA = true;
        camera.orthographicSize = 1.16f;
        camera.clearFlags = CameraClearFlags.SolidColor;
        camera.backgroundColor = new Color(.115f, .128f, .16f);
        camera.GetUniversalAdditionalCameraData().requiresColorTexture = true;
        RenderSettings.ambientMode = AmbientMode.Flat;
        RenderSettings.ambientLight = new Color(.39f, .43f, .5f);
        var probe = new SphericalHarmonicsL2();
        probe.AddAmbientLight(new Color(.105f,.122f,.152f));
        RenderSettings.ambientProbe = probe;
        key = Sun("Key", new Vector3(.65f, -.72f, 1), new Color(1,.945f,.88f), .99f);
        RenderSettings.sun = key;
        Sun("Edge", new Vector3(-1, -.65f, -.64f), new Color(.66f,.81f,1), .87f);
        Sun("Fill", new Vector3(-.72f, .24f, .7f), new Color(.73f,.84f,1), .31f);

        // A fixed diffuse pattern behind glass makes refraction measurable.
        var wall = GameObject.CreatePrimitive(PrimitiveType.Quad);
        wall.transform.position = new Vector3(0,0,2);
        wall.transform.localScale = Vector3.one * 2.4f;
        var texture = new Texture2D(256,256,TextureFormat.RGBA32,false);
        for (int y = 0; y < 256; y++) for (int x = 0; x < 256; x++)
        {
            float t = .08f + .58f * y / 255f + .19f * Mathf.Cos((x - .35f*y) * .045f);
            if ((x + y/3) % 80 < 13) t += .38f;
            texture.SetPixel(x,y,Color.Lerp(new Color(.086f,.093f,.116f), new Color(.41f,.447f,.508f),t));
        }
        texture.Apply();
        var backdrop = new Material(Shader.Find("Universal Render Pipeline/Unlit"));
        backdrop.SetTexture("_BaseMap",texture);
        background = wall.GetComponent<Renderer>();
        background.sharedMaterial = backdrop;
    }

    static Light Sun(string name, Vector3 direction, Color tint, float intensity)
    {
        var light = new GameObject(name).AddComponent<Light>();
        light.type = LightType.Directional;
        light.transform.rotation = Quaternion.LookRotation(direction);
        light.color = tint;
        light.intensity = intensity;
        return light;
    }

    // Centre the front UVs on the iris. Use folded swatches for textiles and
    // slightly bowed cards for hair and fur. Changes never affect A/B framing.
    static Mesh Shape(string id)
    {
        bool cloth = id == "velvet" || id == "silk" || id == "ethereal";
        bool card = id == "hair";
        const int n = 120;
        var vertices = new Vector3[(n+1)*(n+1)];
        var uv = new Vector2[vertices.Length];
        var indices = new int[n*n*6];
        int k = 0;
        for (int y = 0; y <= n; y++) for (int x = 0; x <= n; x++)
        {
            float u = (float)x / n, v = (float)y / n;
            float a = (u - .5f) * 2 * Mathf.PI, b = (v - .5f) * Mathf.PI;
            int p = y * (n + 1) + x;
            Vector3 sphere = new Vector3(Mathf.Sin(a)*Mathf.Cos(b), Mathf.Sin(b), -Mathf.Cos(a)*Mathf.Cos(b));
            vertices[p] = sphere;
            if (cloth || card)
            {
                float fold = Mathf.Sin(2.4f*a + .8f*b) * .12f + Mathf.Cos(a - b) * .16f;
                vertices[p] = new Vector3((u-.5f)*1.95f, (v-.5f)*1.95f + .075f * Mathf.Sin(a - .8f*b),
                    cloth ? fold : .49f * (a*a*.06f + b*b*.35f));
            }
            uv[p] = id == "eye" ? new Vector2(.5f + .5f * sphere.x, .5f + .5f * sphere.y) : new Vector2(u,v);
            if (y == n || x == n) continue;
            indices[k++] = p; indices[k++] = p+n+1; indices[k++] = p+1;
            indices[k++] = p+1; indices[k++] = p+n+1; indices[k++] = p+n+2;
        }
        var mesh = new Mesh { vertices = vertices, uv = uv, triangles = indices };
        if (cloth || card) mesh.RecalculateNormals();
        else mesh.normals = vertices;
        mesh.RecalculateTangents();
        if (id == "fur")
        {
            // Stagger the UVs and vary the radius of three curved layers of fur.
            var shells = new CombineInstance[3];
            for (int j = 0; j < shells.Length; j++)
            {
                Mesh layer = Object.Instantiate(mesh);
                layer.uv = mesh.uv.Select(t => new Vector2(t.x + j*.313f, .09f + t.y*.71f)).ToArray();
                shells[j] = new CombineInstance { mesh = layer, transform = Matrix4x4.TRS(
                    Vector3.zero, Quaternion.Euler(0,0,(j-1)*7), Vector3.one * (1-j*.035f)) };
            }
            var coat = new Mesh();
            coat.CombineMeshes(shells);
            foreach (var shell in shells) Object.DestroyImmediate(shell.mesh);
            Object.DestroyImmediate(mesh);
            return coat;
        }
        return mesh;
    }

    static void CheckProfile(string source)
    {
        string id = Path.GetFileName(source);
        string folder = "Assets/Test/" + id;
        background.enabled = id == "crystal" || id == "ethereal" || id == "holographic";
        var subject = new GameObject(id);
        var mesh = Shape(id);
        subject.AddComponent<MeshFilter>().sharedMesh = mesh;
        Renderer renderer = subject.AddComponent<MeshRenderer>();
        var lit = TextureForgeImporter.Import(source+"-lit",folder+"-lit",TextureProfile.High);
        TextureForgeImporter.Verify(folder+"-lit",source+"-lit",TextureProfile.High,lit);
        Require(lit.shader.name == "Universal Render Pipeline/Lit", "Legacy import changed.");
        renderer.sharedMaterial = lit;
        Color32[] reference = Render(id+"-lit",lit);
        string guid = null;
        Color32[] high = null;
        var qualities = new[]{TextureProfile.High,TextureProfile.Medium,TextureProfile.Mobile};
        if (id == "eye") qualities = qualities.Concat(new[]{TextureProfile.Cinematic,TextureProfile.Low}).ToArray();
        foreach (var quality in qualities)
        {
            var mat = TextureForgeImporter.Import(source,folder,quality);
            TextureForgeImporter.Verify(folder,source,quality,mat);
            if (id == "hair")
            {
                Require(mat.GetFloat("_UseFlow") == 1 && mat.GetTexture("_FlowMap") != null, "Missing strand flow");
                var tex = (TextureImporter)AssetImporter.GetAtPath(folder+"/basecolor.png");
                Require(tex.mipMapsPreserveCoverage && tex.wrapMode == TextureWrapMode.Clamp, "Invalid hair mipmaps");
            }
            string current = AssetDatabase.AssetPathToGUID(folder+"/TextureForge.mat");
            Require(current.Length != 0 && (guid == null || current == guid), "Lost material GUID.");
            guid = current;
            Require(mat.IsKeywordEnabled("_TF_"+id.ToUpperInvariant()), "Wrong profile: "+id);
            if (quality == TextureProfile.Mobile || quality == TextureProfile.Low)
                Require(mat.GetTexture("_BumpMap") == null && mat.GetTexture("_OcclusionMap") == null,
                    "Mobile has unused texture references.");
            if (quality == TextureProfile.Medium && id == "leather")
            {
                Require(Mathf.Abs(mat.GetFloat("_Strength") - .76f) < .001f,"Reimport lost the material adjustment.");
                mat.SetFloat("_Strength",1);
            }
            if (quality == TextureProfile.Medium)
                Require(mat.GetTexture("_BumpMap") != null && mat.GetTexture("_OcclusionMap") == null,
                    "Medium map selection.");
            if (quality == TextureProfile.Medium && (id == "leather" || id == "silk"))
                Require(mat.GetTexture("_MaskMap") == null, "Medium retained a High-only mask.");
            if (Environment.GetEnvironmentVariable("TF_CHECK_COMPILERS") == "1"
                && quality != TextureProfile.Low && quality != TextureProfile.Cinematic)
                CheckCompiledMaps(mat);
            renderer.sharedMaterial = mat;
            mat.SetFloat("_Speed",0);
            Color32[] pixels = Render(id+"-"+quality,mat);
            if (quality == TextureProfile.High)
            {
                high = pixels;
                mat.SetFloat("_Strength",0);
                Color32[] off = Render(id+"-off",mat);
                mat.SetFloat("_Strength",1);
                Require(Difference(reference,high) > .02, id + " indistinguishable from Lit.");
                Require(Difference(high,off) > .02, id + " strength control had no effect.");
                Debug.Log($"TF_EFFECT {id} strength={Difference(high,off):F4}");
                if (id == "crystal")
                {
                    float depth = mat.GetFloat("_Depth");
                    mat.SetFloat("_Depth",0);
                    var straight = Render(id+"-straight",mat);
                    mat.SetFloat("_Depth",depth);
                    Require(Difference(high,straight) > .01, "No screen refraction.");
                    Debug.Log($"TF_GLASS refraction={Difference(high,straight):F5}");
                    camera.GetUniversalAdditionalCameraData().requiresColorTexture = false;
                    var fallback = Render(id+"-fallback",mat);
                    Require(Difference(high,fallback) > .01, "Opaque camera texture had no effect.");
                    Debug.Log($"TF_GLASS fallback={Difference(high,fallback):F5}");
                    camera.GetUniversalAdditionalCameraData().requiresColorTexture = true;
                }
                if (id == "metal" || id == "silk" || id == "hair")
                {
                    float angle = mat.GetFloat("_Direction");
                    mat.SetFloat("_Direction",angle+90);
                    var rotated = Render(id+"-turned",mat);
                    Require(Difference(high,rotated) > .01, id + " fibre direction had no effect.");
                    mat.SetFloat("_Direction",angle);
                }
                if (id == "leather") mat.SetFloat("_Strength",.76f);
                if (id == "eye") CheckInvalidInput(source,folder,mat);
                if (id == "hair") CheckCutoutShadows(renderer,mat);
            }
            double delta = Difference(quality == TextureProfile.High ? reference : high, pixels);
            if (quality == TextureProfile.Mobile) Require(delta > .01, id + " has no mobile simplification.");
            Debug.Log($"TF_RENDER {id} {quality} delta={delta:F4}");
        }
        Object.DestroyImmediate(subject);
        Object.DestroyImmediate(mesh);
    }

    // Optional on a Mac with Android build support. Compare the compiler's
    // actual texture bindings with the textures retained by each material.
    static void CheckCompiledMaps(Material mat)
    {
        var pass = ShaderUtil.GetShaderData(mat.shader).GetSubshader(0).GetPass(0);
        string[] keywords = mat.shaderKeywords;
        if (mat.IsKeywordEnabled("_TF_HIGH"))
            keywords = keywords.Concat(new[] { "_MAIN_LIGHT_SHADOWS_CASCADE", "_ADDITIONAL_LIGHTS",
                "_ADDITIONAL_LIGHT_SHADOWS", "_SHADOWS_SOFT_HIGH", "_SCREEN_SPACE_OCCLUSION", "_LIGHT_LAYERS",
                "LIGHTMAP_ON", "DIRLIGHTMAP_COMBINED", "SHADOWS_SHADOWMASK", "_CLUSTER_LIGHT_LOOP" }).ToArray();
        var expected = mat.GetTexturePropertyNames().Where(n => mat.GetTexture(n) != null).OrderBy(n => n).ToArray();
        foreach (var platform in new[]{ShaderCompilerPlatform.Metal, ShaderCompilerPlatform.Vulkan, ShaderCompilerPlatform.GLES3x})
        {
            // Vulkan and GLES compile both stages into the vertex program.
            bool metal = platform == ShaderCompilerPlatform.Metal;
            var result = pass.CompileVariant(metal ? ShaderType.Fragment : ShaderType.Vertex, keywords, platform,
                metal ? BuildTarget.StandaloneOSX : BuildTarget.Android);
            Require(result.Success && result.ShaderData.Length > 0, platform + " compile failed: "
                + string.Join(", ", result.Messages.Select(m => m.message)));
            var actual = result.TextureBindings.Select(t => t.Name)
                .Where(n => n != null && n.EndsWith("Map", StringComparison.Ordinal)).OrderBy(n => n).ToArray();
            Require(actual.SequenceEqual(expected), platform + " shader reads " + string.Join(",",actual)
                + " but material binds " + string.Join(",",expected));
            Debug.Log($"TF_COMPILED {platform} {string.Join(" ",mat.shaderKeywords)} {actual.Length} material maps");
        }
    }

    static void CheckInvalidInput(string source, string folder, Material mat)
    {
        string incomplete = Path.Combine(lab,"incomplete");
        Directory.CreateDirectory(incomplete);
        foreach (var src in Directory.GetFiles(source))
            if (Path.GetFileName(src) != "mask.png") File.Copy(src, Path.Combine(incomplete,Path.GetFileName(src)),true);
        string manifest = Path.Combine(incomplete,"shader.json");
        var before = File.ReadAllBytes(folder+"/TextureForge.mat");
        try { TextureForgeImporter.Import(incomplete,folder,TextureProfile.Mobile); throw new Exception("Missing mask accepted."); }
        catch (FileNotFoundException e) { Require(e.FileName.EndsWith("mask.png"),"Unexpected missing file."); }
        File.WriteAllText(manifest, File.ReadAllText(manifest).Replace("mask","../mask"));
        try { TextureForgeImporter.Import(incomplete,folder,TextureProfile.Mobile); throw new Exception("Invalid channel accepted."); }
        catch (InvalidDataException) { }
        Require(before.SequenceEqual(File.ReadAllBytes(folder+"/TextureForge.mat")) && mat.IsKeywordEnabled("_TF_HIGH"),
            "Rejected input changed the existing material.");
    }

    static void CheckCutoutShadows(Renderer caster, Material mat)
    {
        var old = background.sharedMaterial;
        var receiver = new Material(Shader.Find("Universal Render Pipeline/Lit"));
        receiver.SetColor("_BaseColor", new Color(.54f,.54f,.54f));
        background.sharedMaterial = receiver;
        background.enabled = true;
        background.transform.position = new Vector3(0,0,.7f);
        key.shadows = LightShadows.Hard;
        caster.shadowCastingMode = ShadowCastingMode.ShadowsOnly;
        var strands = Render("hair-shadow",mat);
        mat.SetFloat("_Cutoff",0);
        var solid = Render("hair-shadow-solid",mat);
        mat.SetFloat("_Cutoff",.4f);
        key.shadows = LightShadows.None;
        var none = Render("hair-shadow-off",mat);
        Require(Difference(strands,solid) > .01 && Difference(strands,none) > .01, "Hair shadow ignores alpha cutout.");
        caster.shadowCastingMode = ShadowCastingMode.On;
        background.transform.position = new Vector3(0,0,2);
        background.sharedMaterial = old;
        background.enabled = false;
        Object.DestroyImmediate(receiver);
    }

    static double Difference(Color32[] a, Color32[] b)
    {
        long d = 0;
        for (int i=0; i<a.Length; i++)
            d += Math.Abs(a[i].r-b[i].r) + Math.Abs(a[i].g-b[i].g) + Math.Abs(a[i].b-b[i].b);
        return (double)d / (3 * a.Length);
    }

    static Color32[] Render(string name, Material material)
    {
        var target = RenderTexture.GetTemporary(Size, Size, 24, RenderTextureFormat.ARGB32, RenderTextureReadWrite.Default, 4);
        var previous = RenderTexture.active;
        var image = new Texture2D(Size, Size, TextureFormat.RGB24, false);
        try
        {
            camera.targetTexture = target;
            var request = new UniversalRenderPipeline.SingleCameraRequest { destination = target };
            // Warm material variants and URP camera textures before reading the frame.
            RenderPipeline.SubmitRenderRequest(camera,request);
            RenderPipeline.SubmitRenderRequest(camera,request);
            RenderTexture.active = target;
            image.ReadPixels(new Rect(0,0,Size,Size),0,0);
            image.Apply();
            if (ShaderUtil.ShaderHasError(material.shader))
                throw new Exception(string.Join("\n", ShaderUtil.GetShaderMessages(material.shader).Select(m=>m.message)));
            File.WriteAllBytes(Path.Combine(lab,"renders",name+".png"),image.EncodeToPNG());
            var pixels = image.GetPixels32();
            Require(pixels.Count(p => p.r > 245 && p.g < 10 && p.b > 245) < 20, "Error shader: "+name);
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
}
