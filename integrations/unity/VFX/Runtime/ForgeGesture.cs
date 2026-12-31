using System;
using System.IO;
using UnityEngine;
using static UnityEngine.Mathf;
using Stage = TextureForge.VFX.ForgeDirector.Stage;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // An MFR2 take contains neutral deltas. Restore all modified transforms in
    // reverse order before the host samples its next animation, including on pause.
    internal sealed class ForgeGesture
    {
        readonly V[] moves;
        readonly Quaternion[] turns, prior;
        readonly string[] keys;
        readonly int frames, strike;
        readonly float pivot;
        bool started;
        static void Validate(bool ok)
        {
            if (!ok) throw new InvalidDataException("Malformed MotionForge additive take");
        }

        public ForgeGesture(Track t)
        {
            Validate(!string.IsNullOrEmpty(t.motion) && t.motion.Length<=385000);
            using var stream=new MemoryStream(Convert.FromBase64String(t.motion));
            using var r=new BinaryReader(stream);
            Validate(r.ReadUInt32()==0x3252464D && r.ReadInt32()==60);
            int width=r.ReadInt32();
            Validate(width>=1 && width<=32 && r.ReadInt32()==1);
            string Label()
            {
                int n=r.ReadInt32();
                Validate(n>0 && n<=80);
                return System.Text.Encoding.UTF8.GetString(r.ReadBytes(n));
            }
            keys=new string[width];
            for (int j=0;j<width;j++) keys[j]="bone:"+Label();
            Validate(Label()=="motion");
            frames=r.ReadInt32(); pivot=t.pivot; strike=t.strikeFrame;
            Validate(frames>=2 && frames<=301 && r.ReadInt32()==0 && pivot>=.3f && pivot<=.7f && strike>0 && strike<frames-1);
            moves=new V[frames*width];
            turns=new Quaternion[moves.Length];
            prior=new Quaternion[width];
            for (int i=0;i<turns.Length;i++)
            {
                moves[i]=new V(r.ReadSingle(),r.ReadSingle(),r.ReadSingle());
                Quaternion q=new Quaternion(r.ReadSingle(),r.ReadSingle(),r.ReadSingle(),r.ReadSingle());
                Validate(moves[i].sqrMagnitude<=2.2f && Abs(Quaternion.Dot(q,q)-1)<.001f);
                turns[i]=q;
            }
            Validate(stream.Position==stream.Length);
        }

        public void Reset() { started=false; }
        public float Apply(Stage s,float u,float gain,bool replace=false)
        {
            if (s.preserve==null) return -1;
            float frame=u<pivot ? strike*u/pivot : Lerp(strike,frames-1,(u-pivot)/(1-pivot));
            int left=Min(frames-2,FloorToInt(frame)), n=keys.Length;
            float f=frame-left, step=0;
            for (int j=0;j<n;j++)
            {
                if (!s.joints.TryGetValue(keys[j],out var joint) || !joint) continue;
                int a=left*n+j;
                s.preserve(joint);
                joint.localPosition+=V.Lerp(moves[a],moves[a+n],f)*gain;
                var sample=Quaternion.Slerp(turns[a],turns[a+n],f);
                var turn=Quaternion.SlerpUnclamped(replace ? joint.localRotation:Quaternion.identity,sample,gain);
                if (replace) joint.localRotation=turn;
                else joint.localRotation*=turn;
                if (started) step=Max(step,Quaternion.Angle(prior[j],turn));
                prior[j]=turn;
            }
            started=true;
            return step;
        }
    }

    public sealed partial class ForgeDirector
    {
        // Preserve the bend plane and segment lengths. An unreachable request
        // is clamped, then measured against the actual, unclamped target.
        static void Solve(Stage s,Transform root,Transform mid,Transform tip,V point)
        {
            if (!root || !mid || !tip || !mid.IsChildOf(root) || !tip.IsChildOf(mid) || s.preserve==null) return;
            V a=root.position, b=mid.position, c=tip.position;
            float x=(b-a).magnitude, y=(c-b).magnitude;
            if (x<.0005f || y<.0005f || (point-a).sqrMagnitude<.000001f) return;
            V n=(point-a).normalized;
            V bend=V.ProjectOnPlane(b-a,n);
            if (bend.sqrMagnitude<.000001f) bend=V.ProjectOnPlane(root.forward,n);
            if (bend.sqrMagnitude<.000001f) bend=V.ProjectOnPlane(root.right,n);
            float d=Clamp((point-a).magnitude,Abs(x-y)+.0001f,x+y-.0001f);
            float along=(x*x+d*d-y*y)/(2*d);
            V elbow=a+n*along+bend.normalized*Sqrt(Max(0,x*x-along*along));
            var rotation=tip.rotation;
            s.preserve(root); s.preserve(mid); s.preserve(tip);
            root.rotation=Quaternion.FromToRotation(b-a,elbow-a)*root.rotation;
            mid.rotation=Quaternion.FromToRotation(tip.position-mid.position,a+n*d-mid.position)*mid.rotation;
            tip.rotation=rotation;
        }

        void Contact(Stage s,Track t,int i,float w)
        {
            if (s.preserve==null) return;
            Choreography++;
            s.joints.TryGetValue(t.lastJoint,out var tip);
            V goal=s.Point(t.to,i)+V.up*t.height;
            if (t.style=="reach" || t.style=="plant")
            {
                if (!s.joints.TryGetValue(t.firstJoint,out var root) || !s.joints.TryGetValue(t.middleJoint,out var mid) || !tip) return;
                if (t.style=="plant")
                {
                    if (!t.locked) { t.lockPoint=tip.position; t.locked=true; }
                    goal=t.lockPoint;
                    w=Min(1,w*4);
                }
                // A fist, hilt or blade can extend past its final animated joint.
                // Keep the tip rotation, then measure the actual outer socket.
                bool offset=t.style=="reach" && t.from=="cast" && s.refreshSockets!=null;
                V end=offset?s.cast:tip.position;
                V point=tip.position+V.ClampMagnitude(goal-end,t.reach)*w;
                Solve(s,root,mid,tip,point);
                s.refreshSockets?.Invoke(s);
                if (offset && root.parent && root.parent!=s.actor)
                {
                    V residual=point-tip.position;
                    if (residual.sqrMagnitude>.000025f)
                    {
                        // A bounded shoulder follow-through. The pelvis and feet are untouched.
                        s.preserve(root.parent);
                        root.parent.position+=V.ClampMagnitude(residual,Min(.156f,t.reach*.5f)*w);
                        s.refreshSockets(s);
                    }
                }
                float cm=V.Distance(offset?s.cast:tip.position,goal)*100;
                if (t.style=="plant" && w>.98f) FootError=Max(FootError,cm);
                else if (t.style=="reach" && w>.97f) ContactError=Max(ContactError,cm);
                return;
            }
            if (t.style=="glance" && tip)
            {
                V forward=s.actor ? s.actor.forward:tip.forward;
                var look=Quaternion.FromToRotation(forward,goal-tip.position);
                s.preserve(tip);
                tip.rotation=Quaternion.RotateTowards(Quaternion.identity,look,w*32)*tip.rotation;
                return;
            }
            if (t.style=="strike")
            {
                if (s.impactAge>=0 && s.impactAge<.018f)
                    ContactError=Max(ContactError,100*V.Distance(tip?tip.position:s.Point(t.from,i),goal));
                return;
            }
            var unit=s.targets[i];
            if (!unit.root) return;
            V delta=unit.feet-s.Point(t.from,i);
            delta.y=0;
            V force=s.ForceAt(unit.body);
            float gain=Clamp01(w)/Max(1,unit.mass);
            V push=t.style switch
            {
                "pull" => -delta.normalized+.23f*V.up,
                "lift" => V.up,
                "kneel" => -.7f*V.up,
                _ => delta.normalized*.24f-V.up*.22f
            };
            V shift=(push+.17f*force)*(gain*t.reach);
            if (t.style=="kneel" || t.style=="brace")
            {
                var hip=unit.hips;
                if (hip && unit.left && unit.right)
                {
                    V l=unit.left.position, r=unit.right.position;
                    s.preserve(hip); hip.position+=shift;
                    void Leg(Transform foot,V lockAt)
                    {
                        if (!foot.parent || !foot.parent.parent) return;
                        Solve(s,foot.parent.parent,foot.parent,foot,lockAt);
                        FootError=Max(FootError,V.Distance(foot.position,lockAt)*100);
                    }
                    Leg(unit.left,l); Leg(unit.right,r);
                }
            }
            else
            {
                s.preserve(unit.root);
                unit.root.position+=shift;
            }
            if (!unit.reaction) return;
            s.preserve(unit.reaction);
            V roll=V.Cross(V.up,delta.normalized);
            if (roll.sqrMagnitude<.01f || t.style=="kneel") roll=unit.root.right;
            float degrees=t.style=="kneel"?26:t.style=="pull"?-12:10;
            unit.reaction.rotation=Quaternion.AngleAxis(degrees*gain,roll)*unit.reaction.rotation;
        }

        void Pendulum(Stage s,Track t,float elapsed,float w)
        {
            if (s.preserve==null) return;
            float n=t.jointKeys.Length;
            for (int j=0;j<n;j++)
            {
                if (!s.joints.TryGetValue(t.jointKeys[j],out var joint) || !joint) continue;
                float lag=t.lag*(1+j/n);
                float a=Max(0,elapsed-lag);
                float phase=2*PI*t.frequency*a;
                V f=joint.InverseTransformDirection(s.ForceAt(joint.position,lag));
                V delayed=joint.InverseTransformDirection(s.ForceAt(joint.position,lag+.052f));
                V flow=V.Cross(V.up,.46f*f+.24f*delayed);
                float swing=Sin(phase)*Exp(-t.damping*a);
                V rotation=(t.axisVector*swing+flow)*(t.swing*w);
                s.preserve(joint);
                joint.localRotation*=Quaternion.Euler(V.ClampMagnitude(rotation,42));
                Choreography++;
            }
        }
    }
}
