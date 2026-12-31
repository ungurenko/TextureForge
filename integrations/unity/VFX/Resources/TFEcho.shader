Shader "TextureForge/VFX/Echo"
{
    SubShader
    {
        Tags { "Queue"="Transparent-5" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Back ZWrite Off Blend One OneMinusSrcAlpha
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            CBUFFER_START(UnityPerMaterial)
                float4 _Echo;
            CBUFFER_END
            struct Vertex { float3 pos:POSITION; float3 normal:NORMAL; };
            struct Varyings { float4 pos:SV_POSITION; float glow:TEXCOORD0; };
            Varyings Vert(Vertex v)
            {
                Varyings o;
                float3 w=TransformObjectToWorld(v.pos);
                o.pos=TransformWorldToHClip(w);
                o.glow=1-saturate(dot(TransformObjectToWorldNormal(v.normal),GetWorldSpaceNormalizeViewDir(w)));
                return o;
            }
            half4 Frag(Varyings i):SV_Target
            {
                half e=i.glow*i.glow;
                half a=_Echo.a*(.17+.77*e);
                return half4(_Echo.rgb*(1+e*.93)*a,a*.66);
            }
            ENDHLSL
        }
    }
}
