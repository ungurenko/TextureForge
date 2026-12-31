using System;
using System.Collections.Generic;
using UnityEngine;
using static UnityEngine.Mathf;
using Stage = TextureForge.VFX.ForgeDirector.Stage;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // One bounded, open stage per director. The vault, ground, piers and cornices
    // are in world space. Real bones and terrain occlude them with the scene depth.
    internal sealed class ForgeWorld : IDisposable
    {
        readonly Mesh mesh;
        readonly MeshRenderer renderer;
        readonly Material mat;
        public int Vertices => mesh.vertexCount;

        static Mesh Vault()
        {
            var points=new List<V>(4096);
            var paint=new List<Vector4>(4096);
            var triangles=new List<int>(6144);
            void Quad(V a,V b,V c,V d,float type,float id)
            {
                int n=points.Count;
                points.Add(a); points.Add(b); points.Add(c); points.Add(d);
                paint.Add(new Vector4(0,0,type,id)); paint.Add(new Vector4(1,0,type,id));
                paint.Add(new Vector4(1,1,type,id)); paint.Add(new Vector4(0,1,type,id));
                triangles.Add(n); triangles.Add(n+2); triangles.Add(n+1);
                triangles.Add(n); triangles.Add(n+3); triangles.Add(n+2);
            }
            V Radial(float r,float angle,float y) => new V(r*Sin(angle),y,r*Cos(angle));
            // A silhouette is still correct when a free camera orbits beyond 180 degrees.
            for (int j=0;j<64;j++)
            {
                float a=j*PI/32, b=(j+1)*PI/32;
                Quad(Radial(1.42f,a,-1.45f),Radial(1.42f,b,-1.45f),Radial(1.42f,b,1.45f),Radial(1.42f,a,1.45f),0,j);
            }
            V x=V.right*1.43f,z=V.forward*1.43f;
            V ceiling=V.up*1.449f;
            Quad(ceiling-x-z,ceiling+x-z,ceiling+x+z,ceiling-x+z,0,0);
            Quad(-ceiling-x-z,-ceiling+x-z,-ceiling+x+z,-ceiling-x+z,0,0);
            float[] levels={-.24f,-.04f,.012f,.026f,.034f,.07f,.078f,.09f,.38f,.395f,.405f,.47f,.482f,.499f,.505f,.92f};
            float[] flares={1.18f,1.18f,1.5f,1.5f,1.34f,1.34f,1.05f,.95f,.72f,1.05f,1.12f,1.12f,1.26f,1.26f,.75f,.5f};
            for (int j=0;j<15;j++)
            {
                float az=(j+.37f)*2*PI/15;
                float high=.79f+.21f*Sin(j*93.23f);
                V center=Radial(.81f+.081f*Cos(j*72.3f),az,0);
                for (int k=0;k<8;k++)
                {
                    float s=az+(k+.5f)*PI*.25f;
                    V Corner(int m,int side) => center+Radial(.053f*flares[m],s+side*PI*.25f,levels[m]*high);
                    for (int h=0;h<levels.Length-1;h++)
                    {
                        float material=h is 2 or 5 or 9 or 12 ? 3 : h==7?4:2;
                        Quad(Corner(h,0),Corner(h,1),Corner(h+1,1),Corner(h+1,0),material,j+k*.01f);
                    }
                }
            }
            // The floor is lit from below. Keep it just beneath the real contact plane.
            V floor=V.down*.0008f;
            Quad(floor-x-z,floor+x-z,floor+x+z,floor-x+z,1,0);
            var mesh=new Mesh{name="Combat vault",hideFlags=HideFlags.DontSave};
            mesh.SetVertices(points); mesh.SetUVs(0,paint); mesh.SetTriangles(triangles,0);
            return mesh;
        }

        public ForgeWorld(GameObject owner)
        {
            var shader=Resources.Load<Shader>("TFWorld");
            if (!shader) throw new InvalidOperationException("Missing TFWorld.shader");
            mat=new Material(shader){hideFlags=HideFlags.DontSave};
            mesh=Vault();
            renderer=ForgeBatch.Attach(owner.transform,mesh,mat);
            Hide();
        }
        public void Draw(Stage s,Track t,float u,float weight)
        {
            V center=s.Point(t.from,0);
            center.y=s.floor.y-.014f;
            float radius=Min(t.span,s.lens.farClipPlane*.47f);
            renderer.transform.SetPositionAndRotation(center,s.attackAxis);
            renderer.transform.localScale=V.one*radius;
            int style=t.style switch { "abyss"=>1,"dawn"=>2,"void"=>3,"bridge"=>4,_=>0 };
            float detail=Min(s.reduced?.45f:2,t.detail);
            mat.SetVector("_WorldInfo",new Vector4(style,u*t.duration*t.speed,t.horizon,detail));
            mat.SetVector("_WorldLight",new Vector4(t.tint.r,t.tint.g,t.tint.b,weight));
            renderer.enabled=true;
        }
        public void Hide() { if (renderer) renderer.enabled=false; }
        public void Dispose()
        {
            if (renderer) ForgeRenderer.Destroy(renderer.gameObject);
            ForgeRenderer.Destroy(mesh); ForgeRenderer.Destroy(mat);
        }
    }

    // Only the visible pose is sampled. A projection owns no animation controller,
    // battle component, input, colliders, shadows or audio source.
    internal sealed class ForgeProjection : IDisposable
    {
        readonly Mesh mesh;
        readonly MeshRenderer renderer;
        readonly Material mat;
        int materials;
        public int Vertices => mesh.vertexCount;
        public ForgeProjection(GameObject owner)
        {
            var shader=Resources.Load<Shader>("TFProjection");
            if (!shader) throw new InvalidOperationException("Missing TFProjection.shader");
            mat=new Material(shader){hideFlags=HideFlags.DontSave};
            mesh=new Mesh{name="Combat projection",hideFlags=HideFlags.DontSave};
            mesh.MarkDynamic();
            renderer=ForgeBatch.Attach(owner.transform,mesh,mat);
            Hide();
        }
        public void Draw(SkinnedMeshRenderer source,V pin,V at,Quaternion turn,float scale,Track t,float strength,float u,ForgeDirector.ProjectionPaint paint)
        {
            if (strength<.0005f || !source.sharedMesh) return;
            source.BakeMesh(mesh,false);
            var solid=t.style=="titan";
            mat.SetFloat("_DepthWrite",solid?1:0);
            mat.SetVector("_Finish",paint.bands);
            mat.SetTexture("_Heat",paint.mask?paint.mask:Texture2D.blackTexture);
            mat.renderQueue=solid?2481:2991;
            if (materials!=mesh.subMeshCount)
            {
                materials=mesh.subMeshCount;
                var passes=new Material[materials];
                for (int j=0;j<passes.Length;j++) passes[j]=mat;
                renderer.sharedMaterials=passes;
            }
            var basis=source.transform;
            // Scale and rotate around the sampled socket. The fist still meets
            // the same guard point when the projection is many times larger.
            renderer.transform.SetPositionAndRotation(at+turn*(basis.position-pin)*scale,turn*basis.rotation);
            mat.SetVector("_Pin",new Vector4(at.x,at.y,at.z,t.falloff>0 ? 1/t.falloff:0));
            var ownerScale=renderer.transform.parent.lossyScale;
            renderer.transform.localScale=new V(scale/ownerScale.x,scale/ownerScale.y,scale/ownerScale.z);
            mat.SetVector("_Pigment",new Vector4(t.tint.r,t.tint.g,t.tint.b,strength));
            mat.SetVector("_TimeStyle",new Vector4(u,t.style=="titan"?1:t.style=="double"?2:0,
                mesh.bounds.min.y,1/Max(mesh.bounds.size.y,.01f)));
            renderer.enabled=true;
        }
        public void Hide() { if (renderer) renderer.enabled=false; }
        public void Dispose()
        {
            if (renderer) ForgeRenderer.Destroy(renderer.gameObject);
            ForgeRenderer.Destroy(mesh); ForgeRenderer.Destroy(mat);
        }
    }
}
