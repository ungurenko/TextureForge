using System;
using UnityEngine;
using static UnityEngine.Mathf;
using Stage = TextureForge.VFX.ForgeDirector.Stage;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // One colour/depth pass shared by atmosphere, cuts and body accents. The
    // scene owns its presentation clock. UI, transparent spells and HUD stay crisp.
    internal sealed class ForgeGrade
    {
        internal Vector4 mood, sky, light, origin, impact, transition, strike;
        internal readonly Vector4[] anchors=new Vector4[12], paint=new Vector4[12], ends=new Vector4[12], masks=new Vector4[12];
        internal int count;
        internal float focus,blur;
        internal bool Active => count>0 || mood.x>.001f || impact.w>.001f || transition.x>.001f || blur>.001f;
        internal void Reset()
        {
            count=0; mood=sky=light=origin=impact=transition=strike=default;
            focus=blur=0;
        }
        internal void Set(Track t,float gain,V center)
        {
            if (gain<mood.x) return;
            float mode=t.style switch { "furnace"=>1, "deep"=>2,"dawn"=>3,"foundry"=>4,"storm"=>5,"frost"=>6,_=>0 };
            mood=new Vector4(gain,t.exposure,t.saturation,t.fog);
            sky=new Vector4(t.tint.r,t.tint.g,t.tint.b,t.tintAmount);
            light=new Vector4(t.shafts,t.glow,t.shadow,mode);
            origin=new Vector4(center.x,center.y+t.height,center.z,t.radius);
        }
        internal void Impact(Track t,float strength,V at,bool local)
        {
            if (strength*t.power<=impact.w) return;
            impact=new Vector4(t.tint.r,t.tint.g,t.tint.b,Clamp01(strength*t.power));
            strike=new Vector4(at.x,at.y,at.z,local ? 2-strength:0);
        }
        internal void Highlight(Stage s,Track t,int i,V position,float gain,float u)
        {
            if (count>=anchors.Length || gain<=.001f) return;
            anchors[count]=new Vector4(position.x,position.y+t.height,position.z,t.radius);
            paint[count]=new Vector4(t.tint.r,t.tint.g,t.tint.b,gain);
            if (t.style=="temper")
            {
                V b=s.Point(t.to,i);
                ends[count]=new Vector4(b.x,b.y+t.height,b.z,t.radius);
            }
            masks[count]=new Vector4(t.style=="fissure"?1:t.style=="dissolve"?2:t.style=="heat"?3:t.style=="temper"?4:0,u,t.width,t.seed);
            count++;
        }
        internal void Transition(string name,float seconds)
        {
            int mode=name switch { "veil"=>1,"flash"=>2,"wing"=>3,"smoke"=>4,_=>0 };
            if (mode==0) return;
            float u=seconds/(mode==2?.047f:.118f);
            transition=new Vector4(1-SmoothStep(0,1,Abs(u)),u,mode,0);
        }
    }

    internal sealed class ForgeScreen : IDisposable
    {
        readonly Mesh mesh;
        readonly MeshRenderer renderer;
        readonly Material mat;
        public bool Visible => renderer && renderer.enabled;

        public ForgeScreen(GameObject owner)
        {
            var shader=Resources.Load<Shader>("TFStage");
            if (!shader) throw new InvalidOperationException("Missing TFStage.shader");
            mat=new Material(shader) { hideFlags=HideFlags.DontSave };
            mesh=new Mesh { name="Combat atmosphere",hideFlags=HideFlags.DontSave,
                vertices=new V[] { new V(-1,-1,0), new V(3,-1,0), new V(-1,3,0) },
                triangles=new int[] {0,1,2}, bounds=new Bounds(V.zero,V.one*5000) };
            renderer=ForgeBatch.Attach(owner.transform,mesh,mat);
            renderer.allowOcclusionWhenDynamic=false;
            Hide();
        }
        public void Draw(Stage s,ForgeGrade g,float now)
        {
            renderer.enabled=true;
            mat.SetVector("_Mood",g.mood);
            mat.SetVector("_SkyInk",g.sky);
            mat.SetVector("_LightFx",g.light);
            mat.SetVector("_OriginFx",g.origin);
            mat.SetVector("_Beat",g.impact);
            mat.SetVector("_Strike",g.strike);
            mat.SetVector("_CutFx",g.transition);
            mat.SetVector("_LensFx",new Vector4(Max(.2f,g.focus),g.blur,now,g.count));
            if (g.count>0)
            {
                mat.SetVectorArray("_Anchors",g.anchors);
                mat.SetVectorArray("_Ends",g.ends);
                mat.SetVectorArray("_Pigments",g.paint);
                mat.SetVectorArray("_Masks",g.masks);
            }
        }
        public void Hide() { if (renderer) renderer.enabled=false; }
        public void Dispose()
        {
            if (renderer) ForgeRenderer.Destroy(renderer.gameObject);
            ForgeRenderer.Destroy(mesh);
            ForgeRenderer.Destroy(mat);
        }
    }
}
