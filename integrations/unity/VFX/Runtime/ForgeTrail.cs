using System;
using UnityEngine;
using static UnityEngine.Mathf;
using Stage = TextureForge.VFX.ForgeDirector.Stage;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // Each ribbon follows both ends of a real weapon. A parked clock contributes
    // only one sample, and a discontinuity never draws a line across the arena.
    internal sealed class ForgeTrail
    {
        const int Capacity=24;
        struct Slice { public float time; public V root,tip; }
        readonly Slice[] buffer=new Slice[Capacity];
        int head, length;
        public void Reset() { length=head=0; }

        public void Draw(ForgeShapes shapes,Stage s,Track t,float now,V a,V b,float gain)
        {
            bool smear=t.style=="smear";
            int span=Min(s.reduced?5:Capacity-1,Max(2,t.count));
            float life=Clamp(t.width,.032f,.38f);
            if (length>0 && ((buffer[head].tip-b).sqrMagnitude>16 || now-buffer[head].time>life)) Reset();
            if (length==0 || now>buffer[head].time+.0001f)
            {
                head=(head+1)%Capacity;
                length=Min(Capacity,length+1);
            }
            buffer[head]=new Slice { time=now,root=a,tip=b };
            V p=a,q=b;
            if (smear) p=V.Lerp(a,b,.1f);
            for (int j=1;j<length && j<=span;j++)
            {
                var old=buffer[(head-j+Capacity)%Capacity];
                float age=now-old.time;
                if (age>life || age<0) break;
                float alpha=gain*Pow(1-age/life,1.35f);
                V drift=s.ForceAt(old.tip,age)*age*.46f;
                V tip=old.tip+drift;
                V root=V.Lerp(old.root+drift,tip,smear ? age/life*.3f : .45f+age/life*.48f);
                shapes.Sweep(p,q,root,tip,alpha,t.tint,smear);
                p=root; q=tip;
            }
        }
    }

    // Snapshot the already deformed skinned mesh. The pooled copies keep the
    // transform and silhouette at capture time, including nonuniform root scale.
    internal sealed class ForgeEcho : IDisposable
    {
        readonly Mesh[] meshes=new Mesh[4];
        readonly MeshRenderer[] renderers=new MeshRenderer[4];
        readonly Material[] materials=new Material[4];
        readonly float[] times=new float[4];
        readonly GameObject owner;
        readonly Shader shader;
        float last=-1;
        int next;
        bool active;
        public int Vertices { get; private set; }

        public ForgeEcho(GameObject owner)
        {
            this.owner=owner;
            shader=Resources.Load<Shader>("TFEcho");
            if (!shader) throw new InvalidOperationException("Missing TFEcho.shader");
            Reset();
        }
        public void Begin() { active=false; Vertices=0; }
        public void End() { if (!active && last>=0) Reset(); }
        public void Reset()
        {
            Begin();
            next=0; last=-1;
            for (int j=0;j<times.Length;j++)
            {
                times[j]=-1;
                if (renderers[j]) renderers[j].enabled=false;
            }
        }

        public void Sample(Stage s,Track t,float now,float weight)
        {
            if (!s.skin.sharedMesh) return;
            active=true;
            int n=Clamp(t.count,1,meshes.Length);
            float life=Clamp(t.width,.065f,.4f);
            if (last<0 || now-last>=life/n)
            {
                int j=next%n;
                if (!meshes[j])
                {
                    meshes[j]=new Mesh { name="Echo pose", hideFlags=HideFlags.DontSave };
                    meshes[j].MarkDynamic();
                    materials[j]=new Material(shader) { hideFlags=HideFlags.DontSave };
                    renderers[j]=ForgeBatch.Attach(owner.transform,meshes[j],materials[j]);
                    int count=s.skin.sharedMesh.subMeshCount;
                    if (count>1)
                    {
                        var slots=new Material[count];
                        Array.Fill(slots,materials[j]);
                        renderers[j].sharedMaterials=slots;
                    }
                }
                var pose=renderers[j].transform;
                var skin=s.skin.transform;
                pose.SetPositionAndRotation(skin.position,skin.rotation);
                V scale=owner.transform.lossyScale;
                V size=skin.lossyScale;
                pose.localScale=new V(size.x/scale.x,size.y/scale.y,size.z/scale.z);
                s.skin.BakeMesh(meshes[j],false);
                times[j]=now; last=now; next=(j+1)%n;
            }
            for (int j=0;j<meshes.Length;j++)
            {
                if (!renderers[j]) continue;
                float u=(now-times[j])/life;
                bool show=times[j]>=0 && u>.001f && u<1 && j<n;
                renderers[j].enabled=show;
                if (!show) continue;
                Color ink=t.tint;
                ink.a=weight*(1-u)*.58f;
                materials[j].SetVector("_Echo",new Vector4(ink.r,ink.g,ink.b,ink.a));
                Vertices+=meshes[j].vertexCount;
            }
        }
        public void Dispose()
        {
            for (int j=0;j<meshes.Length;j++)
            {
                if (renderers[j]) ForgeRenderer.Destroy(renderers[j].gameObject);
                if (meshes[j]) ForgeRenderer.Destroy(meshes[j]);
                if (materials[j]) ForgeRenderer.Destroy(materials[j]);
            }
        }
    }
}
