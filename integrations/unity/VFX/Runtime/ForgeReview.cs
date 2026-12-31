using System;
using UnityEngine;
using UnityEngine.Rendering;

namespace TextureForge.VFX
{
    // Opt-in capture only. Render the same skinned silhouettes alone and together
    // using the live camera. The last panel includes all visible occluders.
    public sealed class ForgeReview : IDisposable
    {
        public const int Width=224, Height=126;
        readonly RenderTexture buffer;
        readonly Texture2D read;
        readonly CommandBuffer commands;
        readonly Material caster, subject, other;
        readonly Mesh[] meshes=new Mesh[18];
        readonly byte[] runs=new byte[Width*Height];
        public int CasterPixels { get; private set; }
        public int TargetPixels { get; private set; }
        public int FullCaster { get; private set; }
        public int FullTarget { get; private set; }
        public string Mask { get; private set; }

        public ForgeReview()
        {
            var shader=Resources.Load<Shader>("TFMatte");
            if (!shader) throw new InvalidOperationException("Missing TFMatte.shader");
            Material Make(Color c)
            {
                var mat=new Material(shader){hideFlags=HideFlags.DontSave};
                mat.SetColor("_IdColor",c);
                return mat;
            }
            caster=Make(Color.red); subject=Make(Color.green); other=Make(Color.blue);
            buffer=new RenderTexture(Width*3,Height,24,RenderTextureFormat.ARGB32,RenderTextureReadWrite.Linear)
                {hideFlags=HideFlags.DontSave,name="Combat review"};
            buffer.Create();
            read=new Texture2D(Width*3,Height,TextureFormat.RGBA32,false,true){hideFlags=HideFlags.DontSave};
            commands=new CommandBuffer {name="Combat silhouette review"};
        }
        void Draw(int i,SkinnedMeshRenderer skin,Material mat,int slot)
        {
            if (!skin || !skin.enabled || skin.forceRenderingOff || !skin.gameObject.activeInHierarchy || !skin.sharedMesh) return;
            var mesh=meshes[i] ??=new Mesh{hideFlags=HideFlags.DontSave};
            skin.BakeMesh(mesh,false);
            // The rig scale is already present in the deformed bones. A second
            // scale here would shrink a small hero and enlarge a boss.
            var basis=skin.transform;
            var matrix=Matrix4x4.TRS(basis.position,basis.rotation,Vector3.one);
            for (int j=0;j<mesh.subMeshCount;j++)
            {
                if (slot>=0)
                {
                    commands.SetViewport(new Rect(Width*slot,0,Width,Height));
                    commands.DrawMesh(mesh,matrix,mat,j,0);
                }
                commands.SetViewport(new Rect(Width*2,0,Width,Height));
                commands.DrawMesh(mesh,matrix,mat,j,0);
            }
        }
        public void Capture(ForgeDirector.Stage s,SkinnedMeshRenderer[] extras=null,int count=0)
        {
            if (s==null || !s.lens || count<0 || count>16 || count>(extras?.Length??0))
                throw new ArgumentException("Expected a live camera and zero to sixteen additional silhouettes");
            var prev=RenderTexture.active;
            try
            {
                commands.Clear();
                commands.SetRenderTarget(buffer);
                commands.ClearRenderTarget(true,true,Color.black);
                commands.SetViewProjectionMatrices(s.lens.worldToCameraMatrix,s.lens.projectionMatrix);
                Draw(0,s.skin,caster,0);
                if (s.count>0) Draw(1,s.targets[0].skin,subject,1);
                for (int i=0;i<Math.Min(16,count);i++) Draw(i+2,extras[i],other,-1);
                Graphics.ExecuteCommandBuffer(commands);
                RenderTexture.active=buffer;
                read.ReadPixels(new Rect(0,0,Width*3,Height),0,0,false);
                var pixels=read.GetRawTextureData<Color32>();
                CasterPixels=TargetPixels=FullCaster=FullTarget=0;
                int prior=-1, span=0, len=0;
                for (int y=Height-1;y>=0;y--)
                for (int x=0;x<Width;x++)
                {
                    int i=y*Width*3+x;
                    var p=pixels[i+2*Width];
                    // Separate atlas viewports can round an edge differently by a
                    // subpixel. Union the isolated and confirmed visible coverage.
                    if (pixels[i].r>127 || p.r>127) FullCaster++;
                    if (pixels[i+Width].g>127 || p.g>127) FullTarget++;
                    int id=p.r>127?1:p.g>127?2:p.b>127?3:0;
                    if (id==1) CasterPixels++;
                    if (id==2) TargetPixels++;
                    if (id!=prior || span==64)
                    {
                        if (span>0) runs[len++]=(byte)((prior<<6)|(span-1));
                        prior=id; span=0;
                    }
                    span++;
                }
                if (span>0) runs[len++]=(byte)((prior<<6)|(span-1));
                Mask=Convert.ToBase64String(runs,0,len);
            }
            finally { RenderTexture.active=prev; }
        }
        public void Dispose()
        {
            commands.Release(); buffer.Release();
            ForgeRenderer.Destroy(buffer); ForgeRenderer.Destroy(read);
            ForgeRenderer.Destroy(caster); ForgeRenderer.Destroy(subject); ForgeRenderer.Destroy(other);
            foreach (var m in meshes) if (m) ForgeRenderer.Destroy(m);
        }
    }
}
