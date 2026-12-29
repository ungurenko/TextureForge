// Forward shading for URP. One local keyword selects one material response.
// Keep the URP BRDF for probes, additional lights and the base layer.
#if defined(_TF_CRYSTAL) || defined(_TF_ETHEREAL) || defined(_TF_HOLOGRAPHIC)
    #define TF_TRANSLUCENT 1
#endif
#if defined(_TF_HIGH) && (defined(_TF_EYE) || defined(_TF_ORGANIC) || defined(_TF_METAL) || defined(_TF_LEATHER) || defined(_TF_CRYSTAL) || defined(_TF_GEMSTONE))
    #define TF_COATED 1
#endif
#if UNITY_VERSION < 600070
    #if defined(TF_TRANSLUCENT)
        #define _SURFACE_TYPE_TRANSPARENT 1
    #endif
    #if defined(TF_COATED)
        #define _CLEARCOAT 1
    #endif
#endif
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
#if defined(_TF_CRYSTAL) && !defined(_TF_LOW)
    #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareOpaqueTexture.hlsl"
#endif

half3 TFSpectrum(float cycles)
{
    return .5 + .5 * cos(6.2831853 * (cycles + float3(0, .666667, .333333)));
}

float TFSquare(float x) { return x * x; }

half4 TFFragment(TFVaryings i, FRONT_FACE_TYPE face : FRONT_FACE_SEMANTIC) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(i);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);
    float3x3 frame = TFFrame(i, IS_FRONT_VFACE(face, 1, -1));
    float3 view = GetWorldSpaceNormalizeViewDir(i.positionWS);
    float3 viewTS = mul(frame, view);
    float2 uv = i.uv;
    float amount = saturate(_Strength);
    float depth = _Depth * amount;
    float time = _Time.y * _Speed;

#if defined(_TF_EYE) && !defined(_TF_LOW)
    // Refraction through a smooth cornea. Move the entire iris and pupil as
    // one layer, fading the displacement into the sclera at the limbus.
    float2 center = frac(uv) - .5;
    float aperture = 1 - smoothstep(.285, .37, length(center));
    float3 ray = refract(-viewTS, float3(0,0,1), 1.0 / 1.376);
    float irisDepth = depth * aperture;
    #if defined(_TF_HIGH)
        irisDepth *= 1 + 2 * (TF_SAMPLE(_ParallaxMap, uv).r - .5);
    #endif
    uv += ray.xy * irisDepth / max(.3, -ray.z);
#endif
    half4 base = TF_SAMPLE(_BaseMap, uv) * _BaseColor;
    if (_Cutoff > 0) clip(base.a - _Cutoff);
    half4 packed = TF_SAMPLE(_MetallicGlossMap, uv);
    SurfaceData s = (SurfaceData)0;
    s.albedo = base.rgb;
    s.metallic = packed.r;
    s.smoothness = packed.a;
    s.emission = TF_SAMPLE(_EmissionMap, uv).rgb;
    s.occlusion = 1;
    s.alpha = 1;
    s.normalTS = TFTangentNormal(uv);
#if defined(_TF_HIGH)
    s.occlusion = TF_SAMPLE(_OcclusionMap, uv).r;
#endif

    InputData inputData = (InputData)0;
    inputData.positionWS = i.positionWS;
    inputData.positionCS = i.positionCS;
    inputData.normalWS = normalize(mul(s.normalTS, frame));
    inputData.viewDirectionWS = view;
    inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(i.positionCS);
    inputData.shadowMask = SAMPLE_SHADOWMASK(i.lightmapUV);
#if defined(LIGHTMAP_ON)
    inputData.bakedGI = SAMPLE_GI(i.lightmapUV, half3(0,0,0), inputData.normalWS);
#else
    inputData.bakedGI = SampleSH(inputData.normalWS);
#endif
#if defined(_ADDITIONAL_LIGHTS_VERTEX)
    inputData.vertexLighting = VertexLighting(i.positionWS, inputData.normalWS);
#endif
#if defined(TF_TRANSLUCENT)
    const bool transparent = true;
#else
    const bool transparent = false;
#endif
#if defined(TF_COATED)
    const bool coated = true;
#else
    const bool coated = false;
#endif
#if UNITY_VERSION >= 600070
    inputData.preExposureMultiplier = GetPreExposureMultiplier();
    inputData.shadowCoord = TransformWorldToShadowCoord(i.positionWS, transparent);
    Light key = GetMainLight(inputData.shadowCoord, i.positionWS, inputData.shadowMask, true, transparent);
#else
    inputData.shadowCoord = TransformWorldToShadowCoord(i.positionWS);
    Light key = GetMainLight(inputData.shadowCoord, i.positionWS, inputData.shadowMask);
#endif
    float3 n = inputData.normalWS;
    float3 h = SafeNormalize(view + key.direction);
    float ndl = dot(n, key.direction);
    float ndh = saturate(dot(n, h));
    float rim = 1 - saturate(dot(n, view));
    half3 irradiance = key.color * (key.distanceAttenuation * key.shadowAttenuation);
#if defined(_LIGHT_LAYERS)
    if (!IsMatchingLightLayer(key.layerMask, GetMeshRenderingLayer())) irradiance = 0;
#endif
    half3 direct = irradiance * saturate(ndl);
    half3 ambient = inputData.bakedGI;
    half3 accent = 0;
    // Unused reads and intermediate values disappear per compiled variant.
    half motif = TF_SAMPLE(_MaskMap, uv).r;
    half thickness = TF_SAMPLE(_ThicknessMap, uv).r;
    half relief = TF_SAMPLE(_ParallaxMap, uv).r;
    half anisotropy = TF_SAMPLE(_AnisotropyMap, uv).r;
    float angle = radians(_Direction);
#if defined(_TF_HAIR) || defined(_TF_SILK) || defined(_TF_METAL)
    if (_UseFlow > .5)
    {
        float2 flow = TF_SAMPLE(_FlowMap, uv).rg * 2 - 1;
        // Hair follows the weft. Brushed metal and silk use the warp.
        // The signed RG vector is defined in the mesh UV tangent frame.
        #if defined(_TF_HAIR)
            if (dot(flow,flow) > .01) angle += atan2(flow.x,flow.y);
        #else
            if (dot(flow,flow) > .01) angle -= atan2(flow.y,flow.x);
        #endif
    }
#endif
    float3 warp = cos(angle) * frame[0] - sin(angle) * frame[1];
    float3 weft = sin(angle) * frame[0] + cos(angle) * frame[1];

    #include "TextureForgeResponses.hlsl"

#if UNITY_VERSION >= 600070
    float4 color = UniversalFragmentPBR(inputData, s, false, true, false, coated, true, transparent, true);
#else
    float4 color = UniversalFragmentPBR(inputData, s);
#endif
    color.rgb += accent * _Strength * _EffectColor.rgb;
#if UNITY_VERSION >= 600070
    color.rgb = ClampExposed(inputData.preExposureMultiplier * BlendDistanceFog(color.rgb, i.positionCS));
#else
    color.rgb = MixFog(color.rgb, i.fog);
#endif

#if defined(_TF_CRYSTAL) && !defined(_TF_LOW)
    // Without an opaque camera texture the same asset uses tinted transparency.
    // Screen color is already exposed and fogged; do not light it a second time.
    if (_CameraOpaqueTexture_TexelSize.z > 4 && _CameraOpaqueTexture_TexelSize.w > 4)
    {
        float3 incidentVS = TransformWorldToViewDir(-view, false);
        float3 transmittedVS = refract(incidentVS, TransformWorldToViewDir(n, false), 1.0 / 1.48);
        float2 offset = (incidentVS.xy - transmittedVS.xy) * depth * (1.3 + thickness);
        offset.x *= _ScaledScreenParams.y / _ScaledScreenParams.x;
        #if UNITY_UV_STARTS_AT_TOP
            offset.y = -offset.y;
        #endif
        float2 screen = inputData.normalizedScreenSpaceUV;
        float3 transmitted = SampleSceneColor(screen - offset);
        #if defined(_TF_HIGH)
            transmitted.r = SampleSceneColor(screen - offset * 1.055).r;
            transmitted.b = SampleSceneColor(screen - offset * .945).b;
        #endif
        transmitted *= lerp(1, sqrt(base.rgb), .43 * amount);
        float contribution = (1 - s.alpha) * amount * base.a;
        color.rgb = (color.rgb * s.alpha + transmitted * contribution) / max(.001, s.alpha + contribution);
        s.alpha += contribution;
    }
#endif
#if defined(_TF_HAIR) || defined(_TF_FUR)
    // Preserve fractional coverage at strand edges with MSAA. Ordinary depth
    // and shadow passes keep the same geometric cutoff.
    s.alpha = .5 + (base.a - _Cutoff) / max(fwidth(base.a), .001);
#endif
    return half4(max(0, color.rgb), saturate(s.alpha));
}
