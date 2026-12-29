#ifndef TF_VFX_COMMON
#define TF_VFX_COMMON

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

TEXTURE2D(_Field);
SAMPLER(sampler_Field);
CBUFFER_START(UnityPerMaterial)
    float4 _Color, _Core, _Accent;
    float _Clock, _Energy, _Opacity, _Spin, _Pulse, _Turbulence, _Seed, _Detail, _Speed;
CBUFFER_END

float4 Field(float2 uv)
{
    return SAMPLE_TEXTURE2D(_Field, sampler_Field, uv);
}

float3 Palette(float3 weights)
{
    return _Color.rgb * weights.x + _Core.rgb * weights.y + _Accent.rgb * weights.z;
}

float2 Rotate(float2 p, float angle)
{
    float s, c;
    sincos(angle, s, c);
    return float2(p.x*c - p.y*s, p.x*s + p.y*c);
}

half4 Emit(float3 rgb, float alpha, float coverage)
{
    float opacity = saturate(alpha * _Opacity);
    float pulse = .944 + .056 * cos(_Clock * _Pulse * 6.283185);
    float3 light = rgb * max(0, _Energy) * pulse * opacity;
    #if defined(UNITY_COLORSPACE_GAMMA)
    light = LinearToSRGB(max(0, light));
    #endif
    return half4(light, opacity * coverage);
}
#endif
