using UnityEngine;
using static UnityEngine.Mathf;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    internal sealed partial class ForgeShapes
    {
        // A ground scar with a broken, raised rim. The texture stays in the same
        // physical coordinates as it opens so the cooling cells never swim.
        void Crater(Track t,float p,V origin,int count)
        {
            V center=origin+Up*t.height;
            int steps=mobile?48:112;
            float radius=t.radius;
            float growth=SmoothStep(.18f,1,p*4.4f);
            for (int i=0;i<steps;i++)
            {
                float a=angle+Tau*i/steps,b=angle+Tau*(i+1)/steps;
                float Edge(float x) => .93f+.039f*Sin(count*x+.15f)+.037f*Sin(7*x)+.021f*Sin(29*x);
                V d=Rad(a),e=Rad(b);
                var x=d*Edge(a)*growth;
                var y=e*Edge(b)*growth;
                var left=center+radius*x;
                var right=center+radius*y;
                int k=positions.Count;
                Put(center,ink,1,new Vector4(0,0,p,5));
                Put(left,ink,1,new Vector4(x.x,x.z,p,5));
                Put(right,ink,1,new Vector4(y.x,y.z,p,5));
                indices.Add(k); indices.Add(k+1); indices.Add(k+2);
                float rise=t.width*(.5f+.5f*Sin(count*a+angle))*2.7f*(1-p);
                V lip=left+Up*rise;
                V end=right+Up*rise*.93f;
                Strip(lip,end,lip+d*t.width*3-Up*rise,end+e*t.width*3-Up*rise*.93f,
                      new Color(.028f,.019f,.029f),ink*.11f,.88f);
                if (i%7<5)
                    Line(lip,end,(d+Up)*t.width,(e+Up)*t.width,ink*1.72f,.94f);
            }
            // Streaks are tangent to a ballistic path, including the descent.
            for (int j=0;j<count*2;j++)
            {
                float k=angle+2.399963f*j;
                float u=Clamp01(p*1.52f-.48f*Noise(k+1));
                float h=radius*(.37f+1.23f*Noise(k));
                V side=Rad(k+PI/2);
                V At(float s) => center+Rad(k)*radius*(.15f+s*(.54f+Noise(k+4)))+Up*(h*4*s*(1-s)+.08f);
                if (u<=0 || u>=1) continue;
                V at=At(u);
                Line(At(Max(0,u-.092f)),at,V.zero,side*t.width*.5f,ink*3,1-u);
                Point(at,t.width*(.44f+Noise(k+3)),highlight*2,.94f);
            }
        }

        // Two articulated banks of feathers. A swept spine gives each feather
        // its own camber and delays the outer tips relative to the inner roots.
        void Fan(Track t,float p,V a,V b,int count)
        {
            V axis=b-a;
            axis.y=0;
            axis=axis.sqrMagnitude>.0001f?axis.normalized:V.forward;
            V side=V.Cross(Up,axis);
            int steps=mobile?6:11;
            V joint=a+Up*(t.height+(.51f*p-.12f)*t.radius)+axis*.21f;
            float pulse=Sin((p-.095f)*Tau);
            for (int sign=-1;sign<=1;sign+=2)
            for (int layer=0;layer<(mobile?1:2);layer++)
            {
                V outward=sign*side;
                int feathers=layer==0 ? count : Max(3,count*2/3);
                for (int j=0;j<feathers;j++)
                {
                    float f=(float)j/Max(1,feathers-1);
                    float open=SmoothStep(0,1,(p-.08f*(1-f))/.35f);
                    float fold=1-open+.32f*SmoothStep(0,1,(p-.62f)/.38f);
                    float tip=Pow(f,1.8f);
                    // The wrist rises before the primary feathers unfurl. Short
                    // coverts overlap the quills in a separate, cambered row.
                    V root=joint+t.radius*(outward*(.065f+f*.42f*open)+
                        Up*(.5f*f+.13f*Sin(PI*f))+axis*(.18f*f-.105f*layer));
                    float sweep=-.66f+.85f*f+.54f*tip+.24f*layer+.16f*pulse+fold*1.04f;
                    V direction=outward*Cos(sweep)+Up*Sin(sweep);
                    V across=Up*Cos(sweep)-outward*Sin(sweep);
                    float length=t.radius*(.55f+.7f*f+.16f*Sin(PI*f))*(.12f+.88f*open);
                    if (layer==1) length*=.61f;
                    V old=default,oldL=default,oldR=default;
                    for (int i=0;i<=steps;i++)
                    {
                        float s=(float)i/steps;
                        float curve=Sin(PI*s);
                        V mid=root+length*(s*direction+outward*(.09f*s*s+.13f*s*open)
                            +axis*(.23f*s*s-.15f*curve+(.16f*fold-.13f*pulse)*s)+
                            Up*(curve*(.21f-.29f*f)+.08f*tip*s*s));
                        float span=t.width*Pow(Max(0,curve),.71f)*(.52f+.48f*open)*(1.13f-.28f*s);
                        V l=mid-across*span+axis*span*.42f;
                        V r=mid+across*span*.74f+axis*span*.46f;
                        if (i>0)
                        {
                            float prev=(i-1f)/steps;
                            Surface(oldL,old,l,mid,prev,s,-1,f,6);
                            Surface(old,oldR,mid,r,prev,s,0,f,6);
                            Line(old,mid,across*t.width*.083f,across*t.width*(.10f-.09f*s),highlight*1.4f,.78f);
                        }
                        old=mid; oldL=l; oldR=r;
                    }
                    if (layer==0 && j%2==0) Point(old,t.width*.59f,highlight*2,.81f);
                }
            }
        }

        // Strands of a descending whirlpool with a rolling lip. Projecting
        // in world space keeps both the near and far sides anchored in the arena.
        void Vortex(Track t,float p,V a,int count)
        {
            int steps=mobile?19:42;
            float collapse=SmoothStep(0,1,p);
            // A rotating basin under the filaments. Use projected world coordinates
            // for the caustics, so the strands close around an actual centre.
            V bottom=a+Up*.042f;
            float basin=t.radius*(.85f-.43f*collapse);
            float spin=angle+Tau*t.turns*(p*.85f);
            int sides=mobile ? 32 : 72;
            for (int i=0;i<sides;i++)
            {
                var d=Rad(spin+Tau*i/sides);
                var e=Rad(spin+Tau*(i+1)/sides);
                int k=positions.Count;
                Put(bottom,ink,1,new Vector4(0,0,p,8));
                var uv=Rad(Tau*i/sides);
                var next=Rad(Tau*(i+1)/sides);
                Put(bottom+d*basin,ink,1,new Vector4(uv.x,uv.z,p,8));
                Put(bottom+e*basin,ink,1,new Vector4(next.x,next.z,p,8));
                indices.Add(k); indices.Add(k+1); indices.Add(k+2);
            }
            for (int j=0;j<count;j++)
            {
                float key=angle+Tau*j/count;
                V last=default,old=default;
                float pitch=Noise(key+2);
                for (int i=0;i<=steps;i++)
                {
                    float s=(float)i/steps;
                    float phi=key+Tau*t.turns*(s*.76f+p*.74f);
                    float r=t.radius*(.04f+.96f*Pow(s,.67f))*(1-.59f*collapse);
                    float h=t.height*(.1f+.9f*s*s)*(.56f+.43f*pitch)*(1-.76f*collapse);
                    V d=Rad(phi);
                    V mid=a+d*r+Up*(.14f+h+t.width*Sin(3*phi+key+6*p));
                    V w=(Up+d*Sin(phi+key))*t.width*Sin(PI*s);
                    if (i>0)
                    {
                        float q=(i-1f)/steps;
                        Surface(last-old,last+old,mid-w,mid+w,q,s,0,key,7);
                        Line(last+old,mid+w,old*.19f,w*.19f,highlight,.86f);
                        if ((i+3*j)%13==0) Point(mid-w,t.width*.59f,highlight*2,.93f);
                    }
                    last=mid; old=w;
                }
            }
        }
    }
}
