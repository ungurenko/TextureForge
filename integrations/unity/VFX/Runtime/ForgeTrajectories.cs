using UnityEngine;
using static UnityEngine.Mathf;
using V = UnityEngine.Vector3;
using Track = TextureForge.VFX.ForgeDirector.Track;

namespace TextureForge.VFX
{
    internal sealed partial class ForgeShapes
    {
        public int Vertices => positions.Count;

        // A ribbon is evaluated directly from the playhead. Rewind, skipping and
        // variable frame rates need no trail buffer. Both endpoints may move.
        ForgeDirector.Stage fieldStage;

        V Route(Track t,V a,V b,float u,float angle,float time)
        {
            V target=PathAt(t,a,b,u,angle,time);
            if (fieldStage==null || u<=0 || u>=1) return target;
            // Keep both animated sockets exact. Only the free span may bow.
            return target+fieldStage.ForceAt(target,.043f*(1-u))*(.19f*Sin(PI*u));
        }

        static V PathAt(Track t,V a,V b,float u,float angle,float time)
        {
            V d=(b-a).normalized;
            V side=V.Cross(d,Up);
            if (side.sqrMagnitude<.0001f) side=V.right;
            else side.Normalize();
            float arc=Sin(PI*u);
            float phi=angle+Tau*(t.turns*u-time*.34f);
            V q=V.Lerp(a,b,u);
            if (t.path=="line") return q;
            if (t.path=="bolt")
            {
                float jitter=Sin(73*u+angle+Floor(time*11)*4)+.48f*Sin(119*u+angle);
                return q+arc*(t.height*Up+t.radius*(side*jitter+Up*.44f*Cos(57*u-angle)));
            }
            if (t.path=="spiral")
                return q+arc*(t.height*Up+t.radius*(side*Cos(phi)+V.Cross(side,d)*Sin(phi)));
            if (t.path=="seek")
            {
                // Bezier steering towards the live target, arriving along the final tangent.
                V p=a+Up*t.height+side*(t.radius*Sin(angle));
                V r=b+Up*t.height*.33f+side*(t.radius*Cos(angle));
                float h=1-u;
                return a*h*h*h+3*h*h*u*p+3*h*u*u*r+u*u*u*b;
            }
            return q+arc*(Up*t.height+side*t.radius*Cos(angle));
        }

        internal void Combat(Track t,float u,float energy,V a,V b,int copy,ForgeDirector.Stage stage=null)
        {
            fieldStage=stage!=null && stage.forceCount>0 ? stage:null;
            angle=t.seed*.17f+copy*2.399963f;
            ink=t.tint;
            highlight=Color.Lerp(ink,Color.white,.72f);
            opacity=Min(1,energy);
            ink*=Max(1,energy);
            float p=t.ease=="smooth" ? u*u*(3-2*u) : t.ease=="snap" ? 1-Pow(1-u,3) :
                t.ease=="in" ? u*u*u : u;
            int count=mobile ? (t.count+1)/2 : t.count;
            switch(t.kind)
            {
                case "fan":
                    Fan(t,p,a,b,count);
                    break;
                case "vortex":
                    Vortex(t,p,a,count);
                    break;
                case "crater":
                    Crater(t,p,a,count);
                    break;
                case "stream": case "link": case "blades":
                    Stream(t,p,a,b,count);
                    break;
                case "seal":
                    Sigil(t,p,a,count);
                    break;
                case "plume": case "shards":
                    Flight(t,p,a,count);
                    break;
                case "crown":
                    Crown(t,p,a,count);
                    break;
                case "nova":
                    Nova(t,p,a,count);
                    break;
                case "fracture":
                    Faults(t,p,a,count);
                    break;
                default: throw new System.ArgumentException("Unknown combat layer "+t.kind);
            }
        }

        void Stream(Track t,float p,V a,V b,int count)
        {
            int steps=mobile?18:40;
            for (int j=0;j<count;j++)
            {
                float key=angle+Tau*j/count;
                bool link=t.kind=="link";
                float head=link?Min(1,p*4):p;
                float tail=link?Max(0,p*4-3):Max(0,p-.58f);
                V last=a, width=V.zero;
                for (int k=0;k<=steps;k++)
                {
                    float f=k/(float)steps;
                    V q=Route(t,a,b,Lerp(tail,head,f),key,p);
                    float r=t.width*(link?.17f+.83f*Sin(PI*f):f)*(.92f+.08f*Sin(f*18-23*p));
                    var w=(Up*.68f+Rad(key+f)*.59f)*r;
                    if (k!=0)
                    {
                        Line(last,q,width,w,ink*1.6f,link?.88f:f);
                        Line(last,q,V.Cross(width,Rad(key+1.57f)),V.Cross(w,Rad(key+1.57f)),ink,link?.63f:f*.64f);
                    }
                    if (!mobile && (k+j)%8==0) Point(q,r*.65f,highlight,f);
                    last=q; width=w;
                }
                if (!link) Point(last,t.width*2.18f,highlight*2,1);
                if (t.kind=="blades")
                {
                    var dir=(last-Route(t,a,b,Max(0,head-.02f),key,p)).normalized;
                    V across=V.Cross(dir,Up);
                    if (across.sqrMagnitude<.001f) across=V.right;
                    else across.Normalize();
                    V edge=across*t.width*1.6f;
                    V spine=V.Cross(dir,edge)*.45f;
                    V tip=last+dir*t.width*4;
                    V heel=last-dir*t.width*3;
                    Strip(tip,last-edge,last+spine,heel,highlight,ink*.6f,1);
                    Strip(tip,last+spine,last+edge,heel,ink*.51f,highlight,1);
                    Line(heel-edge*1.24f,heel+edge*1.24f,dir*t.width,dir*t.width,ink,1);
                }
            }
        }

        // Two counter-rotating filigree bands, faceted compass points and an
        // alternating inner lattice. The central silhouette stays unobstructed.
        void Sigil(Track t,float p,V a,int count)
        {
            V center=a+Up*t.height;
            float radius=t.radius*(.42f+.58f*Min(1,p*2.7f));
            int steps=mobile?48:96;
            for(int j=0;j<2;j++)
            {
                float spin=angle+Tau*t.turns*p*(j==0?1:-1);
                for (int i=0;i<steps;i++)
                {
                    if (j==1 && i%8<2) continue;
                    V d=Rad(spin+Tau*i/steps),e=Rad(spin+Tau*(i+1)/steps);
                    float r=radius*(j==0?1:.864f);
                    Line(center+d*r,center+e*r,d*t.width,e*t.width,ink*(j==0?1.7f:1),.87f);
                }
                for (int i=0;i<count;i++)
                {
                    float k=spin+Tau*i/count;
                    V d=Rad(k),side=Rad(k+PI*.5f);
                    float r=radius*(j==0?1:.79f);
                    V mid=center+d*r;
                    float size=(i%3==0?.21f:.094f)*radius*(j==0?1:.66f);
                    V w=side*(size*.24f);
                    Strip(mid-d*size,mid-w,mid+w,mid+d*size,ink*.66f,highlight,.86f);
                    if (i%3==0) Point(mid,size*.48f,ink*2,1);
                    if (j==1 && count>3)
                        Line(mid,center+Rad(k+Tau*2/count)*r,d*t.width*.5f,
                            Rad(k+Tau*2/count)*t.width*.5f,ink,.5f);
                }
            }
        }

        void Flight(Track t,float p,V a,int count)
        {
            bool shards=t.kind=="shards";
            for(int i=0;i<count;i++)
            {
                float k=angle+i*2.399963f;
                float f=Clamp01(p*1.21f-.21f*Noise(k+5));
                float spin=k+t.turns*Tau*f;
                V d=Rad(spin), side=Rad(spin+PI/2);
                float y=t.height*(.56f+.44f*Noise(k+2))*(shards?4*f*(1-f):f);
                V mid=a+Up*(.035f+y)+d*t.radius*(.42f+.58f*Noise(k))*(shards?f:.5f+.5f*Sin(PI*f));
                if (fieldStage!=null) mid+=fieldStage.ForceAt(mid,.032f*Noise(k))*Sin(PI*f)*(shards?.13f:.31f);
                float len=t.width*(.6f+Noise(k+3))*Sin(PI*f);
                V dir=shards ? d*Cos(13*f+k)+Up*Sin(13*f+k) : Up+side*.74f*Sin(5*f+k);
                V tip=mid+dir*len;
                V foot=mid-dir*len;
                V w=side*len*(shards?.52f:.32f);
                V ridge=mid+d*len*.25f;
                Strip(foot,mid-w,ridge,tip,ink*.12f,ink*1.32f,.92f);
                Strip(foot,ridge,mid+w,tip,ink*.37f,highlight,.74f);
                Line(foot,tip,w*.03f,w*.27f,highlight,1);
                Point(tip,len*.57f,ink*1.74f,.85f);
            }
        }

        void Crown(Track t,float p,V a,int count)
        {
            // A three-dimensional curling fan, formed by two halves of each vane.
            int steps=mobile?7:14;
            for (int j=0;j<count;j++)
            {
                float k=angle+Tau*j/count+Tau*t.turns*p;
                float h=t.height*(.7f+.3f*Cos(j*PI));
                V last=default,prev=default,mid=default;
                for (int i=0;i<=steps;i++)
                {
                    float u=(float)i/steps;
                    float phi=k+(.39f+.19f*Sin(5*p))*u;
                    V d=Rad(phi), side=Rad(phi+PI/2);
                    V q=a+Up*(.04f+h*u*SmoothStep(.1f,1,p*2.5f))+
                        d*t.radius*(.52f+.48f*Sin(PI*u*.81f)-.48f*u*u*p);
                    V w=side*(t.width*Sin(PI*u));
                    V spine=q+d*(w.magnitude*.65f);
                    if (i>0)
                    {
                        Strip(last-prev,mid,q-w,spine,ink*.18f,ink*.86f,.69f);
                        Strip(mid,last+prev,spine,q+w,ink*.58f,highlight,.51f);
                        Line(mid,spine,prev*.23f,w*.23f,highlight,.86f);
                    }
                    last=q; prev=w; mid=spine;
                }
                Point(mid,t.width*.72f,ink*1.75f,.91f);
            }
        }

        // A broken wavefront with a shallow wall of light. Each crest has
        // a white-hot lip, transparent slope and a cooler detached after-ring.
        void Nova(Track t,float p,V a,int count)
        {
            int steps=mobile?64:144;
            float radius=t.radius*p;
            for (int i=0;i<steps;i++)
            {
                float k=Tau*i/steps+angle,q=Tau*(i+1)/steps+angle;
                V d=Rad(k),e=Rad(q);
                float rise=t.height*Sin(PI*p);
                float Crest(float x) => rise*(.35f+.65f*Pow(.5f+.5f*Cos(count*x+Tau*t.turns*p),3));
                V inner=a+Up*.054f+d*radius*.71f,inner2=a+Up*.054f+e*radius*.71f;
                V lip=a+d*radius+Up*(.054f+Crest(k)),lip2=a+e*radius+Up*(.054f+Crest(q));
                Strip(inner,lip,inner2,lip2,ink*.045f,ink*1.6f,.37f);
                Line(lip,lip2,(d+Up)*t.width,(e+Up)*t.width,ink*2,.91f);
                if (i%9<7) Line(inner,inner2,d*t.width*.56f,e*t.width*.56f,highlight,.86f);
                if (i%5==1) Point(lip,t.width*1.8f,highlight,.8f);
            }
            Point(a+Up*.19f,t.width*9*(1-p),ink*3,1);
        }

        void Faults(Track t,float p,V a,int count)
        {
            int steps=mobile?10:21;
            float reach=t.radius*Min(1,p*2);
            for (int j=0;j<count;j++)
            {
                float k=angle+Tau*(j+.41f*Noise(j+angle))/count;
                V d=Rad(k), side=Rad(k+PI/2);
                float length=reach*(.62f+.38f*Noise(k));
                V last=a+Up*.046f,w=side*t.width;
                for (int i=1;i<=steps;i++)
                {
                    float f=(float)i/steps;
                    V q=a+Up*.046f+d*(f*length)+side*((Noise(k+17*i)-.5f)*Min(f*length,.48f));
                    V next=side*t.width*(1-f);
                    Strip(last-w,last+w,q-next,q+next,ink*.14f,ink*.34f,.78f);
                    Line(last,q,w*.62f,next*.62f,ink*2.6f,1);
                    if (i%4==0)
                    {
                        V end=q+(d+side*Sign(Sin(k+i)))*t.height*(1-f);
                        Line(q,end,next*.44f,V.zero,ink*1.62f,.78f);
                        Point(q,t.width,highlight,.85f);
                    }
                    last=q; w=next;
                }
            }
        }
    }
}
