Shader "TextureForge/VFX/Fragments"
{
    Properties { [HideInInspector] _Depth("Depth writes",Float)=1 }
    SubShader
    {
        Tags { "Queue"="Transparent-100" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Cooled crust and spectral facets"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Back ZWrite [_Depth] ZTest LEqual
            Blend One OneMinusSrcAlpha, Zero One
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            struct App { float4 pos:POSITION; float4 tint:COLOR; float4 data:TEXCOORD0; float4 info:TEXCOORD1; float3 local:TEXCOORD2; };
            struct Out { float4 pos:SV_POSITION; half4 tint:COLOR; float4 uv:TEXCOORD0; float4 info:TEXCOORD1; float3 world:TEXCOORD2; float3 local:TEXCOORD3; };
            Out Vert(App v)
            {
                Out o;
                o.world=TransformObjectToWorld(v.pos.xyz);
                o.pos=TransformWorldToHClip(o.world);
                o.local=v.local; o.tint=v.tint; o.uv=v.data; o.info=v.info;
                return o;
            }
            float random3(float3 p)
            {
                p=frac(p*float3(.1031,.1030,.0973));
                p+=dot(p,p.yzx+33.33);
                return frac((p.x+p.y)*p.z);
            }
            float rockNoise(float3 p)
            {
                float3 q=floor(p),u=frac(p);
                u=u*u*(3-2*u);
                float4 a=float4(random3(q),random3(q+float3(1,0,0)),
                                random3(q+float3(0,1,0)),random3(q+float3(1,1,0)));
                float4 b=float4(random3(q+float3(0,0,1)),random3(q+float3(1,0,1)),
                                random3(q+float3(0,1,1)),random3(q+1));
                float4 c=lerp(a,b,u.z);
                float2 d=lerp(c.xy,c.zw,u.y);
                return lerp(d.x,d.y,u.x);
            }
            half4 Frag(Out i):SV_Target
            {
                float3 d=abs(i.uv.xyz)/max(fwidth(i.uv.xyz),.0001);
                float bevel=1-smoothstep(.16,1.52,min(d.x,min(d.y,d.z)));
                float3 n=SafeNormalize(cross(ddy(i.world),ddx(i.world)));
                float3 v=GetWorldSpaceNormalizeViewDir(i.world);
                n*=dot(v,n)<0 ? -1 : 1;
                float key=i.info.y, heat=i.info.z;
                float facing=saturate(dot(n,v)), up=saturate(n.y);
                float rim=pow(1-facing,3);
                float3 lamp=normalize(float3(-.57,.82,-.29));
                float light=saturate(dot(n,lamp)*.72+.28);
                float gloss=pow(saturate(dot(n,normalize(lamp+v))),42);
                float3 col=i.tint.rgb, rgb;
                float alpha=1;
                if (i.info.x>3.5)
                {
                    // A cool fractured top and a short-lived molten seam through
                    // each slab. Sample local rock so grain follows the tumble.
                    float3 p=i.local*6.37+key*19.174;
                    float grain=rockNoise(p*10.46),fault=rockNoise(p*.87);
                    float band=rockNoise(p*3.13+fault*1.63);
                    float3 cap=SafeNormalize(cross(ddy(i.local),ddx(i.local)));
                    float wall=1-smoothstep(.15,.83,abs(cap.y));
                    float patina=grain*.21+fault*.48+band*.31;
                    float seam=abs(patina-.51+.019*sin(i.local.y*93+grain*1.37));
                    float core=saturate(1-abs(i.local.y)*17+(.42-band)*.36);
                    float crack=(1-smoothstep(.002,.032,seam))*smoothstep(.31,.77,band);
                    float spark=saturate(crack*.97+bevel*(.12+.67*band)*(.2+.77*wall));
                    float hot=heat*(.23+.82*key);
                    float fill=wall*(.06+.34*core*core+.28*band*grain);
                    float3 basalt=lerp(float3(.003,.005,.012),float3(.062,.064,.086),patina*patina);
                    rgb=basalt*(.47+light*1.3)+float3(.031,.035,.069)*pow(rim,2);
                    rgb+=float3(.34,.32,.38)*(gloss*(.2+.63*grain)+bevel*light*.127);
                    rgb+=hot*col*(spark*.89+fill+.028*grain+pow(patina,6)*.52);
                    rgb+=lerp(col,float3(1,.57,.11),.41)*hot*pow(saturate(spark+core*fill*.96),4)*.97;
                }
                else if (i.info.x<1.5)
                {
                    float iron=step(.5,i.info.x);
                    // Fracture grain is in body-local space, even while tumbling.
                    float3 p=i.local*6.7+key*41;
                    float grain=rockNoise(p*6.2),coarse=rockNoise(p*.79);
                    float band=rockNoise(p*2.35+coarse);
                    float turb=coarse*.56+band*.32+grain*.12;
                    float vein=abs(turb-.53)*24;
                    float fissure=(1-smoothstep(.0,1.26,vein))*smoothstep(.42,.77,band);
                    float hot=saturate(.14+fissure*.92+.82*bevel);
                    float3 rock=lerp(float3(.011,.005,.014),float3(.022,.023,.034),iron);
                    float metal=light*light*(.28+grain*.46+band*.39);
                    rgb=rock*(.47+key*.55+coarse*.75)+float3(.048,.038,.061)*(metal+rim*.81);
                    float glow=(.034+heat)*(.27+.77*key);
                    rgb+=col*glow*(.017+.046*(1-up)+fissure*1.6+bevel*1.21);
                    rgb+=float3(1,.32,.014)*pow(hot,4)*glow*.52;
                    rgb+=gloss*lerp(.105,.88,iron)*float3(1,.8,.58)*(.23+.73*grain);
                    rgb+=col*pow(saturate(turb*1.16),6)*heat*.94;
                }
                else
                {
                    float gold=step(2.5,i.info.x);
                    float phase=saturate(.27+.31*sin(5*n.x+7*n.z+5*key)+.3*up);
                    float3 glass=lerp(lerp(float3(.13,.006,.6),float3(.6,.089,.009),gold),col,phase);
                    float caustic=pow(abs(sin(dot(i.local,float3(4,11,7))+n.x*5+key*17)),13);
                    float thin=.026+rim*.11+light*.018+caustic*.014;
                    alpha=saturate((thin+gold*.19+bevel*.24)*i.info.w);
                    rgb=glass*alpha*(.45+.32*light+heat*.39);
                    rgb+=(glass+.09)*bevel*(.12+heat*.35)*i.info.w;
                    rgb+=float3(1,.93,.87)*i.info.w*(gloss*1.27+rim*.067);
                }
                return half4(rgb,alpha);
            }
            ENDHLSL
        }
    }
}
