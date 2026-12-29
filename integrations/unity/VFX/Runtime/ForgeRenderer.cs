using System;
using UnityEngine;
using UnityEngine.SceneManagement;
using Object = UnityEngine.Object;
using Brush = TextureForge.VFX.ForgeBatch.Brush;

namespace TextureForge.VFX
{
    internal sealed partial class ForgeRenderer : IDisposable
    {
        private const float Tau = Mathf.PI * 2;
        private readonly EffectData data;
        private readonly EffectRecipe recipe;
        private readonly GameObject root;
        private readonly ForgeBatch back, front, ice;
        private readonly Material backMaterial, frontMaterial, iceMaterial, shellMaterial;
        private readonly Mesh shellMesh;
        private readonly MeshRenderer shell;
        private readonly int detail, steps;
        private readonly float seed;
        private Light light;
        private SampleFrame frame;
        private float layerAlpha = 1;
        private float time, flow, spin, energy, diameter, size, scatter, pulse;

        public ForgeRenderer(GameObject owner, EffectData data)
        {
            this.data = data;
            recipe = data.Recipe;
            detail = data.Detail;
            steps = 18 + 8 * detail;
            seed = (recipe.seed % 65521) / 65521f;
            Shader layers = Load("TFVfxLayers");
            Shader facets = data.Shards.Length > 0 ? Load("TFVfxFacet") : null;
            Shader body = recipe.generator switch
            {
                "orb" => Load("TFVfxOrb"),
                "shield" => Load("TFVfxShield"),
                _ => null
            };

            // A skinned socket may include non-uniform scale, shear and negative
            // axes. Keep all geometry in world metres, independent of the rig.
            root = new GameObject("TextureForge VFX " + recipe.id)
                { layer = owner.layer, hideFlags = HideFlags.HideAndDontSave };
            if (owner.scene.IsValid() && owner.scene.isLoaded && owner.scene != root.scene)
                SceneManager.MoveGameObjectToScene(root, owner.scene);
            backMaterial = Make(layers, "Haze", 2998);
            frontMaterial = Make(layers, "Filaments", 3002);
            back = new ForgeBatch(root.transform, backMaterial, 512 + data.Motes.Length * 4);
            front = new ForgeBatch(root.transform, frontMaterial, 2048 + data.Motes.Length * 4 + data.Shards.Length * 20);
            if (facets)
            {
                iceMaterial = Make(facets, "Facets", 2997);
                ice = new ForgeBatch(root.transform, iceMaterial, 48 * data.Shards.Length);
            }
            if (body)
            {
                shellMesh = ForgeBatch.Sphere(detail);
                shellMaterial = Make(body, "Shell", 3000);
                shell = ForgeBatch.Attach(root.transform, shellMesh, shellMaterial);
            }
        }

        private static Shader Load(string name)
        {
            Shader shader = Resources.Load<Shader>(name);
            if (!shader) throw new InvalidOperationException("Missing VFX/Resources/" + name + ".shader");
            return shader;
        }

        private Material Make(Shader shader, string name, int order)
        {
            var material = new Material(shader)
                { name = name, renderQueue = order, hideFlags = HideFlags.DontSave };
            material.SetTexture("_Field", data.Field);
            material.SetColor("_Color", data.Color);
            material.SetColor("_Accent", data.Accent);
            material.SetColor("_Core", data.Core);
            material.SetFloat("_Opacity", recipe.opacity);
            material.SetFloat("_Spin", recipe.spin);
            material.SetFloat("_Pulse", recipe.pulse);
            material.SetFloat("_Seed", recipe.seed % 65521);
            material.SetFloat("_Detail", detail);
            material.SetFloat("_Turbulence", recipe.turbulence);
            if (material.HasProperty("_Speed")) material.SetFloat("_Speed", recipe.speed);
            return material;
        }

        private void UpdateMaterial(Material material)
        {
            material.SetFloat("_Clock", time);
            material.SetFloat("_Energy", energy);
            material.SetFloat("_Opacity", recipe.opacity * layerAlpha * Mathf.Min(1, frame.energy * 2));
        }

        public void Draw(SampleFrame sample, float clock, float scale, Vector3 start, Vector3 center, int layer, bool useLight, float alpha = 1, float rotation = 0)
        {
            layerAlpha = alpha;
            frame = sample;
            time = clock;
            flow = time * recipe.speed;
            spin = time * recipe.spin * Mathf.Deg2Rad;
            pulse = .5f + .5f * Mathf.Sin(time * Tau * recipe.pulse);
            energy = recipe.intensity * frame.energy;
            diameter = recipe.diameter * scale;
            size = diameter * frame.size;
            scatter = frame.scatter;

            root.transform.SetPositionAndRotation(center, Quaternion.Euler(0, rotation, 0));
            if (root.layer != layer)
            {
                root.layer = layer;
                for (int i = 0; i < root.transform.childCount; i++)
                    root.transform.GetChild(i).gameObject.layer = layer;
            }
            if (!root.activeSelf) root.SetActive(true);
            UpdateMaterial(backMaterial);
            UpdateMaterial(frontMaterial);
            if (iceMaterial) UpdateMaterial(iceMaterial);
            if (shell)
            {
                UpdateMaterial(shellMaterial);
                float body = 1 - Mathf.SmoothStep(0, 1, Mathf.InverseLerp(.08f, .73f, scatter));
                shell.enabled = body > .001f;
                shell.transform.localScale = Vector3.one * (size * body);
                shellMaterial.SetFloat("_Opacity", recipe.opacity * layerAlpha * body * Mathf.Min(1, frame.energy * 2));
                // Leave the impact flash visible through the dissolving shell.
                if (shellMaterial.HasProperty("_DepthWrite"))
                    shellMaterial.SetFloat("_DepthWrite", scatter > 0 || recipe.opacity * layerAlpha < .1f ? 0 : 1);
            }
            switch (recipe.generator)
            {
                case "orb": Orb(); break;
                case "fire": Fire(); break;
                case "frost": Frost(); break;
                case "lightning": Lightning(); break;
                case "vortex": Vortex(); break;
                case "smoke": Smoke(); break;
                case "aura": Aura(); break;
                case "shield": Shield(); break;
                case "portal": Portal(); break;
                case "impact": Impact(); break;
            }
            if (ice != null && recipe.generator != "orb" && recipe.generator != "frost") Crystals(false);
            Vector3 path = center - start;
            if (frame.travel > 0 && scatter < .65f) Wake(path);
            if (scatter > 0) Shock();
            float extent = diameter * (3 + 2.5f * recipe.spread);
            ice?.Flush(extent);
            back.Flush(extent);
            front.Flush(extent + path.magnitude);
            Lighting(useLight, scale);
        }

        private void Lighting(bool enabled, float scale)
        {
            if (!enabled || recipe.lightRadius <= 0)
            {
                if (light) light.enabled = false;
                return;
            }
            if (!light)
            {
                light = root.AddComponent<Light>();
                light.type = LightType.Point;
                light.shadows = LightShadows.None;
                light.color = Color.Lerp(data.Color, data.Accent, .42f);
            }
            float radius = recipe.lightRadius * scale;
            light.enabled = true;
            light.range = radius;
            light.intensity = radius * radius * energy * layerAlpha * recipe.opacity * (.17f + .035f * pulse);
        }

        private static Vector3 Radial(float angle) => new Vector3(Mathf.Cos(angle), 0, Mathf.Sin(angle));
        private static float Fract(float x) => x - Mathf.Floor(x);
        private static Vector4 Tint(float color, float core, float accent, float opacity)
            => new Vector4(color, core, accent, opacity);

        public void Hide()
        {
            if (root && root.activeSelf) root.SetActive(false);
        }

        public void Dispose()
        {
            Hide();
            Destroy(root);
            ice?.Dispose();
            back.Dispose();
            front.Dispose();
            Destroy(shellMesh);
            Destroy(shellMaterial);
            Destroy(iceMaterial);
            Destroy(backMaterial);
            Destroy(frontMaterial);
        }

        internal static void Destroy(Object item)
        {
            if (!item) return;
            if (Application.isPlaying) Object.Destroy(item);
            else Object.DestroyImmediate(item);
        }
    }
}
