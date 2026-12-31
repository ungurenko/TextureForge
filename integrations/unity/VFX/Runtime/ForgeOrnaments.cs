using UnityEngine;
using static UnityEngine.Mathf;
using Stage = TextureForge.VFX.ForgeDirector.Stage;
using Track = TextureForge.VFX.ForgeDirector.Track;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    internal sealed partial class ForgeShapes
    {
        // A crown behind the head. Concentric brass hoops and double-pointed
        // rays sit on a tilted plane, leaving the actor's face clear.
        internal void Corona(Stage s,Track t,V a,float u)
        {
            V forward=s.actor ? s.actor.forward:-s.viewForward;
            V x=V.Cross(forward,Up).normalized, y=V.Cross(x,forward).normalized;
            float radius=t.radius*Lerp(.7f,1,SmoothStep(0,1,u/.62f));
            V center=a-forward*t.height+y*radius*.135f;
            V At(float angle) => x*Sin(angle)+y*Cos(angle);
            int steps=mobile?48:96;
            float spin=u*t.turns;
            for (int j=0;j<steps;j++)
            {
                V r=At(j*Tau/steps), q=At((j+1)*Tau/steps);
                Line(center+r*radius,center+q*radius,r*t.width,q*t.width,ink*1.72f,.94f);
                if (mobile || j%8==0) continue;
                V A=center+r*(radius*.89f)+forward*t.width*3;
                V B=center+q*(radius*.89f)+forward*t.width*3;
                Line(A,B,r*t.width*.46f,q*t.width*.46f,highlight*1.97f,.92f);
            }
            int rays=Max(4,t.count);
            for (int i=0;i<rays;i++)
            {
                float angle=i*Tau/rays+spin;
                V axis=At(angle), side=At(angle+PI*.5f);
                float rise=.59f+.41f*SmoothStep(0,1,(u-.073f*(i%4))/.43f);
                float size=i%4==0?.64f:i%2==0?.42f:.21f;
                V root=center+axis*radius*.969f,tip=root+axis*(size*rise*radius);
                V gem=V.Lerp(root,tip,.23f);
                V width=side*t.width*(i%2==0?3.11f:1.75f)*rise;
                Strip(root,root,gem-width,gem+width,ink,highlight*1.28f,.95f);
                Strip(gem-width,gem+width,tip,tip,ink*1.61f,ink,.96f);
                if (i%2!=0) continue;
                Point(tip,radius*.057f,ink*2.7f,.94f);
                Point(gem,radius*.076f,highlight*1.85f,1);
                V v=center+At(angle+PI/rays)*(radius*(1.46f+.11f*Sin(u*6+i)));
                Point(v,radius*.015f,highlight*2,.93f);
            }
        }

        // A radial stained glass window opens along the floor and catches
        // the light between its brass ribs. The centre is left open for feet.
        internal void Rosette(Stage s,Track t,V center,float u)
        {
            center+=Up*.04f;
            int petals=Max(3,t.count),steps=mobile?6:14;
            float radius=t.radius*SmoothStep(.3f,1,u/.43f);
            float turn=t.turns*(1-Pow(1-u,3));
            float alpha=opacity;
            for (int j=0;j<petals;j++)
            {
                float angle=j*Tau/petals+turn;
                V axis=Rad(angle),side=V.Cross(Up,axis);
                Color glass=j%2==0?ink:new Color(.89f,.19f,.031f);
                V prev=center+axis*radius*.075f, old=V.zero;
                for (int k=1;k<=steps;k++)
                {
                    float f=k/(float)steps;
                    float arch=Clamp01(Sin(f*PI));
                    float half=arch*(.34f+.66f*f)*radius*2.83f/petals;
                    float bow=arch*(.17f+f*.79f)*t.height*Sin(PI*u);
                    V point=center+axis*(radius*Lerp(.075f,1,f))+Up*bow;
                    V outer=side*half;
                    Strip(prev-old,prev,point-outer,point,glass*.36f,highlight*.61f,.48f);
                    Strip(prev,prev+old,point,point+outer,ink*.68f,glass*.25f,.53f);
                    for (int sign=-1;sign<=1;sign+=2)
                    {
                        V w=side*.013f+axis*(.018f*sign*(f*2-1));
                        Line(prev+old*sign,point+outer*sign,w,w,ink*2.16f,.97f);
                    }
                    Line(prev,point,side*.012f,side*.012f,highlight*1.41f,.84f);
                    old=outer;
                    prev=point;
                }
                V d=center+axis*radius*(.75f+.06f*Sin(j+7*u));
                Point(prev,.14f,highlight*1.49f,.85f);
                Line(prev,prev+axis*.23f,side*.032f,side*.002f,ink*1.83f,.77f);
                Point(d,.071f,highlight*1.29f,.95f);
            }
            opacity=alpha;
        }

        // A broken semicircle of basalt crusts. Each piece hinges open at its
        // heel. Clear the near side of the main point of impact for the camera.
        internal void Eruption(Stage s,Track t,V a,float u)
        {
            int n=mobile?Max(3,t.count/2):t.count;
            V away=V.ProjectOnPlane(s.viewForward,Up).normalized;
            V lateral=V.Cross(Up,away);
            float alpha=opacity;
            for (int j=0;j<n;j++)
            {
                float q=Noise(t.seed+j), f=Noise(t.seed+j*3+13);
                float angle=((j+q)/n-.5f)*3.94f;
                V dir=away*Cos(angle)+lateral*Sin(angle);
                V side=V.Cross(Up,dir);
                float age=Clamp01((u-f*.21f)*1.23f);
                float height=t.height*(.51f+.49f*q);
                float progress=SmoothStep(0,1,age/.267f)*(1-SmoothStep(0,1,(age-.385f)/.615f));
                if (progress<=.001f) continue;
                V basePoint=a+dir*t.radius*Lerp(.36f,.88f+q*.17f,SmoothStep(0,1,age/.55f));
                V stem=(Up+dir*(.077f+.56f*age)+side*(.33f*q-.19f))*height*progress;
                V pull=s.ForceAt(basePoint+stem,.04f);
                V tip=basePoint+stem+pull*progress*.14f;
                V waist=V.Lerp(basePoint,tip,.41f)+side*t.width*(f-.5f);
                V outer=side*t.width*(.69f+.31f*q);
                V back=dir*t.width*.66f;
                var shade=new Color(.042f,.013f,.02f);
                Color hot=ink*1.21f+new Color(.44f,.241f,.009f);
                opacity=alpha*Min(1,progress*3);
                for (int sign=-1;sign<=1;sign+=2)
                {
                    V root=basePoint+outer*sign;
                    V rib=waist+outer*sign*.67f;
                    V edge=back*sign;
                    Strip(root,basePoint-back,rib,waist-back*.57f,shade+ink*.042f,shade+ink*.14f,1);
                    Strip(root,basePoint+back,rib,waist+back*.57f,shade,ink*.37f,.94f);
                    Strip(rib,waist-back*.57f,tip,tip-edge*.026f,shade,ink*.33f,1);
                    Strip(rib,waist+back*.57f,tip,tip+edge*.026f,shade,ink*.66f,.92f);
                    Line(root,rib,outer*.11f,outer*.12f,hot*2,1);
                    Line(rib,tip,outer*.15f,outer*.024f,hot*1.8f,1);
                    Line(root,waist-back*.55f,outer*.083f,outer*.04f,ink*2.41f,.92f);
                }
                Point(tip,.14f,hot*2,.98f);
                Point(basePoint,.5f+q*.24f,hot,.76f);
                V flame=tip+Up*(.11f+q*.35f)*progress+dir*.126f+pull*.072f;
                Line(tip,flame,outer*.31f,outer*.02f,ink*1.8f,.78f);
            }
            opacity=alpha;
        }
    }
}
