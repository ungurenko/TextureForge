Shader "TextureForge/VFX/World"
{
    SubShader
    {
        Tags { "Queue"="AlphaTest+34" "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Off ZWrite On ZTest LEqual Blend SrcAlpha OneMinusSrcAlpha
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            CBUFFER_START(UnityPerMaterial)
                float4 _WorldInfo, _WorldLight;
            CBUFFER_END
            struct Vertex { float3 pos:POSITION; float4 uv:TEXCOORD0; };
            struct Varyings { float4 pos:SV_POSITION; float4 uv:TEXCOORD0; float3 local:TEXCOORD1; };
            Varyings Vert(Vertex v)
            {
                Varyings o;
                o.pos=TransformObjectToHClip(v.pos);
                o.uv=v.uv;
                o.local=v.pos;
                return o;
            }
            float H(float2 p)
            {
                float3 q=frac(p.xyx*float3(.1031,.11369,.13787));
                q+=dot(q,q.yzx+19.19);
                return frac((q.x+q.y)*q.z);
            }
            float N(float2 p)
            {
                float2 i=floor(p),f=frac(p);
                f=f*f*(3-2*f);
                return lerp(lerp(H(i),H(i+float2(1,0)),f.x),lerp(H(i+float2(0,1)),H(i+1),f.x),f.y);
            }
            float Clouds(float2 p)
            {
                float a=N(p)*.54;
                p=mul(float2x2(1.7,-1.2,1.2,1.7),p)+17.5;
                a+=N(p)*.26;
                p=mul(float2x2(1.6,-1.37,1.37,1.6),p);
                a+=N(p)*.135;
                if (_WorldInfo.w>.48) a+=.065*N(p*2.7);
                return a;
            }
            float Embers(float2 p,float t)
            {
                p.y-=t*3;
                float2 cell=floor(p);
                float r=H(cell);
                float2 uv=frac(p)-.5+.64*(float2(H(cell+19),H(cell+9))-.5);
                uv.x+=.04*sin(t*9+r*62);
                float d=dot(uv,uv*float2(1,.38));
                return (.6+.4*sin(9*t+cell.x))*smoothstep(.82,.99,r)*(.24*exp(-62*d)+exp(-830*d));
            }
            half4 Frag(Varyings i):SV_Target
            {
                float mode=_WorldInfo.x, t=_WorldInfo.y, detail=_WorldInfo.w;
                float3 tint=_WorldLight.rgb;
                float3 p=i.local;
                float2 s=i.pos.xy/_ScaledScreenParams.xy;
                #if UNITY_UV_STARTS_AT_TOP
                s.y=1-s.y;
                #endif
                float2 uv=(s-float2(.5,.5+_WorldInfo.z*.44))*float2(_ScaledScreenParams.x/_ScaledScreenParams.y,1);
                float3 shadow=mode==0 ? float3(.006,.003,.012) : float3(.002,.006,.02);
                float3 heat=lerp(tint,float3(1,.76,.44),.27);
                float3 col=shadow;
                // Fade the *depth* with the colour. Use the same threshold
                // for every surface on this ray, so hidden walls cannot fill
                // back in or occlude particles after the stage has faded.
                if (_WorldLight.w<.99999)
                {
                    float coverage=frac(52.9829189*frac(dot(floor(i.pos.xy),float2(.06711056,.00583715))));
                    clip(_WorldLight.w-coverage-.000001);
                }
                float opacity=1;
                float az=atan2(p.x,p.z);
                float2 arc=float2(az*2.8,p.y*5);
                float g=i.uv.z;
                if (g<.5)
                {
                    float haze=Clouds(arc+float2(t*.28,-t*.54));
                    float storm=Clouds(2.2*arc+haze*2+float2(-t,-t*.76));
                    float cloud=max(.025,storm*(.35+haze));
                    float high=exp(-abs(p.y-.05)*2.1);
                    float r=length(uv);
                    float angle=atan2(uv.y,uv.x);
                    if (mode==0 || mode==2)
                    {
                        // A black sun with a moving corona and a sliver of hot metal.
                        float curl=Clouds(uv*7+float2(-t,t*.87));
                        float edge=r-.31-.012*(curl-.5);
                        float rim=exp(-abs(edge)*92);
                        float shell=exp(-abs(edge)*10.4);
                        float flare=pow(saturate(.6+.25*sin(angle*11-t*2+curl*7)+.19*sin(angle*19+t)),2);
                        float outer=smoothstep(-.012,.018,edge);
                        float shine=.65+3.1*pow(saturate(-uv.y*2.8+.41),3);
                        float furnace=high*cloud*(.013+.31*outer)+shell*(.18+flare*.49);
                        col+=tint*furnace*(.53+.99*cloud)*shine;
                        col+=heat*rim*(.29+flare*.72)*shine;
                        col+=tint*(.16+.31*high)*pow(saturate(cloud*1.13),3);
                        float tongues=pow(saturate(Clouds(float2(angle*8,r*3-t*1.25))+.18),4);
                        float silhouette=1-smoothstep(-.091,.002,edge);
                        col*=1-.62*silhouette;
                        col+=heat*tongues*shell*.28+float3(.012,.006,.029)*cloud;
                        col+=heat*exp(-abs(edge+.041)*275)*.077*(.52+.48*sin(angle*28+t));
                        col+=tint*exp(-abs(edge-.028)*171)*pow(flare,2)*.145;
                        if (mode==2) col+=heat*(.56*high+exp(-r*4)*1.3);
                    }
                    else if (mode==1)
                    {
                        float shafts=pow(saturate(N(float2((uv.x-.4*uv.y)*11,t))+.1),4);
                        col+=tint*(cloud*.27+shafts*.26)*saturate(.5+uv.y);
                        col+=tint*cloud*.087;
                    }
                    else if (mode==3) col+=tint*cloud*cloud*.09;
                    else col+=tint*(cloud*.55+.31)*high;
                    col+=heat*(.75*Embers(arc*6.7,t)+.39*Embers(arc*13.9,t*.7));
                    col*=max(.31,1.02-.57*dot(uv,uv));
                }
                else if (g<1.5)
                {
                    float2 q=p.xz*8;
                    float radius=length(q);
                    float grain=Clouds(q*3.4);
                    float rough=N(q*104);
                    float inside=saturate(1-radius*.57);
                    float joint=abs(frac(radius*1.21+grain*.052)-.5);
                    float seam=abs(frac(az*4.456+grain*.044)-.5)*radius;
                    float split=exp2(-min(joint*150,seam*89));
                    float vein=exp2(-abs(Clouds(q*6+grain)-.45)*100);
                    float pool=smoothstep(.52,.96,grain+.091*rough+sin(t*.72)*.04);
                    float light=.31+.44*grain+.2*rough;
                    col=float3(.009,.009,.021)*light;
                    float red=.016*grain+.13*vein+split*.081+pool*.235;
                    col+=tint*red*(.26+.73*light)*(1-.67*inside);
                    col+=tint*exp(-abs(radius-2.53)*40)*.121;
                    float haze=smoothstep(2.4,10,radius);
                    col=lerp(col,shadow+tint*(.042+.076*grain),haze);
                    col+=heat*exp(-abs(uv.x+.022*grain)*6)*rough*rough*.046;
                    if (mode==1) col+=tint*grain*grain*.15;
                    if (mode==3) discard;
                    if (mode==4 && abs(p.x)>.186) discard;
                }
                else
                {
                    if (mode==3 || (mode==1 && frac(i.uv.w*3.53)>.64)) discard;
                    // Recede into mist in front of the light source.
                    float reveal=smoothstep(.275,.61,abs(uv.x)+.071*abs(uv.y));
                    if (mode==0 || mode==2) { if (reveal<.018) discard; opacity*=reveal; }
                    float2 st=i.uv.xy;
                    float face=floor(frac(i.uv.w+.001)*100);
                    float stripe=sin(face*.78539+1.6);
                    float veins=Clouds(float2(az*71,p.y*7.9+floor(i.uv.w)*6));
                    float h=exp(-abs(p.y)*7);
                    float seam=abs(st.x-.5);
                    float edge=pow(saturate(seam*2),28);
                    float joint=pow(saturate(abs(st.y-.5)*2),42);
                    float fire=smoothstep(.55,.93,veins+.074*sin(t*3+az*5));
                    col=shadow*(.74+.63*veins)+float3(.011,.013,.028)*(.48+.48*stripe)*veins;
                    col+=tint*(.017+.12*h)*(.27+.5*veins)*(.64+.46*stripe);
                    col+=tint*(.21*h+.032)*(edge+.5*joint);
                    if (g==3) col+=tint*(.085+.43*fire+edge*.28)*(.47+.53*stripe);
                    if (g==4)
                    {
                        float gap=1-smoothstep(.006,.074,seam+abs(st.y-.5)*.064);
                        col+=tint*gap*(.087+.58*fire+.2*h);
                        col+=heat*exp(-seam*82)*(.16+.51*fire);
                    }
                    col+=tint*h*h*.145;
                    col+=heat*(.036+.11*h)*edge*(.4+veins)*saturate(-stripe+.51);
                }
                return half4(col,opacity);
            }
            ENDHLSL
        }
    }
}
