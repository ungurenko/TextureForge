using System;
using UnityEngine;
using static UnityEngine.Mathf;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // One bounded, host-owned surface layer. No writes to the battle map.
    // Tick with the presentation clock, then Mark during Sample and Present
    // after it, even when the previous cast has already left the stage.
    public sealed class ForgeGround : IDisposable
    {
        struct Stamp
        {
            public Track track;
            public V center;
            public float seen, progress, opacity, started;
            public int index, cast;
        }
        readonly Stamp[] stamps=new Stamp[16];
        readonly ForgeShapes shapes;
        float now;
        int cast;
        bool reduced;
        public int Count { get; private set; }
        public int Vertices => Count>0 ? shapes.Vertices : 0;
        public Vector4 Deformation { get; private set; }

        public ForgeGround(GameObject owner) { shapes=new ForgeShapes(owner); }
        public void Clear()
        {
            Array.Clear(stamps,0,stamps.Length);
            Count=0; shapes.Hide(); Deformation=default;
        }
        public void Begin(float clock,int serial,bool mobile)
        {
            if (clock+.001f<now) Clear();
            now=clock; cast=serial; reduced=mobile;
        }
        internal void Mark(Track t,int i,V position,float u,float weight)
        {
            int pick=-1,oldest=0;
            for (int j=0;j<stamps.Length;j++)
            {
                ref var x=ref stamps[j];
                if (x.track==t && x.index==i && x.cast==cast) { pick=j; break; }
                if (x.track==null && pick==-1) pick=j;
                if (x.seen<stamps[oldest].seen) oldest=j;
            }
            if (pick<0) pick=oldest;
            ref var st=ref stamps[pick];
            if (st.track!=t || st.index!=i || st.cast!=cast)
            {
                st=new Stamp { center=position,track=t,index=i,cast=cast,started=now };
                st.center.y=Max(0,Min(.12f,st.center.y));
            }
            st.seen=now; st.progress=u;
            st.opacity=t.persist>0 ? Min(1,t.power)*SmoothStep(0,1,u/Min(.17f,t.peak)) : Clamp01(weight);
        }
        public void Present()
        {
            shapes.Begin(reduced,1);
            Count=0; Vector4 displacement=default;
            for (int j=0;j<stamps.Length;j++)
            {
                ref var st=ref stamps[j];
                var t=st.track;
                if (t==null) continue;
                float age=now-st.seen;
                if (age>t.persist || age<0) { st.track=null; continue; }
                float fade=st.opacity*(1-SmoothStep(0,1,age/Max(.001f,t.persist)));
                if (fade<=.001f) continue;
                Count++;
                if (t.style is "lava" or "earth" or "scorch" && t.depth*fade>displacement.w)
                    displacement=new Vector4(st.center.x,st.center.z,t.radius,t.depth*fade);
                shapes.Terrain(t,st.center,Min(1,st.progress+age),fade);
                for (int k=0;k<j;k++)
                {
                    var prior=stamps[k];
                    if (prior.track==null || now-prior.seen>prior.track.persist) continue;
                    float r=Min(t.radius,prior.track.radius);
                    if ((prior.center-st.center).sqrMagnitude>Pow(t.radius+prior.track.radius,2)) continue;
                    var a=prior.track.style; var b=t.style;
                    bool steam=(a is "lava" or "scorch" && b is "water" or "frost")
                        || (b is "lava" or "scorch" && a is "water" or "frost");
                    bool arc=a=="storm" && b=="water" || b=="storm" && a=="water";
                    float life=now-Max(prior.started,st.started);
                    if (life<1.6f && (steam || arc))
                        shapes.Reaction(V.Lerp(prior.center,st.center,prior.track.radius/(t.radius+prior.track.radius)),
                            r,life/1.6f,steam,fade);
                }
            }
            Deformation=displacement;
            shapes.End();
        }
        public void Dispose() => shapes.Dispose();
    }

    internal sealed partial class ForgeShapes
    {
        internal void Reaction(V a,float radius,float t,bool steam,float alpha)
        {
            opacity=alpha*Sin(PI*t);
            ink=steam ? new Color(.69f,.83f,.96f) : new Color(.12f,.58f,1);
            for (int i=0;i<(mobile?4:9);i++)
            {
                V axis=Rad(i*2.391f);
                V p=a+axis*radius*(.07f+Noise(i)*.27f)+Up*.15f;
                if (steam)
                {
                    p+=Up*t*(.83f+Noise(i)*2)+axis*Sin(9*t+i)*.18f;
                    Point(p,.12f+.52f*t,ink,.5f);
                }
                else
                {
                    for (int j=0;j<7;j++)
                    {
                        V q=a+axis*radius*(j+1)*.135f+Rad(i+j*3)*Sin(t*46+i*9+j)*.11f+Up*.04f;
                        Line(p,q,Up*.021f,Up*.012f,ink*3,1);
                        p=q;
                    }
                }
            }
        }

        internal void Terrain(Track t,V a,float u,float alpha)
        {
            if (alpha<=.0001f) return;
            if (t.style=="steam") { Reaction(a,t.radius,u,true,alpha); return; }
            opacity=alpha;
            ink=t.tint;
            int mode=t.style switch { "scorch"=>0,"lava"=>1,"frost"=>2,"storm"=>3,"water"=>4,"void"=>5,"light"=>6,_=>7 };
            float rad=t.radius*(.19f+.81f*SmoothStep(0,1,u/.43f));
            int rings=mobile?4:10, slices=mobile?26:64;
            a.y+=.027f;
            for (int k=0;k<=slices;k++)
            {
                float angle=k*Tau/slices;
                var axis=Rad(angle);
                float ripple=Sin(7*angle+.8f)+.52f*Cos(13*angle)+.4f*Sin(21*angle);
                for (int j=0;j<=rings;j++)
                {
                    float r=(float)j/rings;
                    float v=r*(1+r*.035f*ripple);
                    float ridge=Exp(-98*(r-.76f)*(r-.76f))*(.63f+.24f*ripple);
                    if (mode==4 || mode==5 || mode==6) ridge=.08f*Sin(14*r-8*u);
                    var point=a+axis*(v*rad)+Up*(ridge*t.depth*alpha*(1.15f-.48f*u));
                    Put(point,ink,1,new Vector4(axis.x*r,axis.z*r,u,10+mode));
                    if (k==0 || j==0) continue;
                    int x=positions.Count-1, y=x-rings-1;
                    indices.Add(x); indices.Add(y); indices.Add(y-1);
                    indices.Add(x); indices.Add(y-1); indices.Add(x-1);
                }
            }
            if (mode is 1 or 7)
            {
                for (int j=0;j<(mobile?9:24);j++)
                {
                    V dir=Rad(j*2.3999f);
                    float f=Repeat(Noise(j+13)+u*.85f,1);
                    V p=a+dir*(rad*Noise(j+9)*.91f)+Up*(.03f+f*(.36f+Noise(j+7)));
                    Line(p,p+Up*.079f,dir*.023f,dir*.002f,ink*3,1-f);
                    Point(p,.067f,ink*3,1-f);
                }
            }
        }
    }
}
