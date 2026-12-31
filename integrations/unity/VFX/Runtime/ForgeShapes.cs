using System;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;
using static UnityEngine.Mathf;
using Clip = TextureForge.VFX.ForgeComposition.Clip;
using Frame = TextureForge.VFX.ForgeComposition.Frame;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // One dynamic, world-space mesh per composition. All samples derive from local
    // clip time, even ribbon history. A seek never depends on earlier render calls.
    internal sealed partial class ForgeShapes : IDisposable
    {
        private const float Tau = 2*PI;
        private static readonly V Up = V.up;
        private readonly GameObject root;
        private readonly Mesh mesh;
        private readonly Material material;
        private readonly MeshRenderer renderer;
        private readonly List<V> positions = new List<V>(4096);
        private readonly List<Color> colors = new List<Color>(4096);
        private readonly List<Vector4> uv = new List<Vector4>(4096);
        private readonly List<int> indices = new List<int>(8192);
        private Color ink, highlight;
        private V center;
        private float angle, size, age, opacity, seed, targetRadius, radiusScale;
        private bool mobile;
        private int n;

        public ForgeShapes(GameObject owner)
        {
            Shader shader = Resources.Load<Shader>("TFComposer");
            if (!shader) throw new InvalidOperationException("Missing TFComposer.shader");
            root = new GameObject("TextureForge • score") { layer=owner.layer, hideFlags=HideFlags.HideAndDontSave };
            if (owner.scene.IsValid() && owner.scene.isLoaded && owner.scene!=root.scene)
                SceneManager.MoveGameObjectToScene(root,owner.scene);
            mesh = new Mesh { name="Composer", hideFlags=HideFlags.DontSave, indexFormat=IndexFormat.UInt32 };
            mesh.MarkDynamic();
            material = new Material(shader) { hideFlags=HideFlags.DontSave };
            renderer = ForgeBatch.Attach(root.transform,mesh,material);
        }

        public void Begin(bool reduced, float multiplier)
        {
            mobile = reduced;
            targetRadius = multiplier > 0 ? Clamp(multiplier,.25f,4f) : 1;
            positions.Clear(); colors.Clear(); uv.Clear(); indices.Clear();
        }

        public void End()
        {
            renderer.enabled=positions.Count>0;
            if (!renderer.enabled) return;
            mesh.Clear(false);
            mesh.SetVertices(positions);
            mesh.SetColors(colors);
            mesh.SetUVs(0,uv);
            mesh.SetTriangles(indices,0,true);
        }

        public void Hide() { if (renderer) renderer.enabled=false; }
        public void Dispose()
        {
            Hide();
            ForgeRenderer.Destroy(root);
            ForgeRenderer.Destroy(material);
            ForgeRenderer.Destroy(mesh);
        }

        private static V Rad(float a) => new V(Cos(a),0,Sin(a));
        private static float Noise(float key) => Repeat(Sin(key*23.714f)*153.681f,1);
        private void Put(V p, Color c, float alpha, Vector4 paint = default)
        {
            c.a = Clamp01(opacity*alpha);
            positions.Add(p); colors.Add(c); uv.Add(paint);
        }
        private void Quad()
        {
            int k=positions.Count-4;
            indices.Add(k); indices.Add(k+1); indices.Add(k+2);
            indices.Add(k+2); indices.Add(k+1); indices.Add(k+3);
        }
        private void Point(V p,float r,Color c,float a)
        {
            Put(p,c,a,new Vector4(-1,-1,r,2)); Put(p,c,a,new Vector4(1,-1,r,2));
            Put(p,c,a,new Vector4(-1,1,r,2)); Put(p,c,a,new Vector4(1,1,r,2));
            Quad();
        }
        private void Line(V p,V q,V w,V v,Color c,float a)
        {
            var left=new Vector4(-1,0,0,1);
            var right=new Vector4(1,0,0,1);
            Put(p-w,c,a,left); Put(p+w,c,a,right); Put(q-v,c,a,left); Put(q+v,c,a,right);
            Quad();
        }
        private void Strip(V p,V q,V r,V s,Color a,Color b,float coverage)
        {
            Put(p,a,coverage); Put(q,b,coverage); Put(r,a,coverage); Put(s,b,coverage);
            Quad();
        }

        // A continuous surface coordinate across adjacent sections keeps the
        // enamel, fissures and fine veins stable while the silhouette bends.
        private void Surface(V p,V q,V r,V s,float u,float v,float lane,float variant,float kind)
        {
            Put(p,ink,1,new Vector4(lane,u,variant,kind));
            Put(q,ink,1,new Vector4(lane+1,u,variant,kind));
            Put(r,ink,1,new Vector4(lane,v,variant,kind));
            Put(s,ink,1,new Vector4(lane+1,v,variant,kind));
            Quad();
        }

        public void Draw(Clip l,Frame f,float time,V source,V target)
        {
            age=time;
            radiusScale=l.anchor=="target" ? targetRadius : 1;
            ink=l.tint;
            highlight=Color.Lerp(ink,Color.white,.58f);
            opacity=f.alpha;
            angle=f.spin*Deg2Rad;
            size=f.scale;
            seed=l.seed%65521*.00431f;
            center=f.Point(source,target);
            n=l.count;
            switch(l.shape)
            {
                case "ring": Rings(); break;
                case "burst": Sparks(); break;
                case "ribbon": Ribbons(l,source,target); break;
                case "wing": Wings(); break;
                case "jaw": Jaws(); break;
                case "tendril": Tendrils(); break;
            }
        }

        private void Rings()
        {
            int steps=mobile?32:72;
            for (int j=0;j<n;j++)
            {
                float radius=size*radiusScale*(1-.38f*j/n);
                float start=angle*((j&1)==0?1:-1)+seed+2.4f*j;
                float span=j==0?Tau:Tau*(.3f+.55f*Noise(j+seed));
                for (int i=0;i<steps;i++)
                {
                    V d=Rad(start+span*i/steps), e=Rad(start+span*(i+1)/steps);
                    V p=center+d*radius, q=center+e*radius;
                    float a=j==0?.93f:Sin(PI*i/steps)*.73f;
                    float w=(j==0?.039f:.018f)*size;
                    Line(p,q,d*w,e*w,ink*1.6f,a);
                    if (j==0 && i%(steps/8)==0)
                    {
                        Line(p-d*w,p+d*w*2,V.Cross(d,Up)*w*.49f,V.Cross(d,Up)*w*.23f,highlight,a);
                        Point(p,.065f*size,ink,a);
                    }
                }
            }
        }

        private void Sparks()
        {
            for (int i=0;i<n;i++)
            {
                float k=seed+i, a=angle+i*2.39996f+seed;
                V d=Rad(a)*(.46f+.62f*Noise(k+2))+Up*(Noise(k)*1.12f-.24f-age*.35f);
                V p=center+d*size;
                V w=Rad(a+PI/2)*(.018f*size);
                Line(p-d*size*.14f,p,w*.03f,w,ink,.91f);
                Point(p,(.029f+.064f*Noise(k+7))*size,highlight,1);
            }
        }

        private void Ribbons(Clip l,V a,V b)
        {
            int steps=mobile?12:26;
            for (int j=0;j<n;j++)
            {
                V prev=default, width=default;
                for (int i=0;i<=steps;i++)
                {
                    float part=(float)i/steps;
                    float t=Max(0,age-.32f*(1-part));
                    Frame f=l.At(t);
                    float phi=Tau*(j/(float)n+1.6f*t)+seed+f.spin*Deg2Rad;
                    V p=f.Point(a,b)+(j==0?V.zero:new V(0,Sin(phi),Cos(phi))*f.scale*.13f);
                    V w=(Up+Rad(phi)*.33f)*(.054f*f.scale*part);
                    if (i>0) Line(prev,p,width,w,ink*1.7f,part);
                    prev=p; width=w;
                }
                Point(prev,.115f*size,highlight,1);
            }
        }

        // Curved crystal vanes with a warm spine and independently shaded facets.
        private void Wings()
        {
            for (int side=-1;side<=1;side+=2)
            for (int i=0;i<n;i++)
            {
                float f=(i+.5f)/n;
                float a=angle+1.05f-1.42f*f+.065f*Sin(6*age+seed+i*.29f);
                V outward=V.right*side;
                V rootPoint=center+size*(outward*(.10f+f*.42f)+Up*(.03f+.18f*Sin(f*PI))+V.forward*.17f);
                V dir=outward*Cos(a)+Up*Sin(a);
                V width=Up*Cos(a)-outward*Sin(a);
                float len=size*(1.27f-.75f*f+.09f*Noise(i+seed));
                V tip=rootPoint+len*(dir+Up*(.16f+.15f*Sin(age*5))+V.forward*f*.16f);
                float thick=len*Clamp(1.11f/n,.046f,.16f);
                V spine=rootPoint, rim=rootPoint, edge=rootPoint;
                int steps=mobile?5:10;
                for(int j=1;j<=steps;j++)
                {
                    float t=(float)j/steps, arch=Sin(t*PI);
                    V mid=V.Lerp(rootPoint,tip,t)+len*arch*(width*(.036f-.18f*f)+outward*.12f);
                    float r=thick*arch*(1.3f-.71f*t);
                    V front=mid+width*r, back=mid-width*r*(j%2==0?.58f:.79f);
                    V shaft=mid-V.forward*r*.55f;
                    Strip(rim,spine,front,shaft,ink*(.16f+t*.71f),highlight*(.25f+t*.85f),.8f);
                    Strip(spine,edge,shaft,back,ink*(.31f+t),ink*.12f,.88f);
                    Line(spine,shaft,width*thick*.19f,width*thick*(.20f-.16f*t),highlight,.84f);
                    Line(rim,front,width*thick*.19f,width*thick*.15f,ink*2,.7f);
                    if(!mobile) Line(spine,back,width*.009f,width*.003f,highlight,.68f*arch);
                    rim=front; edge=back; spine=shaft;
                }
                Point(tip,size*(.045f+.03f*Noise(seed+i)),highlight,.93f);
            }
        }

        private void Jaws()
        {
            float bite=SmoothStep(0,1,InverseLerp(.235f,.412f,age))*(1-SmoothStep(0,1,InverseLerp(.54f,.95f,age)));
            int steps=mobile?5:9;
            for (int side=0;side<2;side++)
            for (int i=0;i<n;i++)
            {
                float f=(i+.5f)/n, arch=Sin(PI*f);
                float a=angle+side*PI+(f-.5f)*1.94f;
                V d=Rad(a), across=Rad(a+PI/2);
                float variance=Noise(i+side*18+seed);
                float h=size*(.61f+.81f*arch+.32f*variance)*((i&1)==0?1:.73f);
                float r=size*Min(.225f,1.12f/n);
                V p=center+d*(size*(1.17f-.22f*bite));
                V mid=p+Up*size*(.14f+.16f*variance);
                V w=across*r, ridge=d*r;
                Color basalt=new Color(.018f,.008f,.023f);
                Strip(p-w*1.6f,p+ridge*2,mid-w,mid+ridge,basalt,ink*.11f,1);
                Strip(p+ridge*2,p+w*1.6f,mid+ridge,mid+w,basalt*2,ink*.055f,1);
                Line(mid-w,mid+ridge,Up*r*.24f,Up*r*.39f,ink*2.7f,1);
                Line(mid+ridge,mid+w,Up*r*.43f,Up*r*.08f,ink*2,1);
                V left=mid-w, right=mid+w, spine=mid+ridge;
                for (int j=1;j<=steps;j++)
                {
                    float u=(float)j/steps;
                    float curve=.29f*Sin(PI*u)-(.10f+.51f*bite)*u*u;
                    V c=mid+h*(d*curve+Up*(u-.14f*u*u*bite))+across*(variance-.5f)*u*r;
                    V normal=(d+Up*(u*1.62f-.65f)).normalized;
                    float radius=r*(1-u*u)*(.92f+.24f*Sin(5*u));
                    V l=c-across*radius, k=c+across*radius, top=c+normal*radius*1.2f;
                    float last=(float)(j-1)/steps;
                    // Submit the inner face before the lit outer facets.
                    Surface(right,left,k,l,last,u,0,variance,3);
                    Surface(left,spine,l,top,last,u,-1,variance,3);
                    Surface(spine,right,top,k,last,u,0,variance,3);
                    Line(left,l,w*.2f,w*(1-u)*.3f,ink*(1+u*2),.82f);
                    if(!mobile) Line(spine,top,across*radius*.32f,across*radius*.26f,ink*(.19f+u),.64f);
                    left=l; right=k; spine=top;
                }
                Point(spine,size*.096f,ink*2,.85f);
            }
        }

        private void Tendrils()
        {
            int steps=mobile?18:36;
            Color pearl=Color.Lerp(ink,new Color(.07f,1,.95f),.76f);
            for(int i=0;i<n;i++)
            {
                float a=angle+Tau*i/n+seed;
                float h=size*(1.05f+.51f*Noise(i+seed));
                V p=default,w=default,ridge=default;
                for (int j=0;j<=steps;j++)
                {
                    float u=(float)j/steps;
                    float phi=a+.61f*u+.21f*Sin(6*u+age*7+i);
                    V d=Rad(phi), edge=Rad(phi+PI/2);
                    float curl=Max(0,(u-.60f)/.40f)*4.6f;
                    float spread=1.04f+.28f*Sin(PI*Min(.60f,u))-.155f*(1-Cos(curl));
                    V q=center+size*(spread+radiusScale-1)*d+Up*h*(Min(u,.60f)+.13f*Sin(curl));
                    float r=size*(.145f*(1-u)+.005f)*Min(1,.34f+u*6);
                    V width=(edge+d*.32f)*r;
                    V spine=q+d*r*.8f;
                    if(j>0)
                    {
                        float last=(float)(j-1)/steps;
                        Surface(p-w,ridge,q-width,spine,last,u,-1,i+age,4);
                        Surface(ridge,p+w,spine,q+width,last,u,0,i+age,4);
                        Line(p-w,q-width,w*.33f,width*.33f,pearl*1.54f,.98f);
                        Line(ridge,spine,w*.26f,width*.19f,ink*2,.85f);
                        Line(p+w,q+width,w*.35f,width*.35f,ink*2.3f,.93f);
                        if(j==steps || (j%(mobile?2:3)==0 && u<.73f))
                            Point(spine+width*.56f,size*(.061f-.036f*u),pearl*2,1);
                    }
                    p=q; w=width; ridge=spine;
                }
            }
        }
    }
}
