using UnityEngine;
using static UnityEngine.Mathf;
using Track = TextureForge.VFX.ForgeDirector.Track;

namespace TextureForge.VFX
{
    // One instance per cast. The caller triggers it once, after applying the real hit.
    // Time is in seconds since impact. Integrating smoothstep analytically makes short
    // freezes survive a long frame and makes the total delay independent of frame rate.
    public sealed class ForgeImpactClock
    {
        public float Age { get; private set; } = -1;
        public float Motion { get; private set; }
        // A sample exactly on the release boundary still shows the contact pose.
        public bool Holding => freeze > 0 && Age >= 0 && Motion == 0;
        public float Delay => Age < 0 ? 0 : Age - Motion;
        float freeze, release, rate;

        public void Reset() { Age = -1; Motion = freeze = release = 0; rate = 1; }

        public void Trigger(ForgeDirector director, bool reduced = false)
        {
            Reset();
            Age = 0;
            var t = director?.Tempo;
            if (t == null || (reduced && !t.mobile)) return;
            freeze = t.freeze;
            release = t.duration - freeze;
            rate = t.rate;
        }

        public float At(float elapsed)
        {
            float x = Max(0,elapsed-freeze);
            if (freeze>0 && x<.000001f) return 0;
            if (x >= release) return x - release * (1-rate) * .5f;
            float u = x / release;
            return x * (rate + (1-rate) * u*u*(1-.5f*u));
        }

        public float Advance(float dt, bool enabled = true)
        {
            if (!(dt >= 0) || float.IsInfinity(dt)) throw new System.ArgumentOutOfRangeException(nameof(dt));
            if (!enabled) Reset();
            if (Age < 0 || dt == 0) return dt;
            Age += dt;
            float next = At(Age);
            float step = next - Motion;
            Motion = next;
            return Clamp(step,0,dt);
        }
    }

    // Neutral lens snapshot, including the host's off-axis projection and HUD insets.
    public readonly struct ForgeLensState
    {
        public readonly Vector3 position;
        public readonly Quaternion rotation;
        public readonly Matrix4x4 projection;
        public readonly float fov;
        public ForgeLensState(Camera lens)
        {
            position = lens.transform.position;
            rotation = lens.transform.rotation;
            projection = lens.projectionMatrix;
            fov = lens.fieldOfView;
        }
        public void Restore(Camera lens)
        {
            lens.transform.SetPositionAndRotation(position,rotation);
            lens.fieldOfView = fov;
            lens.projectionMatrix = projection;
        }
    }

    // An additive shot around a world-space subject. Never own the base camera.
    public readonly struct ForgeShot
    {
        readonly Track track;
        readonly Vector3 subject;
        readonly float weight, age;
        public ForgeShot(Track track, Vector3 subject, float weight, float age)
        {
            this.track = track;
            this.subject = subject;
            this.weight = weight;
            this.age = age;
        }

        struct View
        {
            public Vector3 eye;
            public Quaternion orientation;
            public Matrix4x4 projection;
            public float fov;
            public Vector2 Ndc(Vector3 point)
            {
                var p = Quaternion.Inverse(orientation)*(point-eye);
                if (p.z < .08f) return new Vector2(10,10);
                return new Vector2(projection.m00*p.x/p.z-projection.m02,
                                   projection.m11*p.y/p.z-projection.m12);
            }
        }

        View Evaluate(ForgeLensState basis, float amount, float ceiling)
        {
            float w = weight*amount;
            // Recoil is sampled in real presentation seconds, including the held frames.
            float recoil = age < 0 || age > .36f ? 0 :
                track.kick * Exp(-12*age) * Sin(39*age) * (1-SmoothStep(0,1,(age-.21f)/.15f));
            var orbit = Quaternion.AngleAxis(track.orbit*w,Vector3.up) *
                        Quaternion.AngleAxis(track.pitch*w,basis.rotation*Vector3.right);
            var view = basis.rotation;
            var toward = subject-basis.position;
            if (Vector3.Dot(toward,view*Vector3.forward) > .3f && Vector3.Cross(toward,Vector3.up).sqrMagnitude>.0001f)
                view = Quaternion.Slerp(view,Quaternion.LookRotation(toward,Vector3.up),w*track.look);
            view = orbit*view*Quaternion.Euler(recoil*w*3,0,(track.bank+recoil*4)*w);
            var eye = subject+orbit*(basis.position-subject) + view*Vector3.forward*((track.push-recoil)*w);
            if (eye.y>ceiling)
            {
                // Preserve the angle to the subject as the camera travels underneath
                // a low ceiling. The limit is supplied by the host for this location.
                Vector3 ray=subject-eye;
                eye.y=ceiling;
                if (ray.sqrMagnitude>.001f && (subject-eye).sqrMagnitude>.001f)
                    view=Quaternion.FromToRotation(ray,subject-eye)*view;
            }
            float fov = Clamp(basis.fov-track.zoom*w,Min(14,basis.fov),Max(90,basis.fov));
            float scale = Tan(.5f*basis.fov*Deg2Rad)/Tan(.5f*fov*Deg2Rad);
            var projection = basis.projection;
            projection.m00 *= scale;
            projection.m11 *= scale;
            return new View { eye=eye, orientation=view, projection=projection, fov=fov };
        }

        static bool Fits(View basis, View candidate, Vector3 point, float guard, bool caster=false)
        {
            var a = basis.Ndc(point);
            var b = candidate.Ndc(point);
            // A close-up can already be following the target as the caster leaves
            // the picture. Fade out that constraint continuously near the edge.
            // A hard on/off at the viewport boundary can snap an orbit by 20°.
            float edge=Max(Abs(a.x),Abs(a.y));
            float slack=caster ? 2*SmoothStep(0,1,(edge-.76f)/.46f) :
                                  2*SmoothStep(0,1,(edge-1)/.4f);
            return Abs(b.x) <= Max(guard,Abs(a.x)+.0001f)+slack &&
                   Abs(b.y) <= Max(guard,Abs(a.y)+.0001f)+slack;
        }

        static bool Safe(View basis, View candidate, ForgeDirector.Stage stage)
        {
            if (!Fits(basis,candidate,stage.eyes,.92f,true)) return false;
            for (int i=0; i<stage.count; i++)
            {
                var unit=stage.targets[i];
                if (stage.separate)
                {
                    // Preserve existing separations. A packed base pose must never stop
                    // a shot that improves its silhouettes. Coordinates here are NDC.
                    for (int j=0;j<i;j++)
                    {
                        Vector3 target=stage.targets[j].body;
                        Vector2 after=candidate.Ndc(unit.body)-candidate.Ndc(target);
                        float separation=Max(Abs(after.x),Abs(after.y)*.5f);
                        if (separation>.102f) continue;
                        Vector2 before=basis.Ndc(unit.body)-basis.Ndc(target);
                        if (separation+.0002f<Max(Abs(before.x),Abs(before.y)*.5f)) return false;
                    }
                }
                if (!Fits(basis,candidate,unit.body,.82f) || !Fits(basis,candidate,unit.feet,.96f) ||
                    !Fits(basis,candidate,Vector3.LerpUnclamped(unit.feet,unit.body,1.8f),.96f)) return false;
            }
            return true;
        }

        public float Apply(Camera lens, ForgeDirector.Stage stage)
        {
            if (!lens || stage.comfort || lens.orthographic || weight <= 0) return 0;
            var snapshot = new ForgeLensState(lens);
            float ceiling=Max(stage.cameraCeiling,snapshot.position.y);
            var basis = Evaluate(snapshot,0,ceiling);
            float amount=stage.reduced ? .68f : 1;
            var candidate=Evaluate(snapshot,amount,ceiling);
            if (!Safe(basis,candidate,stage))
            {
                // Solve for a safe fraction from the current base pose, never from last frame.
                float lo=0, hi=amount;
                for (int j=0;j<8;j++)
                {
                    float test=(lo+hi)*.5f;
                    if (Safe(basis,Evaluate(snapshot,test,ceiling),stage)) lo=test;
                    else hi=test;
                }
                amount=lo;
                candidate=Evaluate(snapshot,amount,ceiling);
            }
            lens.transform.SetPositionAndRotation(candidate.eye,candidate.orientation);
            lens.fieldOfView=candidate.fov;
            lens.projectionMatrix=candidate.projection;
            return weight*amount;
        }
    }
}
