using UnityEngine;
using static UnityEngine.Mathf;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    public sealed partial class ForgeDirector
    {
        static Quaternion Basis(Stage s,string basis) => basis switch
        {
            "actor" when s.actor => s.actor.rotation,
            "camera" when s.lens => s.lens.transform.rotation,
            "strike" => s.attackAxis,
            _ => Quaternion.identity
        };
        static Quaternion WorldTurn(Quaternion basis,V degrees) => basis*Quaternion.Euler(degrees)*Quaternion.Inverse(basis);
        static float Envelope(Track t,float u) => t.power*(t.blendIn>0 ? SmoothStep(0,1,u/t.blendIn):1)*
            (t.blendOut>0 ? SmoothStep(0,1,(1-u)/t.blendOut):1);

        // C1 interpolation with bounded tangents. Motion carries through adjacent
        // keys but cannot overshoot a planted foot, a scale extremum or a held lens.
        readonly struct Curve
        {
            readonly float prev, next, step, inA, outB, f;
            public Curve(float before,float a,float b,float after,float u)
            {
                step=Max(1e-6f,b-a); prev=a-before; next=after-b;
                float r=Clamp01((u-a)/step);
                f=r*r*(3-2*r); inA=r*(1-r)*(1-r); outB=r*r*(r-1);
            }
            static float Tangent(float a,float b) => a*b>0 ? 2*a*b/(a+b):0;
            public float Get(float l,float a,float b,float r)
            {
                float slope=(b-a)/step;
                float left=prev>0 ? Tangent((a-l)/prev,slope):0;
                float right=next>0 ? Tangent(slope,(r-b)/next):0;
                return Lerp(a,b,f)+step*(left*inA+right*outB);
            }
            public V Get(V l,V a,V b,V r) => new V(Get(l.x,a.x,b.x,r.x),Get(l.y,a.y,b.y,r.y),Get(l.z,a.z,b.z,r.z));
        }
        struct PoseSample { public V move,turn,bend; public float scale; }
        static PoseSample Block(Track t,float u)
        {
            var path=t.blocking;
            if (path==null || path.Length==0) return new PoseSample{scale=1};
            int j=0;
            while (j+1<path.Length && path[j+1].at<=u) j++;
            var l=path[Max(0,j-1)]; var a=path[j];
            var b=path[Min(j+1,path.Length-1)]; var r=path[Min(j+2,path.Length-1)];
            var c=new Curve(l.at,a.at,b.at,r.at,u);
            return new PoseSample{
                move=c.Get(Vec(l.move),Vec(a.move),Vec(b.move),Vec(r.move)),
                turn=c.Get(Vec(l.turn),Vec(a.turn),Vec(b.turn),Vec(r.turn)),
                bend=c.Get(Vec(l.bend),Vec(a.bend),Vec(b.bend),Vec(r.bend)),
                scale=c.Get(l.scale,a.scale,b.scale,r.scale)
            };
        }
        void LockFoot(Stage s,Transform foot,V at)
        {
            if (!foot || !foot.parent || !foot.parent.parent) return;
            Solve(s,foot.parent.parent,foot.parent,foot,at);
            FootError=Max(FootError,100*V.Distance(foot.position,at));
        }

        void Perform(Stage s,Track t,int i,float u)
        {
            if (s.preserve==null) return;
            bool victim=t.performer=="target", weapon=t.performer=="weapon";
            var unit=s.targets[i];
            var root=victim ? unit.root:s.actor;
            if (!root) return;
            var basis=Basis(s,t.basis);
            var pose=Block(t,u);
            float gain=Envelope(t,u);
            if (victim) gain/=Max(1,unit.mass);
            if (gain<=.00001f) return;
            var left=s.leftFoot; var right=s.rightFoot;
            V l=t.plantFeet && left ? left.position:default;
            V r=t.plantFeet && right ? right.position:default;
            if (t.gesture!=null)
                JointStep=Max(JointStep,t.gesture.Apply(s,u,gain,t.poseMode=="replace"));
            Transform bone=null;
            if (t.scaleKey!=null) s.joints.TryGetValue(t.scaleKey,out bone);
            var source=weapon ? bone:root;
            if (source && t.blocking?.Length>0)
            {
                V offset=basis*pose.move*gain;
                s.preserve(source);
                source.position+=offset;
                source.rotation=WorldTurn(basis,pose.turn*gain)*source.rotation;
                var scaled=bone ? bone:source;
                if (scaled!=source) s.preserve(scaled);
                scaled.localScale*=Lerp(1,pose.scale,gain);
                if (victim)
                {
                    unit.body+=offset;
                    unit.feet+=offset;
                    if (unit.reaction)
                    {
                        s.preserve(unit.reaction);
                        unit.reaction.rotation=WorldTurn(basis,pose.bend*gain)*unit.reaction.rotation;
                    }
                    s.targets[i]=unit;
                }
                else if (!weapon) s.origin+=offset;
            }
            if (t.plantFeet)
            {
                LockFoot(s,left,l);
                LockFoot(s,right,r);
            }
            if (!victim) s.refreshSockets?.Invoke(s);
            Choreography++;
        }

        struct CameraSample { public V eye,aim; }
        static CameraSample ResolveCamera(Stage s,CameraKey k)
        {
            Quaternion basis=Basis(s,k.basis);
            V aim=V.Lerp(s.Point(k.aim,0),s.Point(k.other,0),k.mix)+basis*Vec(k.offset);
            V anchor=string.IsNullOrEmpty(k.eyeFrom) ? aim:s.Point(k.eyeFrom,0);
            return new CameraSample{aim=aim,eye=anchor+basis*Vec(k.eye)};
        }

        // A projected point limits the interval of valid lateral camera shifts.
        // Intersect those intervals before changing distance. When they do not
        // overlap, a dolly by d grows both ends by d*tan(halfFov). No simulation
        // or bounds history is involved, including on an arbitrary seek.
        static V FitPair(Stage stage,V eye,Quaternion view,float fov,float amount)
        {
            if (amount<=0 || stage.portrait || stage.count==0) return eye;
            float y=Tan(fov*Deg2Rad*.5f), x=y*stage.lens.aspect;
            x*=.94f; y*=Min(.943f,.969f-2*Clamp(stage.frameInset,0,.18f));
            V lo=V.one*float.NegativeInfinity, hi=V.one*float.PositiveInfinity;
            var inverse=Quaternion.Inverse(view);
            void Include(V p,float halfWidth,float halfHeight)
            {
                V q=inverse*(p-eye);
                float z=Max(.3f,q.z);
                lo.x=Max(lo.x,q.x+halfWidth-z*x); hi.x=Min(hi.x,q.x-halfWidth+z*x);
                lo.y=Max(lo.y,q.y+halfHeight-z*y); hi.y=Min(hi.y,q.y-halfHeight+z*y);
            }
            bool Trace(V[] points)
            {
                if (points==null || points.Length==0) return false;
                for (int k=0;k<points.Length;k++) Include(points[k],.032f,.032f);
                return true;
            }
            if (!Trace(stage.outline?.Invoke()))
            {
                Include(stage.origin,.47f,.064f);
                Include(stage.eyes,.51f,.47f);
                Include(stage.cast,.19f,.17f);
            }
            for (int j=0;j<stage.count;j++)
            {
                var target=stage.targets[j];
                if (!target.root || Trace(target.outline?.Invoke())) continue;
                float h=target.framingHeight>0 ? target.framingHeight:Max(.6f,2*(target.body.y-target.feet.y));
                float radius=target.framingRadius>0 ? target.framingRadius:h*.25f;
                Include(target.feet,radius*.61f,.06f);
                Include(target.feet+V.up*h,radius*.77f,.04f);
                Include(target.body,radius,.16f*h);
            }
            float d=Max(0,Max((lo.x-hi.x)/(2*x),(lo.y-hi.y)/(2*y)));
            V delta=view*new V(Clamp(0,lo.x-x*d,hi.x+x*d),Clamp(0,lo.y-y*d,hi.y+y*d),-d);
            V adjusted=eye+V.ClampMagnitude(delta,5.5f)*Clamp01(amount);
            adjusted.y=Min(adjusted.y,stage.cameraCeiling);
            return adjusted;
        }

        void CameraPlan(Stage s,Track t,float u)
        {
            var lens=s.lens;
            if (!lens || s.comfort && !s.steadyDirector) return;
            var keys=t.plans;
            int j=0;
            while (j+1<keys.Length && keys[j+1].at<=u+.000001f) j++;
            Plans=j+1;
            Focus=keys[j].focus;
            if (priorPlan!=Plans)
            {
                if (priorPlan>0)
                    for (int k=Min(priorPlan,Plans);k<Max(priorPlan,Plans);k++)
                        if (keys[k].cut) { s.cut?.Invoke(); break; }
                priorPlan=Plans;
            }
            int next=j+1<keys.Length && !keys[j+1].cut ? j+1:j;
            var a=keys[j]; var b=keys[next];
            var l=j>0 && !a.cut ? keys[j-1]:a;
            var r=next+1<keys.Length && !keys[next+1].cut ? keys[next+1]:b;
            var c=new Curve(l.at,a.at,b.at,r.at,u);
            float w=Clamp01(c.Get(l.weight,a.weight,b.weight,r.weight));
            if (w<.00001f) return;
            var x=ResolveCamera(s,a); var y=ResolveCamera(s,b);
            var p=l==a?x:ResolveCamera(s,l); var q=r==b?y:ResolveCamera(s,r);
            var eye=c.Get(p.eye,x.eye,y.eye,q.eye);
            var aim=c.Get(p.aim,x.aim,y.aim,q.aim);
            eye.y=Min(eye.y,s.cameraCeiling);
            if ((eye-aim).sqrMagnitude<.01f) return;
            float roll=s.steadyDirector ? 0:c.Get(l.roll,a.roll,b.roll,r.roll);
            var d=(aim-eye).normalized;
            var view=Quaternion.LookRotation(d,Abs(d.y)>.999f ? V.forward:V.up)*Quaternion.AngleAxis(roll,V.forward);
            float goal=c.Get(l.fov,a.fov,b.fov,r.fov);
            eye=FitPair(s,eye,view,goal,c.Get(l.fit,a.fit,b.fit,r.fit));
            s.beforeCamera?.Invoke(w);
            var tr=lens.transform;
            tr.SetPositionAndRotation(V.Lerp(tr.position,eye,w),Quaternion.Slerp(tr.rotation,view,w));
            float fov=Lerp(lens.fieldOfView,goal,w);
            var proj=lens.projectionMatrix;
            var ideal=Matrix4x4.Perspective(fov,lens.aspect,lens.nearClipPlane,lens.farClipPlane);
            float scale=Tan(.5f*lens.fieldOfView*Deg2Rad)/Tan(.5f*fov*Deg2Rad);
            proj.m00=Lerp(proj.m00*scale,ideal.m00,w);
            proj.m11=Lerp(proj.m11*scale,ideal.m11,w);
            proj.m02*=1-w; proj.m12*=1-w;
            lens.fieldOfView=fov;
            lens.projectionMatrix=proj;
            s.right=tr.right; s.viewForward=tr.forward;
        }
    }
}
