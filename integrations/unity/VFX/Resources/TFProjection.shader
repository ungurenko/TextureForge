Shader "TextureForge/VFX/Projection"
{
    Properties
    {
        [NoScaleOffset] _Heat ("Emission", 2D) = "black" {}
        [HideInInspector] _DepthWrite ("Solid", Float) = 0
    }
    SubShader
    {
        Tags { "Queue"="Transparent-9" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Back ZWrite [_DepthWrite] ZTest LEqual Blend One OneMinusSrcAlpha
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            CBUFFER_START(UnityPerMaterial)
                float4 _Pigment, _TimeStyle, _Finish, _Pin;
                float _DepthWrite;
            CBUFFER_END
            TEXTURE2D(_Heat); SAMPLER(sampler_Heat);
            struct Vertex {
                float3 pos:POSITION; float3 normal:NORMAL; float2 uv:TEXCOORD0;
                float4 surface:TEXCOORD1; float3 rest:TEXCOORD2; float4 color:COLOR;
            };
            struct Varyings {
                float4 pos:SV_POSITION;
                float3 tone:TEXCOORD0; float2 uv:TEXCOORD1; float3 rest:TEXCOORD2;
                float3 heat:TEXCOORD3; float3 normal:TEXCOORD4; float3 radius:TEXCOORD5;
            };
            Varyings Vert(Vertex v)
            {
                Varyings o;
                float3 w=TransformObjectToWorld(v.pos);
                o.pos=TransformWorldToHClip(w);
                float3 normal=TransformObjectToWorldNormal(v.normal);
                o.tone.x=1-saturate(dot(normal,GetWorldSpaceNormalizeViewDir(w)));
                o.tone.y=saturate(dot(normal,normalize(float3(-.6,.7,-.52)))*.56+.44);
                o.tone.z=(v.pos.y-_TimeStyle.z)*_TimeStyle.w;
                o.uv=v.uv;
                o.rest=_Finish.y>0 ? v.rest:v.pos;
                o.heat=float3(v.surface.x,v.surface.z,v.color.g);
                o.normal=normal;
                o.radius=(w-_Pin.xyz)*_Pin.w;
                return o;
            }
            float Random2(float2 p)
            {
                float3 v=frac(p.xyx*float3(.1183,.1132,.1276));
                v+=dot(v,v.zxy+13.34);
                return frac((v.x+v.z)*v.y);
            }
            float Cloud(float2 p)
            {
                float2 i=floor(p),f=frac(p);
                f=f*f*(3-2*f);
                return lerp(lerp(Random2(i),Random2(i+float2(1,0)),f.x),
                            lerp(Random2(i+float2(0,1)),Random2(i+1),f.x),f.y);
            }
            half4 Titan(Varyings i)
            {
                float time=_TimeStyle.x;
                float3 hue=_Pigment.rgb;
                float height=saturate(i.tone.z);
                float2 st=float2(i.rest.x*1.7+i.rest.z*.61,i.rest.y-.43*i.rest.z);
                float smoke=Cloud(st*2.7-float2(.17,1.42)*time);
                float flow=Cloud(st*7.3+smoke*2-float2(.17,3.8)*time);
                float flame=Cloud(st*16+float2(flow*2,smoke*.74-time*7.2));
                float curl=smoke*.25+flow*.52+flame*.23;
                // The lower edge rises in ribbons. Solid depth keeps the face
                // clear when the horns, wings and arms cross one another.
                float coverage=.16+.62*height+.53*(curl-.32);
                float edge=coverage-(1-_Pigment.a)*1.32-smoothstep(.55,1.08,length(i.radius));
                float vein=SAMPLE_TEXTURE2D(_Heat,sampler_Heat,i.uv).r;
                clip(edge);
                float rock=1-smoothstep(_Finish.y*.76,max(.001,_Finish.y),abs(i.heat.x-_Finish.x));
                float eye=1-smoothstep(_Finish.w*.76,max(.001,_Finish.w),abs(i.heat.x-_Finish.z));
                eye*=_Finish.w>0?smoothstep(.43,.64,i.heat.z):0;
                float light=saturate(i.tone.y);
                float rim=pow(saturate(i.tone.x),2.27);
                float fringe=exp(-edge*24);
                float fire=saturate(vein*rock*1.28+(_Finish.y>0?i.heat.y*.63:0));
                float pulse=saturate(.91+.15*sin(time*12.7+i.rest.y*7+smoke*9));
                float temp=(.011+.059*light*light+rim*.32+fire*1.34+.87*fringe)*(.847+.26*curl);
                float3 color=lerp(float3(.003,.003,.012),float3(.041,.009,.019),light);
                float3 gold=lerp(hue,float3(1,.76,.29),.72);
                color+=hue*temp*1.21;
                color+=gold*(pow(rim,2.4)*(.12+.63*flow)+pow(fire,3)*.52+fringe*fringe*2.18)*pulse;
                color+=hue*pow(saturate((curl-.37)*1.86),3.7)*(.26+.75*rim)*(.26+rock);
                color+=float3(.034,.031,.083)*saturate(-i.normal.y)*(.63+smoke);
                color=lerp(color,float3(3.2,1.86,.55),eye);
                return half4(color,1);
            }
            half4 Frag(Varyings i):SV_Target
            {
                if (_TimeStyle.y==1) return Titan(i);
                float3 t=i.tone;
                float f=pow(t.x,2.4);
                float heated=smoothstep(.57,.84,t.y)*.45;
                float crest=saturate(t.z*1.6);
                float2 st=float2(i.rest.x*1.52+i.rest.z*.71,i.rest.y-.43*i.rest.z);
                float mist=Cloud(st*5.7-float2(.08,1.6)*_TimeStyle.x);
                float strands=Cloud(st*17+mist*1.75-float2(-.2,3.8)*_TimeStyle.x);
                float wave=sin(t.z*47-_TimeStyle.x*10+mist*4);
                bool solid=_TimeStyle.y>1.5;
                float vein=SAMPLE_TEXTURE2D(_Heat,sampler_Heat,i.uv).r;
                float hot=saturate((_Finish.y>0 ? vein*1.39+i.heat.y*.48:0)+.76*f);
                float face=solid?.18+heated+f*.61:.14+t.y*.11+f*.73+hot*.8;
                float field=1-smoothstep(.41,1.03,length(i.radius));
                float a=solid?.89:saturate(.034+.035*heated+f*.56+hot*.41)*crest;
                if (!solid) a*=smoothstep(.017,.562,mist*.61+strands*.45+.09*hot);
                a=saturate(a*_Pigment.a*field);
                float3 color=_Pigment.rgb*face*(1+wave*.054);
                if (!solid) color+=lerp(_Pigment.rgb,float3(1,.74,.36),.47)*pow(hot,4)*strands*.53;
                return half4(color*a,a);
            }
            ENDHLSL
        }
    }
}
