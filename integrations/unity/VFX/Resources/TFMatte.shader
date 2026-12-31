Shader "TextureForge/VFX/ReviewMatte"
{
    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Cull Back ZWrite On ZTest LEqual
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            CBUFFER_START(UnityPerMaterial)
                float4 _IdColor;
            CBUFFER_END
            float4 Vert(float3 pos:POSITION):SV_POSITION { return TransformObjectToHClip(pos); }
            half4 Frag():SV_Target { return _IdColor; }
            ENDHLSL
        }
    }
}
