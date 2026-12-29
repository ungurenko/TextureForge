// Copy into an Editor folder. Requires Unity URP 17.x.
using System;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.Rendering;
using Object = UnityEngine.Object;

namespace TextureForgeIntegration
{
    public enum TextureProfile { Cinematic, High, Medium, Low, Mobile }

    public static class TextureForgeImporter
    {
        static readonly string[] Channels = {
            "basecolor", "normal", "roughness", "metallic", "height", "ao", "emission", "opacity", "metallic_smoothness"
        };

        // These are data contracts for JsonUtility. A user export can only select a
        // profile that exists in the catalog installed alongside the project shader.
#pragma warning disable 0649
        [Serializable] sealed class Catalog
        {
            public int version;
            public string[] common, high_only, skip_low;
            public Profile[] profiles;
        }

        [Serializable] sealed class Profile
        {
            public string id, surface;
            public string[] extra;
        }

        [Serializable] sealed class Binding
        {
            public int version;
            public string id, normal;
            public int rotation;
            public string[] maps;
            [NonSerialized] public Shader shader;
            [NonSerialized] public string surface;
            public string Keyword => "_TF_" + id.ToUpperInvariant();
        }
#pragma warning restore 0649

        static string Property(string channel) => channel switch
        {
            "basecolor" => "_BaseMap",
            "normal" => "_BumpMap",
            "metallic_smoothness" => "_MetallicGlossMap",
            "ao" => "_OcclusionMap",
            "emission" => "_EmissionMap",
            "height" => "_ParallaxMap",
            "mask" => "_MaskMap",
            "thickness" => "_ThicknessMap",
            "subsurface" => "_SubsurfaceMap",
            "anisotropy" => "_AnisotropyMap",
            "flow" => "_FlowMap",
            "cavity" => "_CavityMap",
            _ => throw new InvalidDataException("Unsupported TextureForge channel: " + channel)
        };

        static Binding ReadBinding(string source, TextureProfile profile)
        {
            string path = Path.Combine(source, "shader.json");
            if (!File.Exists(path)) return null;
            Shader shader = Shader.Find("TextureForge/Surface");
            if (shader == null || !shader.isSupported || ShaderUtil.ShaderHasError(shader))
                throw new InvalidOperationException("Install the complete TextureForge Shaders folder under Assets (outside Editor). URP 17 is required.");
            string shaderPath = AssetDatabase.GetAssetPath(shader);
            string catalogPath = shaderPath.Substring(0, shaderPath.LastIndexOf('/') + 1) + "TextureForgeProfiles.json";
            var asset = AssetDatabase.LoadAssetAtPath<TextAsset>(catalogPath);
            if (asset == null) throw new FileNotFoundException("Missing TextureForge shader catalog.", catalogPath);
            Catalog catalog = JsonUtility.FromJson<Catalog>(asset.text);
            Binding binding = JsonUtility.FromJson<Binding>(File.ReadAllText(path));
            if (catalog?.version != 1 || catalog.common == null || catalog.high_only == null || catalog.skip_low == null
                || binding?.version != 1 || string.IsNullOrEmpty(binding.id)
                || (binding.normal != "gl" && binding.normal != "dx")
                || binding.rotation < 0 || binding.rotation > 270 || binding.rotation % 90 != 0)
                throw new InvalidDataException("Invalid or incompatible TextureForge shader.json.");
            Profile spec = catalog.profiles?.FirstOrDefault(p => p.id == binding.id);
            bool flow = (binding.id == "hair" || binding.id == "metal" || binding.id == "silk") && binding.maps?.LastOrDefault() == "flow";
            if (spec?.extra == null || !shader.keywordSpace.FindKeyword(binding.Keyword).isValid
                || binding.maps == null || !catalog.common.Concat(spec.extra).Concat(flow ? new[] { "flow" } : Array.Empty<string>()).SequenceEqual(binding.maps))
                throw new InvalidDataException("Unknown TextureForge shader profile or mismatched maps: " + binding.id);
            foreach (string channel in binding.maps)
            {
                if (shader.FindPropertyIndex(Property(channel)) < 0)
                    throw new InvalidDataException("Shader is missing a property for " + channel);
                string png = Path.Combine(source, channel + ".png");
                if (!File.Exists(png)) throw new FileNotFoundException(binding.id + " requires " + channel + ".png", png);
            }
            // All tiers can use the same export. Do not retain references to
            // maps that the selected shader variant never samples.
            string tier = Tier(profile);
            bool Matches(string[] rules, string channel) => rules.Contains(channel) || rules.Contains(binding.id + "." + channel);
            binding.maps = binding.maps.Where(channel =>
                (tier == "_TF_HIGH" || !Matches(catalog.high_only, channel)) &&
                (tier != "_TF_LOW" || !Matches(catalog.skip_low, channel))).ToArray();
            binding.shader = shader;
            binding.surface = spec.surface;
            return binding;
        }

        static string Tier(TextureProfile profile) => profile switch
        {
            TextureProfile.Cinematic or TextureProfile.High => "_TF_HIGH",
            TextureProfile.Medium => "",
            _ => "_TF_LOW"
        };

        static Material CreateSpecialized(Binding binding, TextureProfile profile, string folder)
        {
            var material = new Material(binding.shader) { name = "TextureForge" };
            material.EnableKeyword(binding.Keyword);
            if (Tier(profile) != "") material.EnableKeyword(Tier(profile));
            bool flow = binding.maps.Contains("flow");
            material.SetFloat("_UseFlow", flow ? 1 : 0);
            material.SetFloat("_Direction", flow ? 0 : binding.rotation);
            if (binding.id == "crystal") material.SetFloat("_Depth", .085f);
            foreach (string channel in binding.maps)
            {
                string path = folder + "/" + channel + ".png";
                var texture = AssetDatabase.LoadAssetAtPath<Texture2D>(path);
                if (texture == null) throw new InvalidDataException("Cannot load " + path);
                material.SetTexture(Property(channel), texture);
            }
            if (binding.surface == "transparent")
            {
                material.SetOverrideTag("RenderType", "Transparent");
                material.renderQueue = (int)RenderQueue.Transparent;
                material.SetFloat("_SrcBlend", (float)BlendMode.SrcAlpha);
                material.SetFloat("_DstBlend", (float)BlendMode.OneMinusSrcAlpha);
                material.SetFloat("_ZWrite", 0);
                material.SetShaderPassEnabled("ShadowCaster", false);
                material.SetShaderPassEnabled("DepthOnly", false);
                material.SetShaderPassEnabled("DepthNormalsOnly", false);
            }
            else if (binding.surface == "cutout")
            {
                material.SetOverrideTag("RenderType", "TransparentCutout");
                material.renderQueue = (int)RenderQueue.AlphaTest;
                material.SetFloat("_Cull", (float)CullMode.Off);
                material.SetFloat("_AlphaToMask", 1);
                material.SetFloat("_Cutoff", binding.id == "fur" ? .19f : .4f);
            }
            // Replace generated maps on reimport, keeping artist adjustments
            // only when the previous material uses this same response.
            var previous = AssetDatabase.LoadAssetAtPath<Material>(folder + "/TextureForge.mat");
            if (previous != null && previous.shader == binding.shader && previous.IsKeywordEnabled(binding.Keyword))
            {
                foreach (string key in new[] { "_Strength", "_Speed", "_Depth", "_Cutoff" })
                    material.SetFloat(key, previous.GetFloat(key));
                material.SetColor("_BaseColor", previous.GetColor("_BaseColor"));
                material.SetColor("_EffectColor", previous.GetColor("_EffectColor"));
                material.SetTextureScale("_BaseMap", previous.GetTextureScale("_BaseMap"));
                material.SetTextureOffset("_BaseMap", previous.GetTextureOffset("_BaseMap"));
            }
            return material;
        }

        internal static void CheckSource(string source, TextureProfile profile)
        {
            if (!File.Exists(Path.Combine(source, "basecolor.png")) || !File.Exists(Path.Combine(source, "recipe.json")))
                throw new InvalidDataException("Incomplete Studio part: " + source);
            ReadBinding(source, profile);
        }

        static string ProjectRoot => Directory.GetParent(Application.dataPath).FullName;

        // The destination is an Assets-relative folder. Existing files are replaced in place,
        // leaving their .meta files and GUIDs intact. Source is a generated TextureForge folder.
        public static Material Import(string sourceDirectory, string assetFolder, TextureProfile profile)
        {
            if (!Directory.Exists(sourceDirectory)) throw new DirectoryNotFoundException(sourceDirectory);
            if (string.IsNullOrEmpty(assetFolder) || !assetFolder.StartsWith("Assets/", StringComparison.Ordinal)
                || assetFolder.Split('/').Any(s => s == ".." || s == "." || s.Length == 0)
                || assetFolder.Contains("\\")) throw new ArgumentException("Use an Assets-relative destination folder.");
            string fullFolder = Path.GetFullPath(Path.Combine(ProjectRoot, assetFolder));
            if (!fullFolder.StartsWith(Path.GetFullPath(Application.dataPath) + Path.DirectorySeparatorChar, StringComparison.Ordinal))
                throw new ArgumentException("Destination must be under Assets.");
            if (!File.Exists(Path.Combine(sourceDirectory, "basecolor.png")))
                throw new FileNotFoundException("TextureForge basecolor.png is required.");
            Binding binding = ReadBinding(sourceDirectory, profile);
            Directory.CreateDirectory(fullFolder);
            AssetDatabase.Refresh(ImportAssetOptions.ForceSynchronousImport);
            foreach (string channel in binding?.maps ?? Channels)
            {
                string src = Path.Combine(sourceDirectory, channel + ".png");
                if (channel == "mask" && File.Exists(Path.Combine(sourceDirectory, "shader_mask.png")))
                    src = Path.Combine(sourceDirectory, "shader_mask.png");
                if (!File.Exists(src)) continue;
                string dest = Path.Combine(fullFolder, channel + ".png");
                if (Path.GetFullPath(src) != Path.GetFullPath(dest)) File.Copy(src, dest, true);
                string path = assetFolder + "/" + channel + ".png";
                AssetDatabase.ImportAsset(path, ImportAssetOptions.ForceSynchronousImport | ImportAssetOptions.ForceUpdate);
                Configure(path, channel, profile, binding?.normal == "dx", binding?.surface == "cutout");
            }

            if (binding != null)
                return SaveMaterial(assetFolder, CreateSpecialized(binding, profile, assetFolder));

            string ChannelPath(string channel) => assetFolder + "/" + channel + ".png";
            bool Has(string channel) => File.Exists(Path.Combine(sourceDirectory, channel + ".png"));
            Texture2D Load(string channel) => AssetDatabase.LoadAssetAtPath<Texture2D>(ChannelPath(channel));

            // URP Lit reads metallic from R and smoothness from A. Pack if the CLI did not
            // supply a packed map. The original source channels remain available for editing.
            Texture2D metalSmooth = null;
            if (Has("metallic_smoothness")) metalSmooth = Load("metallic_smoothness");
            else if (Has("metallic") || Has("roughness"))
            {
                using (var metal = Read(sourceDirectory, "metallic"))
                using (var rough = Read(sourceDirectory, "roughness"))
                {
                    int w = Math.Max(metal.Width, rough.Width), h = Math.Max(metal.Height, rough.Height);
                    var pixels = new Color32[w * h];
                    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++)
                    {
                        byte m = metal.Sample(x, y, w, h, 0), r = rough.Sample(x, y, w, h, 128);
                        pixels[y * w + x] = new Color32(m, 0, 0, (byte)(255 - r));
                    }
                    metalSmooth = SavePacked(assetFolder, "packed_metallic_smoothness", w, h, pixels, profile, "data");
                }
            }

            Texture2D baseMap = Load("basecolor");
            bool transparent = false;
            using (var color = Read(sourceDirectory, "basecolor"))
            using (var opacity = Read(sourceDirectory, "opacity"))
            {
                int w = Math.Max(color.Width, opacity.Width), h = Math.Max(color.Height, opacity.Height);
                var pixels = new Color32[w * h];
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++)
                {
                    Color32 c = color.Pixel(x, y, w, h);
                    // TextureForge basecolor already contains opacity; the separate map is authoritative.
                    if (opacity.Width > 0) c.a = opacity.Sample(x, y, w, h, 255);
                    pixels[y * w + x] = c;
                    transparent |= c.a < 250;
                }
                if (Has("opacity")) baseMap = SavePacked(assetFolder, "packed_basecolor_opacity", w, h, pixels, profile, "basecolor");
            }

            Texture2D occlusion = null;
            if (Has("ao"))
            {
                using (var ao = Read(sourceDirectory, "ao"))
                {
                    var pixels = new Color32[ao.Width * ao.Height];
                    for (int y = 0; y < ao.Height; y++) for (int x = 0; x < ao.Width; x++)
                    {
                        byte a = ao.Sample(x, y, ao.Width, ao.Height, 255);
                        pixels[y * ao.Width + x] = new Color32(a, a, a, 255);
                    }
                    occlusion = SavePacked(assetFolder, "packed_occlusion", ao.Width, ao.Height, pixels, profile, "data");
                }
            }

            Shader shader = Shader.Find("Universal Render Pipeline/Lit");
            if (shader == null) throw new InvalidOperationException("URP Lit shader is unavailable.");
            var fresh = new Material(shader) { name = "TextureForge" };
            fresh.SetColor("_BaseColor", Color.white);
            fresh.SetTexture("_BaseMap", baseMap);
            if (metalSmooth != null)
            {
                fresh.SetTexture("_MetallicGlossMap", metalSmooth);
                fresh.SetFloat("_Metallic", 1); fresh.SetFloat("_Smoothness", 1);
                fresh.EnableKeyword("_METALLICSPECGLOSSMAP");
            }
            if (Has("normal"))
            {
                fresh.SetTexture("_BumpMap", Load("normal"));
                fresh.SetFloat("_BumpScale", 1); fresh.EnableKeyword("_NORMALMAP");
            }
            if (occlusion != null)
            {
                fresh.SetTexture("_OcclusionMap", occlusion);
                fresh.SetFloat("_OcclusionStrength", 1); fresh.EnableKeyword("_OCCLUSIONMAP");
            }
            if (Has("height"))
            {
                if (!fresh.HasProperty("_ParallaxMap")) throw new InvalidOperationException("URP Lit has no parallax map.");
                fresh.SetTexture("_ParallaxMap", Load("height"));
                fresh.SetFloat("_Parallax", .02f); fresh.EnableKeyword("_PARALLAXMAP");
            }
            if (Has("emission"))
            {
                fresh.SetTexture("_EmissionMap", Load("emission"));
                fresh.SetColor("_EmissionColor", Color.white); fresh.EnableKeyword("_EMISSION");
            }
            if (transparent)
            {
                fresh.SetFloat("_Surface", 1); fresh.SetFloat("_Blend", 0);
                fresh.SetFloat("_SrcBlend", (float)BlendMode.SrcAlpha);
                fresh.SetFloat("_DstBlend", (float)BlendMode.OneMinusSrcAlpha);
                fresh.SetFloat("_ZWrite", 0); fresh.EnableKeyword("_SURFACE_TYPE_TRANSPARENT");
                fresh.SetOverrideTag("RenderType", "Transparent"); fresh.renderQueue = (int)RenderQueue.Transparent;
            }
            return SaveMaterial(assetFolder, fresh);
        }

        static Material SaveMaterial(string assetFolder, Material fresh)
        {
            string materialPath = assetFolder + "/TextureForge.mat";
            var existing = AssetDatabase.LoadAssetAtPath<Material>(materialPath);
            if (existing == null) { AssetDatabase.CreateAsset(fresh, materialPath); existing = fresh; }
            else { EditorUtility.CopySerialized(fresh, existing); Object.DestroyImmediate(fresh); EditorUtility.SetDirty(existing); }
            AssetDatabase.SaveAssets();
            return existing;
        }

        static void Configure(string path, string channel, TextureProfile profile, bool flipGreen = false, bool card = false)
        {
            var importer = AssetImporter.GetAtPath(path) as TextureImporter;
            if (importer == null) throw new InvalidOperationException("No texture importer for " + path);
            int maxSize = profile == TextureProfile.Cinematic ? 8192 : profile == TextureProfile.High ? 4096
                : profile == TextureProfile.Medium ? 2048 : profile == TextureProfile.Low ? 1024 : 1024;
            importer.textureType = channel == "normal" ? TextureImporterType.NormalMap : TextureImporterType.Default;
            importer.sRGBTexture = channel == "basecolor" || channel == "emission";
            importer.alphaSource = TextureImporterAlphaSource.FromInput;
            if (channel == "normal") importer.flipGreenChannel = flipGreen;
            // URP Lit samples the green channel for parallax; TextureForge height is grayscale.
            if (channel == "height") importer.swizzleG = TextureImporterSwizzle.R;
            importer.mipmapEnabled = true; importer.isReadable = false;
            importer.wrapMode = card ? TextureWrapMode.Clamp : TextureWrapMode.Repeat;
            importer.alphaIsTransparency = card && channel == "basecolor";
            importer.mipMapsPreserveCoverage = card && channel == "basecolor";
            if (importer.mipMapsPreserveCoverage) importer.alphaTestReferenceValue = .35f;
            importer.maxTextureSize = maxSize;
            importer.textureCompression = channel == "height" && profile == TextureProfile.Cinematic
                ? TextureImporterCompression.Uncompressed : profile == TextureProfile.Cinematic
                ? TextureImporterCompression.CompressedHQ : TextureImporterCompression.Compressed;
            if (channel == "height")
            {
                var desktop = importer.GetPlatformTextureSettings("Standalone");
                desktop.name = "Standalone"; desktop.overridden = true; desktop.maxTextureSize = maxSize;
                // R16 has no green channel. Keep all 16 bits in RGBA64 for Cinematic;
                // BC7 retains green on the other desktop profiles.
                desktop.format = profile == TextureProfile.Cinematic ? TextureImporterFormat.RGBA64 : TextureImporterFormat.BC7;
                importer.SetPlatformTextureSettings(desktop);
            }
            else importer.ClearPlatformTextureSettings("Standalone");
            foreach (string platform in new[] { "Android", "iPhone" })
            {
                var settings = importer.GetPlatformTextureSettings(platform);
                settings.name = platform; settings.overridden = true;
                settings.maxTextureSize = Math.Min(maxSize, profile == TextureProfile.Mobile ? 1024 : 2048);
                settings.format = profile == TextureProfile.Cinematic ? TextureImporterFormat.ASTC_4x4
                    : profile == TextureProfile.Mobile || profile == TextureProfile.Low ? TextureImporterFormat.ASTC_8x8
                    : TextureImporterFormat.ASTC_6x6;
                importer.SetPlatformTextureSettings(settings);
            }
            importer.SaveAndReimport();
        }

        internal static void Verify(string folder, string source, TextureProfile profile, Material material)
        {
            Binding binding = ReadBinding(source, profile);
            int maxSize = profile == TextureProfile.Cinematic ? 8192 : profile == TextureProfile.High ? 4096
                : profile == TextureProfile.Medium ? 2048 : 1024;
            if (binding != null && (material == null || material.shader != binding.shader
                || !material.IsKeywordEnabled(binding.Keyword)
                || material.IsKeywordEnabled("_TF_HIGH") != (Tier(profile) == "_TF_HIGH")
                || material.IsKeywordEnabled("_TF_LOW") != (Tier(profile) == "_TF_LOW")))
                throw new InvalidOperationException("Incorrect TextureForge shader or quality level.");
            foreach (string channel in binding?.maps ?? Channels)
            {
                if (!File.Exists(Path.Combine(source, channel + ".png"))) continue;
                string path = folder + "/" + channel + ".png";
                var importer = AssetImporter.GetAtPath(path) as TextureImporter;
                if (importer == null || !importer.mipmapEnabled || importer.isReadable || importer.maxTextureSize != maxSize
                    || importer.sRGBTexture != (channel == "basecolor" || channel == "emission")
                    || (channel == "normal" && importer.textureType != TextureImporterType.NormalMap)
                    || !importer.GetPlatformTextureSettings("Android").overridden
                    || !importer.GetPlatformTextureSettings("iPhone").overridden)
                    throw new InvalidOperationException("Invalid import settings: " + path);
                if (binding != null && (material.GetTexture(Property(channel)) == null
                    || AssetDatabase.GetAssetPath(material.GetTexture(Property(channel))) != path
                    || (channel == "normal" && importer.flipGreenChannel != (binding.normal == "dx"))))
                    throw new InvalidOperationException("Invalid shader texture binding: " + path);
                if (channel == "height" && profile == TextureProfile.Cinematic)
                {
                    var desktop = importer.GetPlatformTextureSettings("Standalone");
                    if (!desktop.overridden || desktop.format != TextureImporterFormat.RGBA64)
                        throw new InvalidOperationException("Cinematic height must use RGBA64 on desktop.");
                    var texture = AssetDatabase.LoadAssetAtPath<Texture2D>(path);
                    if (EditorUserBuildSettings.activeBuildTarget == BuildTarget.StandaloneOSX
                        && texture != null && texture.format != TextureFormat.RGBA64)
                        throw new InvalidOperationException("Cinematic height imported as " + texture.format + " instead of RGBA64.");
                }
                if (channel == "height" && importer.swizzleG != TextureImporterSwizzle.R)
                    throw new InvalidOperationException("URP height must sample red in its green channel.");
            }
            if (binding != null) return;
            if (material == null || material.GetTexture("_BaseMap") == null
                || (File.Exists(Path.Combine(source, "normal.png")) && material.GetTexture("_BumpMap") == null)
                || (File.Exists(Path.Combine(source, "height.png")) && material.GetTexture("_ParallaxMap") == null)
                || (File.Exists(Path.Combine(source, "ao.png")) && material.GetTexture("_OcclusionMap") == null)
                || (File.Exists(Path.Combine(source, "emission.png")) && material.GetTexture("_EmissionMap") == null)
                || (File.Exists(Path.Combine(source, "metallic_smoothness.png")) && material.GetTexture("_MetallicGlossMap") == null))
                throw new InvalidOperationException("Material is missing texture references.");
            if (File.Exists(Path.Combine(source, "height.png")))
                VerifyHeightChannels(material.GetTexture("_ParallaxMap"), profile);
        }

        // Check the values that the shader actually samples, including importer swizzles.
        static void VerifyHeightChannels(Texture texture, TextureProfile profile)
        {
            var previous = RenderTexture.active;
            var target = RenderTexture.GetTemporary(16, 16, 0, RenderTextureFormat.ARGBFloat, RenderTextureReadWrite.Linear);
            var pixels = new Texture2D(16, 16, TextureFormat.RGBAFloat, false, true);
            try
            {
                Graphics.Blit(texture, target);
                RenderTexture.active = target;
                pixels.ReadPixels(new Rect(0, 0, 16, 16), 0, 0); pixels.Apply();
                float tolerance = profile == TextureProfile.Cinematic ? .0001f : .08f;
                foreach (Color c in pixels.GetPixels())
                    if (Mathf.Abs(c.r - c.g) > tolerance)
                        throw new InvalidOperationException("URP height green channel differs from the source red channel: " + c);
            }
            finally
            {
                RenderTexture.active = previous;
                RenderTexture.ReleaseTemporary(target);
                Object.DestroyImmediate(pixels);
            }
        }

        sealed class Raw : IDisposable
        {
            public int Width, Height;
            Color32[] pixels;
            public Raw(string path)
            {
                if (!File.Exists(path)) return;
                var image = new Texture2D(2, 2, TextureFormat.RGBA32, false, true);
                try
                {
                    if (!ImageConversion.LoadImage(image, File.ReadAllBytes(path))) throw new InvalidDataException(path);
                    Width = image.width; Height = image.height; pixels = image.GetPixels32();
                }
                finally { Object.DestroyImmediate(image); }
            }
            public Color32 Pixel(int x, int y, int w, int h)
            {
                if (pixels == null) return new Color32(255, 255, 255, 255);
                return pixels[Math.Min(Height - 1, y * Height / h) * Width + Math.Min(Width - 1, x * Width / w)];
            }
            public byte Sample(int x, int y, int w, int h, byte fallback) => pixels == null ? fallback : Pixel(x, y, w, h).r;
            public void Dispose() { pixels = null; }
        }

        static Raw Read(string dir, string channel) => new Raw(Path.Combine(dir, channel + ".png"));

        static Texture2D SavePacked(string folder, string name, int w, int h, Color32[] pixels, TextureProfile profile, string kind)
        {
            var tex = new Texture2D(w, h, TextureFormat.RGBA32, false, true);
            try
            {
                tex.SetPixels32(pixels); tex.Apply();
                File.WriteAllBytes(Path.Combine(ProjectRoot, folder, name + ".png"), tex.EncodeToPNG());
            }
            finally { Object.DestroyImmediate(tex); }
            string path = folder + "/" + name + ".png";
            AssetDatabase.ImportAsset(path, ImportAssetOptions.ForceSynchronousImport | ImportAssetOptions.ForceUpdate);
            Configure(path, kind, profile);
            return AssetDatabase.LoadAssetAtPath<Texture2D>(path);
        }

        [MenuItem("Tools/TextureForge/Import/Cinematic")] static void Cinematic() => ImportFromMenu(TextureProfile.Cinematic);
        [MenuItem("Tools/TextureForge/Import/High")] static void High() => ImportFromMenu(TextureProfile.High);
        [MenuItem("Tools/TextureForge/Import/Medium")] static void Medium() => ImportFromMenu(TextureProfile.Medium);
        [MenuItem("Tools/TextureForge/Import/Low")] static void Low() => ImportFromMenu(TextureProfile.Low);
        [MenuItem("Tools/TextureForge/Import/Mobile")] static void Mobile() => ImportFromMenu(TextureProfile.Mobile);

        static void ImportFromMenu(TextureProfile profile)
        {
            string source = EditorUtility.OpenFolderPanel("TextureForge source folder", "", "");
            if (string.IsNullOrEmpty(source)) return;
            string target = EditorUtility.SaveFolderPanel("Destination inside Assets", Application.dataPath, "");
            if (string.IsNullOrEmpty(target)) return;
            string root = Path.GetFullPath(Application.dataPath) + Path.DirectorySeparatorChar;
            target = Path.GetFullPath(target);
            if (!target.StartsWith(root, StringComparison.Ordinal)) throw new ArgumentException("Select a folder inside Assets.");
            Import(source, "Assets/" + target.Substring(root.Length).Replace('\\', '/'), profile);
        }
    }
}
