#ifndef TEXTUREFORGE_COMMON_INCLUDED
#define TEXTUREFORGE_COMMON_INCLUDED

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Shadows.hlsl"

// Keep this layout identical across forward, depth and shadow variants (SRP Batcher).
CBUFFER_START(UnityPerMaterial)
    float4 _BaseMap_ST;
    half4 _BaseColor, _EffectColor;
    float _UseFlow, _Strength, _Direction, _Depth, _Speed, _Cutoff;
    float _SrcBlend, _DstBlend, _ZWrite, _Cull, _AlphaToMask;
CBUFFER_END

TEXTURE2D(_BaseMap); SAMPLER(sampler_BaseMap);
TEXTURE2D(_BumpMap);
TEXTURE2D(_MetallicGlossMap);
TEXTURE2D(_OcclusionMap);
TEXTURE2D(_EmissionMap);
TEXTURE2D(_ParallaxMap);
TEXTURE2D(_MaskMap);
TEXTURE2D(_ThicknessMap);
TEXTURE2D(_SubsurfaceMap);
TEXTURE2D(_AnisotropyMap);
TEXTURE2D(_CavityMap);
TEXTURE2D(_FlowMap);
#define TF_SAMPLE(map, uv) SAMPLE_TEXTURE2D(map, sampler_BaseMap, uv)

struct TFInput
{
    float3 positionOS : POSITION;
    float3 normalOS : NORMAL;
    float4 tangentOS : TANGENT;
    float2 uv : TEXCOORD0;
    float2 lightmapUV : TEXCOORD1;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct TFVaryings
{
    float4 positionCS : SV_POSITION;
    float3 positionWS : TEXCOORD0;
    float3 normalWS : TEXCOORD1;
    float4 tangentWS : TEXCOORD2;
    float2 uv : TEXCOORD3;
    half fog : TEXCOORD4;
    float2 lightmapUV : TEXCOORD5;
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

TFVaryings TFVertex(TFInput v)
{
    UNITY_SETUP_INSTANCE_ID(v);
    TFVaryings o = (TFVaryings)0;
    UNITY_TRANSFER_INSTANCE_ID(v, o);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
    o.positionWS = TransformObjectToWorld(v.positionOS);
    o.positionCS = TransformWorldToHClip(o.positionWS);
    o.normalWS = TransformObjectToWorldNormal(v.normalOS);
    o.tangentWS = float4(TransformObjectToWorldDir(v.tangentOS.xyz, false), v.tangentOS.w * GetOddNegativeScale());
    o.uv = TRANSFORM_TEX(v.uv, _BaseMap);
#if defined(LIGHTMAP_ON)
    o.lightmapUV = v.lightmapUV * unity_LightmapST.xy + unity_LightmapST.zw;
#endif
    o.fog = ComputeFogFactor(o.positionCS.z);
    return o;
}

float3 _LightDirection, _LightPosition;

TFVaryings TFShadowVertex(TFInput v)
{
    TFVaryings o = TFVertex(v);
#if defined(_CASTING_PUNCTUAL_LIGHT_SHADOW)
    float3 toLight = SafeNormalize(_LightPosition - o.positionWS);
#else
    float3 toLight = _LightDirection;
#endif
    float3 biased = ApplyShadowBias(o.positionWS, o.normalWS, toLight);
    o.positionCS = TransformWorldToHClip(biased);
#if UNITY_VERSION >= 600070
    o.positionCS = ApplyShadowClamping(o.positionCS);
#elif !defined(_CASTING_PUNCTUAL_LIGHT_SHADOW)
    #if UNITY_REVERSED_Z
        o.positionCS.z = min(o.positionCS.z, o.positionCS.w * UNITY_NEAR_CLIP_VALUE);
    #else
        o.positionCS.z = max(o.positionCS.z, o.positionCS.w * UNITY_NEAR_CLIP_VALUE);
    #endif
#endif
    return o;
}

void TFCutout(float2 uv)
{
    if (_Cutoff > 0) clip(TF_SAMPLE(_BaseMap, uv).a * _BaseColor.a - _Cutoff);
}

half TFDepth(TFVaryings i) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(i);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);
    TFCutout(i.uv);
    return i.positionCS.z;
}

// T and B follow the generated texture, including mirrored UVs. Mesh tangents
// are preferred. A stable fallback keeps flat, tangent-free meshes usable.
float3x3 TFFrame(TFVaryings i, half side)
{
    float3 n = normalize(i.normalWS);
    float3 t = i.tangentWS.xyz - n * dot(n, i.tangentWS.xyz);
    if (dot(t,t) < 1e-8)
        t = cross(abs(n.y) < .99 ? float3(0,1,0) : float3(1,0,0), n);
    t = normalize(t);
    float3 b = cross(n,t) * (i.tangentWS.w < 0 ? -1 : 1);
    return float3x3(t, b, side * n);
}

half3 TFTangentNormal(float2 uv)
{
#if defined(_TF_LOW)
    return half3(0,0,1);
#else
    half3 n = UnpackNormal(TF_SAMPLE(_BumpMap, uv));
    #if defined(_TF_EYE)
        n = normalize(lerp(n, half3(0,0,1), .92 * saturate(_Strength)));
    #endif
    return n;
#endif
}

half4 TFDepthNormals(TFVaryings i, FRONT_FACE_TYPE face : FRONT_FACE_SEMANTIC) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(i);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);
    TFCutout(i.uv);
    float3x3 frame = TFFrame(i, IS_FRONT_VFACE(face, 1, -1));
    float3 n = normalize(mul(TFTangentNormal(i.uv), frame));
#if defined(_GBUFFER_NORMALS_OCT)
    float2 oct = PackNormalOctQuadEncode(n);
    return half4(PackFloat2To888(saturate(oct * 0.5 + 0.5)), 0);
#else
    return half4(n, 0);
#endif
}
#endif
