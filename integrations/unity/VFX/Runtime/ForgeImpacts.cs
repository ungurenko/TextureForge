using System;
using System.IO;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;
using static UnityEngine.Mathf;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // Geometry and rotations are from an offline convex-body simulation. Sampling
    // interpolates positions and unit quaternions, without rebuilding a physics world.
    internal sealed class ForgeBreak
    {
        internal sealed class Cell
        {
            public V[] vertices, posed, centers;
            public Quaternion[] rotations;
            public int[] indices;
        }
        public readonly Cell[] cells;
        public readonly int frames;

        static void Check(bool ok)
        {
            if (!ok) throw new InvalidDataException("Malformed TextureForge fracture clip");
        }
        public ForgeBreak(Track track)
        {
            Check(!string.IsNullOrEmpty(track.physics) && track.physics.Length<=300000);
            using var stream = new MemoryStream(Convert.FromBase64String(track.physics),false);
            using var read = new BinaryReader(stream);
            Check(read.ReadUInt32()==0x31524654); // TFR1
            int count=read.ReadUInt16();
            frames=read.ReadUInt16();
            Check(count==track.count && count>=6 && count<=32 && frames>=2 && frames<=182);
            cells=new Cell[count];
            V Vector(float limit)
            {
                var point = new V(read.ReadSingle(),read.ReadSingle(),read.ReadSingle());
                Check(point.sqrMagnitude<=limit*limit);
                return point;
            }
            int triangles=0;
            for (int i=0;i<count;i++)
            {
                int n=read.ReadUInt16(), m=read.ReadUInt16();
                triangles+=m;
                Check(n>=4 && n<=128 && m>=4 && m<=256 && triangles<=2048);
                var cell=cells[i]=new Cell { vertices=new V[n],posed=new V[n],indices=new int[3*m],
                    centers=new V[frames],rotations=new Quaternion[frames] };
                for (int k=0;k<n;k++) cell.vertices[k]=Vector(15);
                for (int k=0;k<m*3;k++)
                {
                    cell.indices[k]=read.ReadUInt16();
                    Check(cell.indices[k]<n);
                }
                for (int k=0;k<frames;k++)
                {
                    cell.centers[k]=Vector(200);
                    var v=Vector(1.001f);
                    float w=read.ReadSingle();
                    Check(Abs(w*w+v.sqrMagnitude-1)<.002f);
                    cell.rotations[k]=new Quaternion(v.x,v.y,v.z,w);
                }
            }
            Check(stream.Position==stream.Length);
        }
    }

    // One world-space mesh for all fragments and one for the local refraction masks.
    // These are created on demand and share no per-camera global shader state.
    internal sealed class ForgeImpactBatch : IDisposable
    {
        readonly GameObject root;
        readonly Mesh mesh;
        readonly Material material;
        readonly MeshRenderer renderer;
        readonly List<V> positions=new List<V>();
        readonly List<Color> colors=new List<Color>();
        readonly List<Vector4> controls=new List<Vector4>();
        readonly List<Vector4> extra=new List<Vector4>();
        readonly List<V> local=new List<V>();
        readonly List<int> indices=new List<int>();
        float pad;
        public int Vertices => positions.Count;
        public int Instances { get; private set; }

        public ForgeImpactBatch(GameObject owner,string name,bool transparent=false)
        {
            var shader=Resources.Load<Shader>(name);
            if (!shader) throw new InvalidOperationException("Missing TextureForge shader "+name);
            material=new Material(shader) {name=name,hideFlags=HideFlags.DontSave};
            if (transparent) material.SetFloat("_Depth",0);
            mesh=new Mesh {name=name,hideFlags=HideFlags.DontSave,indexFormat=IndexFormat.UInt32};
            mesh.MarkDynamic();
            root=new GameObject(name) {layer=owner.layer,hideFlags=HideFlags.HideAndDontSave};
            if (owner.scene.IsValid() && owner.scene.isLoaded && owner.scene!=root.scene)
                UnityEngine.SceneManagement.SceneManager.MoveGameObjectToScene(root,owner.scene);
            renderer=ForgeBatch.Attach(root.transform,mesh,material);
            renderer.enabled=false;
        }

        public void Begin()
        {
            positions.Clear(); colors.Clear(); controls.Clear(); extra.Clear(); indices.Clear(); local.Clear();
            pad=0;
            Instances=0;
        }
        void Add(V p,Color ink,Vector4 uv,Vector4 info)
        {
            positions.Add(p); colors.Add(ink); controls.Add(uv); extra.Add(info);
        }
        public void Refraction(Track t,V center,float u,float weight)
        {
            if (weight<.002f || t.pixels<=0) return;
            int k=positions.Count;
            float kind=t.style=="heat"?1:t.style=="vortex"?2:t.style=="prism"?3:0;
            var info=new Vector4(t.pixels*weight,t.width,u,kind);
            var col=t.tint;
            col.a=Clamp01(weight);
            float rx=t.radius,ry=t.radius*t.aspect;
            pad=Max(pad,Sqrt(rx*rx+ry*ry));
            center+=V.up*t.height;
            Add(center,col,new Vector4(-1,-1,rx,ry),info);
            Add(center,col,new Vector4( 1,-1,rx,ry),info);
            Add(center,col,new Vector4(-1, 1,rx,ry),info);
            Add(center,col,new Vector4( 1, 1,rx,ry),info);
            indices.Add(k); indices.Add(k+1); indices.Add(k+2);
            indices.Add(k+1); indices.Add(k+3); indices.Add(k+2);
            Instances++;
        }

        public void Shatter(Track t,V origin,float u,bool reduced)
        {
            var clip=t.breakup;
            float age=Clamp01((u-t.split)/(1-t.split));
            float frame=age*(clip.frames-1);
            int k=Min((int)frame,clip.frames-2);
            float blend=frame-k;
            float materialId=t.style=="iron"?1:t.style=="pearl"?2:t.style=="gold"?3:t.style=="basalt"?4:0;
            var tint=t.tint;
            float glow=t.power*(1-SmoothStep(0,1,(age-.05f)/.77f));
            float emerge=t.split>0 ? SmoothStep(0,1,u/Min(t.split,.105f)) : 1;
            for (int i=0;i<clip.cells.Length;i++)
            {
                var body=clip.cells[i];
                float key=Repeat((i+1)*.618034f+t.seed*.0379f,1);
                // The reduced profile preserves original collision trajectories and the
                // outline of the intact surface, then retires small details earlier.
                float finish=reduced && i%2==1 ? .57f : .985f;
                float scale=emerge*(1-SmoothStep(0,1,(age-finish+.16f+key*.13f)/.16f));
                if (scale<=.001f) continue;
                V p=origin+V.LerpUnclamped(body.centers[k],body.centers[k+1],blend);
                var q=Quaternion.SlerpUnclamped(body.rotations[k],body.rotations[k+1],blend);
                float bottom=0;
                for (int j=0;j<body.vertices.Length;j++)
                {
                    var v=p+q*(body.vertices[j]*scale);
                    bottom=Min(bottom,v.y-origin.y);
                    body.posed[j]=v;
                }
                V lift=V.down*bottom;
                var info=new Vector4(materialId,key,glow,scale);
                var faces=body.indices;
                // Both caps have the same topology. Suppress the internal fan
                // diagonals so the bevel follows the broken cell, not each triangle.
                int m=body.vertices.Length/2;
                float Edge(int x,int y)
                {
                    if ((x<m)!=(y<m)) return x%m==y%m ? 0 : 2;
                    int d=Abs(x-y);
                    return d==1 || d==m-1 ? 0 : 2;
                }
                for (int j=0;j<faces.Length;j+=3)
                {
                    int start=positions.Count;
                    var a=body.posed[faces[j]]+lift;
                    var b=body.posed[faces[j+1]]+lift;
                    var c=body.posed[faces[j+2]]+lift;
                    int x=faces[j],y=faces[j+1],z=faces[j+2];
                    var mask=new Vector4(Edge(y,z),Edge(z,x),Edge(x,y),age);
                    Add(a,tint,mask+new Vector4(1,0,0,0),info);
                    Add(b,tint,mask+new Vector4(0,1,0,0),info);
                    Add(c,tint,mask+new Vector4(0,0,1,0),info);
                    local.Add(body.vertices[x]);
                    local.Add(body.vertices[y]);
                    local.Add(body.vertices[z]);
                    indices.Add(start); indices.Add(start+1); indices.Add(start+2);
                }
                Instances++;
            }
        }

        public void End()
        {
            renderer.enabled=positions.Count>0;
            if (!renderer.enabled) return;
            mesh.Clear(false);
            mesh.SetVertices(positions);
            mesh.SetColors(colors);
            mesh.SetUVs(0,controls);
            mesh.SetUVs(1,extra);
            if (local.Count>0) mesh.SetUVs(2,local);
            mesh.SetTriangles(indices,0,true);
            if (pad>0)
            {
                var bounds=mesh.bounds;
                bounds.Expand(2*pad);
                mesh.bounds=bounds;
            }
        }
        public void Hide() { Begin(); if (renderer) renderer.enabled=false; }
        public void Dispose()
        {
            Hide();
            ForgeRenderer.Destroy(root);
            ForgeRenderer.Destroy(material);
            ForgeRenderer.Destroy(mesh);
        }
    }
}
