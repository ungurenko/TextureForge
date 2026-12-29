Shader "TextureForge/VFX/Composer"
{
    SubShader
    {
        Tags { "Queue"="Transparent+32" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Crystal, ink and filaments"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Off
            ZWrite Off
            Blend One OneMinusSrcAlpha
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            struct App { float4 pos : POSITION; float4 tint : COLOR; float4 uv : TEXCOORD0; };
            struct Out { float4 pos : SV_POSITION; half4 tint : COLOR; float4 uv : TEXCOORD0; };
            Out Vert(App v)
            {
                Out o;
                float3 w=TransformObjectToWorld(v.pos.xyz);
                // Only spark glyphs face the active camera. Everything else is real geometry.
                if (v.uv.w>1.5 && v.uv.w<2.5) w += (UNITY_MATRIX_V[0].xyz*v.uv.x + UNITY_MATRIX_V[1].xyz*v.uv.y)*v.uv.z;
                o.pos=TransformWorldToHClip(w);
                o.tint=v.tint;
                o.uv=v.uv;
                return o;
            }
            half4 Frag(Out i) : SV_Target
            {
                half3 col=i.tint.rgb;
                half a=i.tint.a;
                half cover=1;
                if(i.uv.w>3.5)
                {
                    float x=i.uv.x, t=i.uv.y, k=i.uv.z;
                    float lane=x+.09*sin(t*24+k*5)+.055*sin(t*60+k);
                    half vein=pow(saturate(1-abs(sin(lane*13+t*3))),6);
                    half rim=pow(abs(x),4);
                    half glint=exp2(-26*(lane-.22)*(lane-.22));
                    col=col*(.065+.36*(1-x*x)+.66*rim+.37*vein)+half3(.09,.31,.33)*glint;
                    a*=smoothstep(0,.094,t)*.92;
                }
                else if(i.uv.w>2.5)
                {
                    float x=i.uv.x, t=i.uv.y, k=i.uv.z;
                    float d=x+.18*sin(16*t+4*k)+.1*sin(47*t+13*k)+.07*sin(87*t+x);
                    float fault=abs(sin(5*d+11*k+3*t));
                    half hot=exp2(-160*fault*fault)*(1-smoothstep(.19,.76,t));
                    half edge=pow(abs(x),5);
                    half3 basalt=half3(.025,.013,.028)+col*(.035+.16*abs(d)+.58*edge);
                    half3 enamel=lerp(col,half3(1,.85,.56),t*t)*(.44+.6*(1-abs(x))+.36*edge);
                    col=lerp(basalt,enamel,smoothstep(.15,.83,t+.058*sin(6*d)));
                    col+=i.tint.rgb*(hot*1.72+edge*.49+t*t*t*.74);
                }
                else if(i.uv.w>1.5)
                {
                    float d=dot(i.uv.xy,i.uv.xy);
                    float star=exp2(-80*d);
                    a*=saturate(1-d);
                    col=col*(exp2(-6*d)*.52+star)+star*.7;
                    cover=.18;
                }
                else if(i.uv.w>.5)
                {
                    half f=abs(i.uv.x);
                    half h=saturate(1-f);
                    half core=exp2(-35*f*f);
                    col=(.48*h*h+core)*col + .36*core*core;
                    cover=.45*h;
                    a*=h;
                }
                return half4(col*a,a*cover);
            }
            ENDHLSL
        }
    }
}
