using System;
using UnityEngine;

namespace TextureForge.VFX
{
    public enum ForgeStage
    {
        Appear, Charge, Hold, Release, Flight, Impact, Residue, Fade
    }

    // The exported values remain in metres, seconds and sRGB. Parse only on
    // configuration, never while sampling a replay or updating a held effect.
#pragma warning disable CS0649
    [Serializable]
    internal sealed class EffectRecipe
    {
        public int version, seed, particles, shards;
        public string id, generator, quality, binding, color, core, accent;
        public float diameter, lift, opacity, intensity, spin, pulse, mist, lightRadius, speed, spread, turbulence;
        public Durations timeline;

        [Serializable]
        public sealed class Durations
        {
            public double appear, charge, hold, release, flight, impact, residue, fade;
        }
    }

    [Serializable]
    internal struct Mote
    {
        public float phase, radius, height, size, rate, tilt;
    }

    [Serializable]
    internal sealed class Distribution
    {
        public Mote[] particles, shards;
    }

    [Serializable]
    internal struct SampleFrame
    {
        public int stage;
        public float time, progress, size, energy, travel, scatter;
    }

    [Serializable]
    internal sealed class Playback
    {
        public SampleFrame[] frames;
    }
#pragma warning restore CS0649

    internal sealed class EffectData
    {
        public readonly EffectRecipe Recipe;
        public readonly Texture2D Field;
        public readonly Mote[] Motes, Shards;
        public readonly Color Color, Core, Accent;
        public readonly int Detail;
        public readonly float[] Boundaries;
        public float Duration => frames[frames.Length - 1].time;
        private readonly SampleFrame[] frames;

        public EffectData(TextAsset effect, Texture2D field, TextAsset particles, TextAsset timeline)
        {
            Check(effect && field && particles && timeline,
                "Keep effect.json, field.png, particles.json and timeline.json together.");
            Recipe = JsonUtility.FromJson<EffectRecipe>(effect.text);
            Check(Recipe != null && Recipe.version == 1 && Recipe.timeline != null, "Unknown effect.json format.");
            Check(!string.IsNullOrEmpty(Recipe.id) && Recipe.id.Length <= 64, "Invalid effect id.");
            foreach (char c in Recipe.id)
                Check(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_', "Invalid effect id.");
            Check(Recipe.generator is "orb" or "fire" or "frost" or "lightning" or "vortex" or
                "smoke" or "aura" or "shield" or "portal" or "impact", "Unknown VFX generator.");
            Check(Recipe.binding is "palm" or "weapon" or "body" or "world", "Unknown VFX binding.");
            Detail = Recipe.quality switch
            {
                "mobile" => 0, "low" => 1, "medium" => 2, "high" => 3, "cinematic" => 4,
                _ => throw new ArgumentException("Unknown VFX quality.")
            };
            Check(Within(Recipe.diameter, .02f, 8) && Within(Recipe.lift, -2, 4)
                && Within(Recipe.intensity, 0, 6) && Within(Recipe.opacity, 0, 1)
                && Within(Recipe.spin, -720, 720) && Within(Recipe.pulse, 0, 10)
                && Within(Recipe.lightRadius, 0, 10) && Within(Recipe.mist, 0, 1)
                && Within(Recipe.speed, .01f, 8) && Within(Recipe.spread, .01f, 5)
                && Within(Recipe.turbulence, 0, 2) && Recipe.seed >= 0
                && Within(Recipe.particles, 0, 512) && Within(Recipe.shards, 0, 64),
                "Invalid VFX controls. Validate the recipe and export again.");
            Field = field;
            Color = ParseColor(Recipe.color);
            Accent = ParseColor(Recipe.accent);
            Core = ParseColor(Recipe.core);
            var distribution = JsonUtility.FromJson<Distribution>(particles.text);
            Motes = distribution?.particles;
            Shards = distribution?.shards;
            CheckMotes(Motes, 512);
            CheckMotes(Shards, 64);

            var t = Recipe.timeline;
            double[] lengths = { t.appear, t.charge, t.hold, t.release, t.flight, t.impact, t.residue, t.fade };
            Boundaries = new float[9];
            double end = 0;
            for (int i = 0; i < lengths.Length; i++)
            {
                Check(lengths[i] >= 0 && lengths[i] <= 30, "Invalid stage duration.");
                end += lengths[i];
                Boundaries[i + 1] = (float)end;
            }
            frames = JsonUtility.FromJson<Playback>(timeline.text)?.frames;
            Check(frames != null && frames.Length >= 2 && frames.Length <= 14416 && frames[0].time == 0
                && Duration > 0 && Mathf.Abs(Duration - Boundaries[8]) < .001f,
                "Timeline duration does not match effect.json.");
            float previous = -1;
            foreach (var f in frames)
            {
                Check(f.time > previous && Within(f.stage, 0, 7) && Within(f.progress, 0, 1)
                    && Within(f.size, 0, 2) && Within(f.energy, 0, 2)
                    && Within(f.travel, 0, 1) && Within(f.scatter, 0, 1), "Invalid timeline frame.");
                previous = f.time;
            }
        }

        private static bool Within(float value, float min, float max) => value >= min && value <= max;

        private static void Check(bool valid, string message)
        {
            if (!valid) throw new ArgumentException(message);
        }

        private static Color ParseColor(string source)
        {
            if (source == null || source.Length != 7 || source[0] != '#' ||
                !ColorUtility.TryParseHtmlString(source, out Color color))
                throw new ArgumentException("Expected an sRGB #RRGGBB color in effect.json.");
            return color;
        }

        private static void CheckMotes(Mote[] values, int limit)
        {
            Check(values != null && values.Length <= limit, "Invalid particle array.");
            foreach (var m in values)
                Check(Within(m.phase, 0, 1) && Within(m.radius, 0, 1) && Within(m.height, -1, 1)
                    && Within(m.size, .4f, 1.6f) && Within(m.rate, .4f, 1.6f) && Within(m.tilt, -1, 1),
                    "Invalid particles.json entry.");
        }

        public SampleFrame At(float seconds)
        {
            int lo = 0, hi = frames.Length - 1;
            if (seconds >= Duration) return frames[hi];
            while (hi > lo + 1)
            {
                int mid = (lo + hi) >> 1;
                if (frames[mid].time > seconds) hi = mid;
                else lo = mid;
            }
            SampleFrame a = frames[lo], b = frames[hi];
            float t = (seconds - a.time) / (b.time - a.time);
            a.size = Mathf.LerpUnclamped(a.size, b.size, t);
            a.energy = Mathf.LerpUnclamped(a.energy, b.energy, t);
            a.travel = Mathf.LerpUnclamped(a.travel, b.travel, t);
            a.scatter = Mathf.LerpUnclamped(a.scatter, b.scatter, t);
            a.time = seconds;
            // Resolve stage boundaries between exported samples, including zero-length stages.
            int stage = 0;
            while (stage < 7 && seconds >= Boundaries[stage + 1]) stage++;
            a.stage = stage;
            a.progress = Mathf.InverseLerp(Boundaries[stage], Boundaries[stage + 1], seconds);
            return a;
        }
    }
}
