using System;
using UnityEngine;

namespace TextureForge.VFX
{
    /// <summary>A seekable player for one exported TextureForge effect.</summary>
    // ExecuteAlways delivers cleanup callbacks for editor-driven Sample calls.
    // Automatic playback is restricted to live scene instances.
    [ExecuteAlways]
    [DisallowMultipleComponent]
    [AddComponentMenu("TextureForge/VFX/Forge Effect")]
    public sealed class ForgeEffect : MonoBehaviour
    {
        [Header("Exported data")]
        [SerializeField] private TextAsset effect;
        [SerializeField] private Texture2D field;
        [SerializeField] private TextAsset particles;
        [SerializeField] private TextAsset timeline;
        [Header("Playback")]
        [SerializeField] private bool autoPlay = true;
        [Tooltip("Follow a palm, weapon or body socket until launch. Defaults to this transform.")]
        [SerializeField] private Transform socket;
        [Tooltip("Optional world-space destination. Without a target the effect stays at its source.")]
        [SerializeField] private Transform destination;
        [Tooltip("Uniform scale for diameter, lift, trails and illumination. Rig scale is ignored.")]
        [Min(0), SerializeField] private float sizeMultiplier = 1;
        [Tooltip("Use an unshadowed point light when the exported light radius is positive.")]
        [SerializeField] private bool useLight = true;

        private EffectData data;
        private ForgeRenderer visuals;
        private Vector3 origin, target;
        private bool held, launched, fixedTarget;
        private float clock;

        public bool AutoPlay { get => autoPlay; set => autoPlay = value; }
        public bool UseLight { get => useLight; set => useLight = value; }
        public float SizeMultiplier { get => sizeMultiplier; set => sizeMultiplier = Mathf.Max(0, value); }
        public Vector3 Center { get; private set; }
        public float Energy { get; private set; }
        public ForgeStage Stage { get; private set; }
        public float StageProgress { get; private set; }
        public float Elapsed { get; private set; }
        public bool IsPlaying { get; private set; }
        public float Duration => Data.Duration;
        public string Binding => Data.Recipe.binding;
        public string EffectId => Data.Recipe.id;
        public string Quality => Data.Recipe.quality;
        public float LightRadius => Data.Recipe.lightRadius;
        public Color LightColor => Color.Lerp(Data.Color, Data.Accent, .42f);
        public float LiftMetres => Data.Recipe.lift;
        public float StageStart(ForgeStage stage) => Data.Boundaries[(int)stage];

        private EffectData Data => data ??= new EffectData(effect, field, particles, timeline);

        /// <summary>Validate all references together before replacing a live effect.</summary>
        public void Configure(TextAsset effect, Texture2D field, TextAsset particles, TextAsset timeline)
        {
            var next = new EffectData(effect, field, particles, timeline);
            Stop();
            DestroyVisuals();
            this.effect = effect;
            this.field = field;
            this.particles = particles;
            this.timeline = timeline;
            data = next;
            if (autoPlay && Application.IsPlaying(gameObject) && isActiveAndEnabled) Play();
        }

        public void Bind(Transform source, Transform target = null)
        {
            socket = source;
            destination = target;
            fixedTarget = false;
        }

        /// <summary>Start one shot from the socket. Play(true) sustains the hold until Release.</summary>
        public void Play() => Play(false);

        public void Play(bool holdUntilReleased)
        {
            held = holdUntilReleased && Data.Recipe.timeline.hold > 0;
            launched = fixedTarget = false;
            origin = socket ? socket.position : transform.position;
            target = destination ? destination.position : origin + Lift;
            clock = Elapsed = 0;
            IsPlaying = true;
            Advance(0);
        }

        public void Release(Vector3 worldTarget)
        {
            if (!IsPlaying || launched) return;
            fixedTarget = true;
            target = worldTarget;
            Release();
        }

        public void Release()
        {
            if (!IsPlaying || launched) return;
            held = false;
            Elapsed = Mathf.Max(Elapsed, Data.Boundaries[(int)ForgeStage.Release]);
            Advance(0);
        }

        /// <summary>Hide all layers and light immediately. Geometry is retained for reuse.</summary>
        public void Stop()
        {
            IsPlaying = held = launched = fixedTarget = false;
            clock = Elapsed = Energy = StageProgress = 0;
            Stage = ForgeStage.Appear;
            visuals?.Hide();
        }

        /// <summary>Take manual control. Origin is the raw world socket, target is the final centre.</summary>
        public void Sample(float seconds, Vector3 origin, Vector3 target)
        {
            IsPlaying = false;
            clock = Mathf.Clamp(seconds, 0, Duration);
            Draw(Data.At(clock), origin, target);
        }

        public void SampleNormalized(float progress, Vector3 origin, Vector3 target)
        {
            Sample(Mathf.Clamp01(progress) * Duration, origin, target);
        }

        private Vector3 Lift => Vector3.up * (Data.Recipe.lift * sizeMultiplier);

        private void OnEnable()
        {
            if (autoPlay && Application.IsPlaying(gameObject) && effect) Play();
        }

        private void LateUpdate()
        {
            if (IsPlaying && Application.IsPlaying(gameObject)) Advance(Time.deltaTime);
        }

        private void Advance(float delta)
        {
            clock += delta;
            float seconds = Mathf.Min(Elapsed + delta, Duration);
            if (held)
            {
                // Hold a stable exported frame while the procedural layers keep moving.
                float middle = (Data.Boundaries[2] + Data.Boundaries[3]) * .5f;
                seconds = Mathf.Min(seconds, middle);
            }
            SampleFrame frame = Data.At(seconds);
            if (!launched && Data.Recipe.binding != "world")
                origin = socket ? socket.position : transform.position;
            if (frame.travel > 0) launched = true;
            if (!fixedTarget)
            {
                if (destination) target = destination.position;
                else if (!launched) target = origin + Lift;
            }
            Draw(frame, origin, target);
            if (seconds >= Duration) IsPlaying = false;
        }

        private void Draw(SampleFrame frame, Vector3 source, Vector3 end)
        {
            Elapsed = frame.time;
            Stage = (ForgeStage)frame.stage;
            StageProgress = frame.progress;
            Vector3 start = source + Lift;
            Center = Vector3.Lerp(start, end, frame.travel);
            Energy = frame.energy * Data.Recipe.intensity;
            if (Elapsed >= Duration || Energy <= 0 || frame.size <= 0 || Data.Recipe.opacity <= 0
                || sizeMultiplier <= 0 || !isActiveAndEnabled)
            {
                Energy = 0;
                visuals?.Hide();
                return;
            }
            visuals ??= new ForgeRenderer(gameObject, Data);
            visuals.Draw(frame, clock, sizeMultiplier, start, Center, gameObject.layer, useLight);
        }

        private void OnDisable()
        {
            Stop();
            if (!Application.IsPlaying(gameObject)) DestroyVisuals();
        }

        private void OnDestroy() => DestroyVisuals();

        private void DestroyVisuals()
        {
            visuals?.Dispose();
            visuals = null;
        }
    }
}
