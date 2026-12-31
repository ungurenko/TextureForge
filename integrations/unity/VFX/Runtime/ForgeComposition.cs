using System;
using System.Collections.Generic;
using UnityEngine;

namespace TextureForge.VFX
{
    // One exported composition, sampled from the host's clock or played independently.
    [ExecuteAlways, DisallowMultipleComponent, AddComponentMenu("TextureForge/VFX/Forge Composition")]
    public sealed class ForgeComposition : MonoBehaviour
    {
        [Serializable]
        public sealed class Bundle
        {
            public string id;
            public TextAsset effect, particles, timeline;
            public Texture2D field;
        }

        [Serializable]
        public struct Frame
        {
            public float x, y, z, travel, scale, alpha, spin;

            internal static Frame Mix(Frame a, Frame b, float f) => new Frame {
                x = Mathf.Lerp(a.x,b.x,f), y = Mathf.Lerp(a.y,b.y,f), z = Mathf.Lerp(a.z,b.z,f),
                travel = Mathf.Lerp(a.travel,b.travel,f), scale = Mathf.Lerp(a.scale,b.scale,f),
                alpha = Mathf.Lerp(a.alpha,b.alpha,f), spin = Mathf.Lerp(a.spin,b.spin,f)
            };

            internal Vector3 Point(Vector3 origin, Vector3 target) =>
                Vector3.Lerp(origin, target, travel) + new Vector3(x,y,z);
        }

#pragma warning disable CS0649
        [Serializable]
        internal sealed class Clip
        {
            public string id, name, shape, preset, anchor, color;
            public float start, duration;
            public int count, seed;
            public Frame[] frames;
            [NonSerialized] public Color tint;
            [NonSerialized] public EffectData effect;
            [NonSerialized] public ForgeRenderer renderer;

            public Frame At(float u)
            {
                float t = Mathf.Clamp01(u) * (frames.Length-1);
                int i = Mathf.Min((int)t, frames.Length-2);
                return Frame.Mix(frames[i],frames[i+1],t-i);
            }
        }

        [Serializable] internal sealed class Cue { public string id; public float time; }
        [Serializable] internal sealed class Score
        {
            public int version;
            public string id;
            public float duration;
            public Cue[] events;
            public Clip[] layers;
        }
#pragma warning restore CS0649

        [SerializeField] private TextAsset manifest;
        [SerializeField] private Bundle[] bundles;
        [SerializeField] private Transform socket, destination;
        public bool autoPlay = true;
        public bool useLights = true;
        public bool reducedDetail;
        [Tooltip("Horizontal radius of target-anchored rings and tendrils, relative to the authored footprint.")]
        [Range(.25f,4f)] public float targetRadiusScale = 1;
        public event Action<string> Marker;
        private Score score;
        private ForgeShapes shapes;
        private float cursor;
        public bool IsPlaying { get; private set; }
        public float Duration { get { Ensure(); return score.duration; } }
        public TextAsset Manifest => manifest;

        public void Bind(Transform source, Transform target)
        {
            socket = source;
            destination = target;
        }

        private static bool ValidId(string id)
        {
            if (string.IsNullOrEmpty(id) || id.Length > 64) return false;
            foreach (char c in id)
                if (!(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_')) return false;
            return true;
        }

        internal static Score Parse(TextAsset asset)
        {
            if (!asset) throw new ArgumentException("Missing manifest.json");
            var s = JsonUtility.FromJson<Score>(asset.text);
            if (s == null || s.version != 1 || !ValidId(s.id) || !(s.duration >= .1f && s.duration <= 30)
                || s.events == null || s.events.Length > 32 || s.layers == null || s.layers.Length > 32)
                throw new ArgumentException("Invalid composition manifest");
            var seen = new HashSet<string>();
            foreach (var e in s.events)
                if (e == null || !ValidId(e.id) || !seen.Add(e.id) || !(e.time >= 0 && e.time <= s.duration))
                    throw new ArgumentException("Invalid composition marker");
            // Stable ordering, including simultaneous markers authored in a specific order.
            for (int i=1;i<s.events.Length;i++)
                for (int j=i;j>0 && s.events[j].time<s.events[j-1].time;j--)
                    (s.events[j-1],s.events[j])=(s.events[j],s.events[j-1]);
            seen.Clear();
            foreach (var l in s.layers)
            {
                if (l == null || !ValidId(l.id) || !seen.Add(l.id) || l.count < 1 || l.count > 32 ||
                    !(l.start >= 0 && l.duration >= .05f && l.start+l.duration <= s.duration+.00001f)
                    || !(l.anchor is "source" or "target" or "world")
                    || !(l.shape is "wing" or "jaw" or "ring" or "ribbon" or "burst" or "tendril" or "effect")
                    || l.frames == null || l.frames.Length < 2 || l.frames.Length > 1802 ||
                    !ColorUtility.TryParseHtmlString(l.color,out var color))
                    throw new ArgumentException("Invalid composition layer");
                l.tint = color.linear;
                foreach (var f in l.frames)
                    if (!(Mathf.Abs(f.x)<=100 && Mathf.Abs(f.y)<=100 && Mathf.Abs(f.z)<=100 &&
                        Mathf.Abs(f.spin)<=36000 && f.scale>=0 && f.scale<=12 && f.alpha>=0 && f.alpha<=1 &&
                        f.travel>=0 && f.travel<=1)) throw new ArgumentException("Invalid composition frame");
            }
            return s;
        }

        public static string[] BundledLayers(TextAsset asset)
        {
            var ids = new List<string>();
            foreach (var l in Parse(asset).layers) if (l.shape=="effect") ids.Add(l.id);
            return ids.ToArray();
        }

        public void LoadResources(string root)
        {
            var file = Resources.Load<TextAsset>(root+"/manifest");
            var nested = new List<Bundle>();
            foreach (string id in BundledLayers(file))
            {
                string dir = root+"/"+id+"/";
                nested.Add(new Bundle { id=id, effect=Resources.Load<TextAsset>(dir+"effect"),
                    particles=Resources.Load<TextAsset>(dir+"particles"), timeline=Resources.Load<TextAsset>(dir+"timeline"),
                    field=Resources.Load<Texture2D>(dir+"field") });
            }
            Configure(file,nested.ToArray());
        }

        public void Configure(TextAsset file, Bundle[] assets)
        {
            var parsed = Parse(file);
            foreach (var l in parsed.layers)
            {
                if (l.shape!="effect") continue;
                Bundle b = assets == null ? null : Array.Find(assets,x=>x!=null && x.id==l.id);
                if (b == null) throw new ArgumentException("Missing effect layer "+l.id);
                l.effect = new EffectData(b.effect,b.field,b.particles,b.timeline);
            }
            DisposeVisuals();
            manifest = file;
            bundles = assets;
            score = parsed;
        }

        private void Ensure()
        {
            if (score == null) Configure(manifest,bundles);
        }

        public float CueTime(string id)
        {
            Ensure();
            foreach (var cue in score.events) if (cue.id==id) return cue.time;
            throw new ArgumentException("Unknown marker "+id);
        }

        public void Play()
        {
            Ensure();
            cursor = -1;
            IsPlaying = true;
            Advance(0);
        }

        private void Advance(float time)
        {
            Vector3 a = socket ? socket.position : transform.position;
            float previous = cursor;
            cursor = time;
            IsPlaying = time < score.duration;
            Evaluate(time,a,destination ? destination.position : a,previous);
        }

        // Scrubbing is silent by default. Pass the previous timestamp to dispatch
        // every crossed marker exactly once during forward playback, even after a hitch.
        public void Sample(float seconds, Vector3 source, Vector3 target, float previous = float.PositiveInfinity, ISet<string> excluded = null)
        {
            Ensure();
            IsPlaying = false;
            if (!(seconds >= 0 && seconds <= score.duration)) { Stop(); return; }
            Evaluate(seconds,source,target,previous,excluded);
        }

        private void Evaluate(float seconds, Vector3 source, Vector3 target, float previous, ISet<string> excluded=null)
        {
            shapes ??= new ForgeShapes(gameObject);
            shapes.Begin(reducedDetail, targetRadiusScale);
            foreach (var l in score.layers)
            {
                float u = (seconds-l.start)/l.duration;
                if (u < 0 || u >= 1 || seconds >= score.duration || excluded?.Contains(l.id)==true) { l.renderer?.Hide(); continue; }
                var f = l.At(u);
                if (f.scale <= .0001f || f.alpha <= .0001f) { l.renderer?.Hide(); continue; }
                Vector3 a = l.anchor == "source" ? source : l.anchor == "target" ? target : Vector3.zero;
                if (l.effect == null) { shapes.Draw(l,f,u,a,target); continue; }
                l.renderer ??= new ForgeRenderer(gameObject,l.effect);
                float elapsed = u*l.effect.Duration;
                var point = f.Point(a,target);
                var frame = l.effect.At(elapsed);
                if (frame.energy <= 0 || frame.size <= 0) l.renderer.Hide();
                else l.renderer.Draw(frame,elapsed,f.scale,point,point,gameObject.layer,useLights,f.alpha,f.spin);
            }
            shapes.End();
            if (previous < seconds)
                foreach (var e in score.events) if (e.time > previous && e.time <= seconds) Marker?.Invoke(e.id);
        }

        public void Stop()
        {
            IsPlaying = false;
            shapes?.Hide();
            if (score != null) foreach (var l in score.layers) l.renderer?.Hide();
        }

        private void OnEnable() { if (autoPlay && manifest && Application.IsPlaying(gameObject)) Play(); }
        private void LateUpdate()
        {
            if (IsPlaying && Application.IsPlaying(gameObject)) Advance(Mathf.Min(score.duration,cursor+Time.deltaTime));
        }
        private void OnDisable()
        {
            if (Application.IsPlaying(gameObject)) Stop();
            else DisposeVisuals();
        }
        private void OnDestroy() => DisposeVisuals();
        private void DisposeVisuals()
        {
            Stop();
            shapes?.Dispose();
            shapes = null;
            if (score != null) foreach (var l in score.layers) l.renderer?.Dispose();
            score = null;
        }
    }
}
