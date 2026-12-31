using UnityEngine;
using static UnityEngine.Mathf;
using Stage = TextureForge.VFX.ForgeDirector.Stage;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    internal sealed partial class ForgeShapes
    {
        // A short tongue of molten metal and drops. The velocity is tangent
        // to the actual strike or scattered back along its axis, never camera-facing.
        void Spatter(Stage s,Track t,V a,float u,int count)
        {
            V f=s.attackAxis*V.forward, right=s.attackAxis*V.right;
            float seconds=u*t.duration;
            for (int j=0;j<count;j++)
            {
                float k=j*13.97f+t.seed*.391f;
                float r=Noise(k+.3f), w=Noise(k+12), lag=Noise(k+7)*.043f;
                float age=seconds-lag;
                if (age<=0) continue;
                float angle=j*2.39996f+Noise(k+31)*.72f;
                V ring=right*Cos(angle)+Up*Sin(angle);
                float forward=Lerp(-.73f,1.34f,r)+.31f*t.turns;
                float life=t.duration*Lerp(.46f,1,w);
                if (age>=life) continue;
                float drag=1.44f/Max(.08f,t.duration);
                V velocity=(f*forward+ring*Lerp(.44f,1.1f,Noise(k+43)))*(t.radius*drag)+Up*t.height;
                float tail=Max(0,age-Lerp(.012f,.056f,Noise(k+11)));
                V Position(float dt) => a+velocity*((1-Exp(-drag*dt))/drag)-Up*(dt*dt*4.905f);
                V p=Position(age), back=Position(tail);
                if (p.y<.006f) continue;
                V side=V.Cross(velocity-Up*(age*9.81f),s.viewForward).normalized;
                float fade=1-age/life;
                float size=t.width*(.21f+.82f*w*w)*fade;
                Color gold=Color.Lerp(ink,highlight,fade*fade*.75f);
                Line(back,p,side*size*.034f,side*size,gold*2.38f,fade);
                Point(p,size*2.1f,gold*2.4f,fade);
                if (!mobile) Point(p,size*5.7f,ink,.23f*fade);
            }
            float flare=Exp(-seconds*22);
            if (flare>.003f) Point(a,t.width*9,highlight,flare);
        }

        internal void Weather(Stage s,Track t,float u,float gain,V a)
        {
            if (gain<.001f) return;
            opacity=Min(1,gain);
            ink=t.tint*Max(1,gain);
            highlight=Color.Lerp(t.tint,Color.white,.61f);
            int count=mobile ? Max(2,t.count/2):t.count;
            if (t.style=="spatter") { Spatter(s,t,a,u,count); return; }
            if (t.style=="corona") { Corona(s,t,a,u); return; }
            if (t.style=="rosette") { Rosette(s,t,a,u); return; }
            if (t.style=="eruption") { Eruption(s,t,a,u); return; }
            if (t.style=="feather") { Feather(s,t,a,u); return; }
            if (t.style=="slabs") { Slabs(s,t,a,u); return; }
            if (t.style=="leviathan") { Leviathan(s,t,a,u); return; }
            V right=s.right, up=V.Cross(s.viewForward,right).normalized;
            V horizontal=V.ProjectOnPlane(s.viewForward,Up).normalized;
            for (int j=0;j<count;j++)
            {
                float k=j*7.23f+t.seed*.273f;
                float r=Noise(k), q=Noise(k+3), f=Noise(k+17);
                float age=Repeat(f+u*(.65f+r*.52f),1);
                V axis=Rad(j*2.3999f+f*.42f+t.turns*u);
                V origin=a+axis*(t.radius*(.24f+.76f*Sqrt(r)));
                float life=Sin(PI*age);
                V drift=s.ForceAt(origin,.025f+.09f*q);
                float width=t.width*(.42f+.98f*q);
                if (t.style=="chains" || t.style=="cloth")
                {
                    bool cloth=t.style=="cloth";
                    V top=a+horizontal*(t.radius*.71f)+right*((j+.5f)/count-.5f)*(2*t.radius)+Up*t.height;
                    V last=top, old=right*width;
                    int steps=mobile?8:16;
                    for (int l=1;l<=steps;l++)
                    {
                        float b=(float)l/steps;
                        V anchor=top-Up*b*t.height*.85f;
                        V bend=s.ForceAt(anchor,.145f*b);
                        V cur=anchor+(bend*.43f+right*(.38f*Sin(u*14-b*2+j)+.13f*Sin(25*u+6*b)))*b*b;
                        V outer=right*width*(.72f+.28f*Cos(b*14+u*5));
                        if (cloth)
                        {
                            Strip(last-old,last+old,cur-outer,cur+outer,ink*.4f,ink,.73f);
                            Line(last+old,cur+outer,old*.053f,outer*.053f,highlight,.86f);
                        }
                        else
                        {
                            V ring=(l%2==0?right:horizontal*.87f+right*.29f);
                            V mid=(cur+last)*.5f;
                            V link=(cur-last)*.592f;
                            V span=ring*width*.81f;
                            int sides=mobile ? 6:10;
                            V prev=mid+link, normal=(cur-last).normalized*width*.18f;
                            for (int h=1;h<=sides;h++)
                            {
                                float x=Tau*h/sides;
                                V p1=link*Cos(x)+span*Sin(x);
                                V edge=(link.normalized*Cos(x)+ring*Sin(x))*width*.18f;
                                Color body=Color.Lerp(ink*.28f,ink*1.08f,Clamp01(.34f+.66f*Cos(x)));
                                Strip(prev-normal,prev+normal,mid+p1-edge,mid+p1+edge,body*.4f,body,.96f);
                                if (Sin(x)>.42f) Line(prev+normal,mid+p1+edge,normal*.42f,edge*.42f,highlight,.86f);
                                prev=mid+p1; normal=edge;
                            }
                        }
                        last=cur; old=outer;
                    }
                    continue;
                }
                V p=origin+drift*(.49f+.42f*q)+Up*t.height*age;
                float spin=age*11+q*Tau;
                V w=right*Cos(spin)+up*Sin(spin);
                V across=up*Cos(spin)-right*Sin(spin);
                switch (t.style)
                {
                    case "stones":
                    {
                        float h=SmoothStep(0,1,u/.43f)*(1-SmoothStep(0,1,(u-.47f)/.43f));
                        p=origin+Up*(.018f+h*t.height*(.21f+.78f*q))+drift*.51f;
                        float size=width*h;
                        V longSide=w*size, side=(s.viewForward*Sin(2*spin)+across*Cos(2*spin))*size*.62f;
                        V tip=V.Cross(w,side)*.56f;
                        Strip(p-longSide,p+side,p+tip,p+longSide,ink*.08f,ink*.27f,1);
                        Strip(p-longSide,p-side,p+tip,p+longSide,ink*.23f,ink*.045f,1);
                        Strip(p-longSide,p+side,p-tip,p+longSide,ink*.04f,ink*.12f,1);
                        Line(p+side,p+longSide,across*size*.089f,across*size*.04f,ink*3,1);
                        break;
                    }
                    case "bubbles":
                    {
                        p+=right*Sin(11*age+k)*.085f;
                        float rad=width*life;
                        for (int j1=0;j1<9;j1++)
                        {
                            float x=j1*Tau/9;
                            V d=right*Cos(x)+up*Sin(x), e=right*Cos(x+Tau/9)+up*Sin(x+Tau/9);
                            Line(p+d*rad,p+e*rad,d*rad*.12f,e*rad*.12f,ink*2,.24f+.38f*Max(0,Sin(x)));
                        }
                        Point(p+(up-right)*rad*.53f,rad*.56f,highlight*2,.85f);
                        break;
                    }
                    case "plumes":
                    case "leaves":
                    {
                        bool feather=t.style=="plumes";
                        p=origin+drift*.55f+Up*t.height*(1-age)+right*.32f*Sin(k+9*age);
                        int parts=mobile ? 4:8;
                        for (int b=0;b<parts;b++)
                        {
                            float x=(float)b/parts, y=(float)(b+1)/parts;
                            V Spine(float z) => p+(w*(z-.5f)*3.9f+across*z*z*.86f)*width;
                            V edge=across*width*Sin(PI*x), edge2=across*width*Sin(PI*y);
                            Strip(Spine(x)-edge,Spine(x)+edge,Spine(y)-edge2,Spine(y)+edge2,ink*.71f,highlight*1.6f,life);
                            if (feather) Line(Spine(x),Spine(y),across*width*.09f,across*width*.05f,highlight*2,life);
                        }
                        break;
                    }
                    case "flames":
                    {
                        // Curled sheets move with the stream, not the camera. The
                        // two sides share flame coordinates in the fragment pass.
                        int strips=mobile?5:9;
                        float cycle=age*Tau+q*7;
                        float stem=t.height*(.48f+.41f*q+.1f*Sin(cycle));
                        float breadth=width*1.72f;
                        V span=(right+axis*.36f).normalized;
                        V prev=origin-Up*stem*.12f, old=span*breadth;
                        for (int l=1;l<=strips;l++)
                        {
                            float z=(float)l/strips;
                            V fire=origin+Up*stem*(z-.12f)+drift*z*.32f+
                                (right*Sin(k+10*z-23*u)+axis*Cos(k+5*z-11*u))*(z*width*1.28f);
                            V edge=span*breadth*(1-.39f*z)+axis*width*z*.21f;
                            float y=(l-1f)/strips;
                            Put(prev-old,ink,1,new Vector4(-1,y,cycle,18));
                            Put(prev+old,ink,1,new Vector4(1,y,cycle,18));
                            Put(fire-edge,ink,1,new Vector4(-1,z,cycle,18));
                            Put(fire+edge,ink,1,new Vector4(1,z,cycle,18));
                            Quad();
                            prev=fire; old=edge;
                        }
                        if (!mobile) Point(origin+Up*(stem*.21f),width*2.7f,ink,.53f);
                        break;
                    }
                    case "rain":
                    case "sparks":
                    {
                        if (t.style=="rain") p=origin+Up*t.height*(1-age)+drift*.63f;
                        V v=t.style=="rain" ? V.down:Up;
                        V q1=p+(v+drift*.75f)*width*(2+3*f);
                        Line(p,q1,right*width*.03f,right*width*.36f,ink*2,life);
                        Point(q1,width*1.9f,ink*3,life);
                        break;
                    }
                    default:
                        Point(p,width*(1.14f+life),ink*1.4f,life);
                        if (!mobile) Point(p,width*.52f,highlight*2,life);
                        break;
                }
            }
        }

        internal void Feather(Stage s,Track t,V a,float u)
        {
            // The centre quill swings down and rolls so the two vanes catch
            // different light. Loose barbs trail the tip independently.
            V up=V.Cross(s.viewForward,s.right);
            float roll=Sin(6.7f*u)*1.03f, angle=-.67f+1.23f*u+.52f*Cos(u*7.42f);
            V axis=(up*Cos(angle)+s.right*Sin(angle))*t.radius;
            V side=(s.right*Cos(angle)-up*Sin(angle))*Cos(roll)+s.viewForward*Sin(roll);
            V drop=a+Up*(t.height*Pow(1-u,1.12f)+.28f)+s.right*Sin(7*u)*(1-u)*.86f;
            V PointAt(float x) => drop+axis*x+side*(t.radius*.21f*x*x)+s.viewForward*.21f*Sin(PI*x);
            int steps=mobile?11:25;
            for (int j=0;j<steps;j++)
            {
                float x=(float)j/steps, y=(float)(j+1)/steps;
                var p=PointAt(x); var q=PointAt(y);
                for (int sign=-1;sign<=1;sign+=2)
                {
                    V Edge(float r,float gap)
                    {
                        float w=Pow(Clamp01(Sin(PI*r)),.74f);
                        return PointAt(r)+w*(side*sign*t.width*(.84f+gap)+axis*(.17f+gap*.29f));
                    }
                    var c=Color.Lerp(ink,highlight,x*.7f+sign*.17f);
                    V wing=Edge(x,Noise(j+sign)*.25f), end=Edge(y,.2f);
                    Strip(p,wing,q,end,c*1.35f,c*(.69f+x*.58f),.97f);
                    Line(p,wing,up*t.width*.036f,up*t.width*.026f,highlight*2,.76f);
                    if (j%7==0) Point(wing,.067f,ink*2.3f,.61f);
                }
                Line(p,q,s.right*.018f,s.right*.017f,highlight*3,1);
            }
            Point(PointAt(.24f),t.width*1.48f,ink*1.5f,.64f);
        }

        // A travelling, segmented displacement. The slabs pivot about their
        // rear edge and settle in sequence. Only the presentation mesh moves.
        internal void Slabs(Stage s,Track t,V a,float u)
        {
            int steps=mobile?5:9;
            V direction=V.ProjectOnPlane(s.center-a,Up).normalized;
            if (direction.sqrMagnitude<.1f) direction=V.forward;
            V side=V.Cross(Up,direction);
            float distance=t.radius;
            float depth=.49f*distance/steps;
            for (int j=0;j<steps;j++)
            {
                float x=(j+.5f)/steps;
                float age=(u-x*.57f)/.43f;
                if (age<=0 || age>=1) continue;
                float lift=Pow(Sin(PI*age),.72f)*t.height*(1-.45f*x);
                V p=a+direction*(distance*x);
                for (int k=-1;k<=1;k++)
                {
                    float seed=Noise(13*j+7*k+t.seed);
                    float rise=lift*(.54f+.44f*seed);
                    V middle=p+side*(k*t.width*1.96f)+Up*(.018f+rise*.57f);
                    V w=side*t.width*.97f+Up*((seed-.5f)*rise*.28f);
                    V z=direction*depth-Up*rise*.47f;
                    V l=middle-w-z, r=middle+w-z, b=middle-w+z, c=middle+w+z;
                    V down=Up*(rise+.18f);
                    Color rock=new Color(.065f,.044f,.058f);
                    float alpha=SmoothStep(0,1,Min(age,1-age)*9);
                    Strip(l,r,b,c,rock*(.53f+seed),rock*.64f,alpha);
                    Strip(l,r,l-down,r-down,rock,ink*1.37f,alpha);
                    Strip(l,b,l-down,b-down,rock*.68f,ink*.73f,alpha);
                    Strip(r,c,r-down,c-down,rock*.78f,ink*.58f,alpha);
                    Line(l,r,Up*.025f,Up*.019f,ink*1.38f,alpha);
                    Line(l,b,side*.018f,side*.012f,ink*.93f,alpha);
                    Point(l,.13f+lift*.13f,ink*2,alpha);
                }
            }
        }

        // A ray swimming over the stage. Its wings undulate from the shoulders
        // to the tips, and one long, luminous spine continues into the tail.
        void Leviathan(Stage s,Track t,V a,float u)
        {
            V forward=V.ProjectOnPlane(s.right,Up).normalized;
            V away=V.ProjectOnPlane(s.viewForward,Up).normalized;
            V side=(-away*.68f+Up*.75f).normalized;
            a+=away*3.4f-s.right*1.63f;
            float scale=t.radius;
            V origin=a+forward*Lerp(-1.36f,2.46f,u)*scale+Up*t.height;
            V Spine(float x) => origin+scale*(forward*x+side*.071f*Sin(x*3-u*8)+Up*(.02f*Sin(4*x-6*u)));
            var shade=new Color(.001f,.001f,.014f);
            int steps=mobile?13:30;
            for (int sign=-1;sign<=1;sign+=2)
            {
                V Skin(float f,float v)
                {
                    float chord=.62f-1.45f*f;
                    float span=Pow(Clamp01(Sin(PI*f)),.62f)*(.23f+.82f*Exp(-34*(f-.41f)*(f-.41f)));
                    float y=Sin(v*3.1f+u*7.7f+chord)*v*.195f+.064f*(1-v);
                    return Spine(chord)+scale*(side*(sign*span*v)-forward*(.39f*v*v*span)+Up*y);
                }
                for (int j=0;j<steps;j++)
                {
                    float x=(float)j/steps, y=(float)(j+1)/steps;
                    for (int l=0;l<5;l++)
                    {
                        float b=l*.2f;
                        Strip(Skin(x,b),Skin(x,b+.2f),Skin(y,b),Skin(y,b+.2f),shade,shade,.96f);
                    }
                    var w=side*scale*.007f;
                    Line(Skin(x,1),Skin(y,1),w,w,ink,.69f);
                    if (j>4 && j<steps*.62f)
                        Line(Skin(x,.48f),Skin(y,.48f),w*.66f,w*.66f,ink,.295f);
                    if (j%2==0) Point(Skin(x,.82f),scale*.02f,ink,.72f);
                }
                V eye=Skin(.12f,.53f);
                Point(eye,scale*.105f,ink*2.8f,1); Point(eye,scale*.023f,highlight*2,1);
            }
            V prev=Spine(-.76f);
            for (int j=1;j<=24;j++)
            {
                float x=j/24f;
                V p=Spine(-.76f-1.52f*x)+side*(scale*.17f*Sin(x*8-u*9)*x);
                Strip(prev+side*(1.1f-x)*scale*.04f,prev-side*(1.1f-x)*scale*.04f,
                    p+side*(1-x)*scale*.04f,p-side*(1-x)*scale*.04f,shade,shade,.92f);
                prev=p;
            }
        }

        // A heraldic plate in front of the chest. The two sides part along a
        // jagged seam only for a confirmed break, otherwise the shield holds.
        internal void Armor(Stage s,Track t,V a,float u,float gain)
        {
            opacity=Clamp01(gain);
            V right=s.right, up=V.Cross(s.viewForward,right).normalized;
            float size=t.radius;
            V center=a+Up*t.height-s.viewForward*(size*2.35f);
            float split=t.style=="sunder"?SmoothStep(0,1,(u-.21f)/.72f):0;
            var iron=new Color(.018f,.025f,.061f);
            for (int j=-1;j<=1;j+=2)
            {
                V gap=right*j*size;
                V plate=center+gap*split*.84f-up*size*split*split*.81f;
                V x=gap+up*(size*.51f*split), y=size*up-gap*.53f*split;
                V last=plate+y*.92f, outer=last;
                int seg=mobile ? 5:9;
                for (int k=1;k<=seg;k++)
                {
                    float r=(float)k/seg;
                    float h=.92f-r*2.08f;
                    float width=.89f*(.58f+.42f*SmoothStep(0,1,r/.16f))*(1-Pow(r,3));
                    V seam=plate+y*h+right*size*(k%2==1?.093f:-.063f)*(k==seg?0:1);
                    V edge=plate+x*width+y*h;
                    Strip(last,outer,seam,edge,iron,Color.Lerp(iron,t.tint,.48f),.78f);
                    Line(last,seam,right*size*.046f,right*size*.034f,t.tint*2.1f,.97f);
                    Line(outer,edge,x*.064f,x*.04f,t.tint*1.58f,.83f);
                    last=seam; outer=edge;
                }
                V top=plate+y*.69f;
                Line(top,plate+x*.43f+y*.19f,y*.03f,y*.035f,t.tint,.8f);
                Point(plate+x*.28f+y*.23f,size*.29f,t.tint*1.35f,1);
            }
        }

        internal void Aura(Stage s,Track t,V a,float u,float weight)
        {
            opacity=weight;
            int n=mobile?9:16;
            for (int i=0;i<n;i++)
            {
                V axis=Rad(i*Tau/n+u*2);
                V p=a+axis*t.radius*.29f+Up*((i*1.71f+u*3)%1)*t.height;
                Point(p,t.width,t.tint*2,.65f);
            }
        }

        internal void Shafts(Stage s,Track t,V a,float u,float weight)
        {
            opacity=weight*t.shafts;
            for (int j=0;j<4;j++)
            {
                V p=a+s.right*(j-1.5f)*1.44f;
                Line(p,p+Up*7+s.right*1.74f,s.right*.42f,s.right*.13f,t.tint,.26f);
            }
        }

        internal void Speed(Stage s,Track t,V a,float u,float weight)
        {
            opacity=weight;
            V right=s.right, up=V.Cross(s.viewForward,right);
            int n=mobile?Max(2,t.count/2):t.count;
            for (int j=0;j<n;j++)
            {
                float q=Tau*(j+Noise(t.seed+j)*.5f)/n;
                V d=right*Cos(q)+up*Sin(q);
                V w=V.Cross(d,s.viewForward)*t.width;
                V p=a+d*t.radius*(.64f+Noise(j)*.42f+u*.44f)+Up*t.height;
                Line(p,p+d*t.radius*(.23f+.85f*Noise(j+7)),w*.03f,w,t.tint*1.3f,.65f);
            }
        }

        internal void Sweep(V a,V b,V c,V d,float alpha,Color tint,bool smear)
        {
            opacity=alpha;
            Strip(a,b,c,d,tint*.21f,tint*1.42f,smear?.61f:.42f);
            V w=(a-b)*.053f;
            Line(b,d,w,(c-d)*.049f,tint*2,.87f);
            if (smear)
            {
                V outer=V.Lerp(a,b,.63f), next=V.Lerp(c,d,.63f);
                Line(outer,next,w*.54f,(c-d)*.027f,tint*1.55f,.63f);
                Line(V.Lerp(a,b,.42f),V.Lerp(c,d,.42f),w*.22f,(c-d)*.012f,tint*.95f,.74f);
            }
        }
    }
}
