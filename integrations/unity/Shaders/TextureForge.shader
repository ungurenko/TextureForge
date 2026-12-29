Shader "TextureForge/Surface"
{
    Properties
    {
        [Header(Profile controls)]
        _Strength ("Effect strength", Range(0,1)) = 1
        [HideInInspector] _UseFlow ("Hair Studio", Float) = 0
        [NoScaleOffset] _FlowMap ("Strand tangent", 2D) = "gray" {}
        _Direction ("Fibre angle", Range(0,360)) = 0
        _Depth ("Optical depth", Range(0,0.12)) = 0.045
        [HDR] _EffectColor ("Effect tint", Color) = (1,1,1,1)
        _Speed ("Motion speed", Range(0,4)) = 1
        _Cutoff ("Alpha cutoff", Range(0,1)) = 0
        [Header(TextureForge maps)]
        [MainTexture] _BaseMap ("Base color + opacity", 2D) = "white" {}
        [MainColor] _BaseColor ("Tint", Color) = (1,1,1,1)
        [NoScaleOffset][Normal] _BumpMap ("Normal", 2D) = "bump" {}
        [NoScaleOffset] _MetallicGlossMap ("Metallic (R) / smoothness (A)", 2D) = "black" {}
        [NoScaleOffset] _OcclusionMap ("Occlusion", 2D) = "white" {}
        [NoScaleOffset] _EmissionMap ("Emission", 2D) = "black" {}
        [NoScaleOffset] _ParallaxMap ("Height", 2D) = "gray" {}
        [NoScaleOffset] _MaskMap ("Pattern", 2D) = "black" {}
        [NoScaleOffset] _ThicknessMap ("Thickness", 2D) = "gray" {}
        [NoScaleOffset] _SubsurfaceMap ("Subsurface", 2D) = "gray" {}
        [NoScaleOffset] _AnisotropyMap ("Anisotropy", 2D) = "gray" {}
        [NoScaleOffset] _CavityMap ("Cavity", 2D) = "black" {}
        [HideInInspector] _SrcBlend ("Source", Float) = 1
        [HideInInspector] _DstBlend ("Destination", Float) = 0
        [HideInInspector] _ZWrite ("Depth write", Float) = 1
        [HideInInspector] _AlphaToMask ("MSAA coverage", Float) = 0
        [HideInInspector] _Cull ("Culling", Float) = 2
    }
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "Queue"="Geometry" }
        Cull [_Cull]

        HLSLINCLUDE
        #include "TextureForgeCommon.hlsl"
        ENDHLSL

        Pass
        {
            Name "Forward"
            Tags { "LightMode"="UniversalForwardOnly" }
            Blend [_SrcBlend] [_DstBlend]
            AlphaToMask [_AlphaToMask]
            ZWrite [_ZWrite]
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex TFVertex
            #pragma fragment TFFragment
            #pragma shader_feature_local_fragment _ _TF_SKIN _TF_EYE _TF_HAIR _TF_FUR _TF_SILK _TF_VELVET _TF_LEATHER _TF_METAL _TF_GEMSTONE _TF_CRYSTAL _TF_IRIDESCENT _TF_ICE _TF_LAVA _TF_ORGANIC _TF_MAGIC _TF_HOLOGRAPHIC _TF_ETHEREAL
            #pragma shader_feature_local_fragment _ _TF_HIGH _TF_LOW
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile_fragment _ _SHADOWS_SOFT _SHADOWS_SOFT_LOW _SHADOWS_SOFT_MEDIUM _SHADOWS_SOFT_HIGH
            #pragma multi_compile_fragment _ _SCREEN_SPACE_OCCLUSION
            #pragma multi_compile _ _LIGHT_LAYERS
            #pragma multi_compile _ LIGHTMAP_ON
            #pragma multi_compile _ DIRLIGHTMAP_COMBINED
            #pragma multi_compile _ SHADOWS_SHADOWMASK
            #pragma multi_compile _ LIGHTMAP_SHADOW_MIXING
            #pragma multi_compile _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
            #if UNITY_VERSION >= 600010
                #pragma multi_compile _ _CLUSTER_LIGHT_LOOP
            #else
                #pragma multi_compile _ _FORWARD_PLUS
            #endif
            #pragma multi_compile_fog
            #pragma multi_compile_instancing
            #include "TextureForgeLighting.hlsl"
            ENDHLSL
        }
        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode"="ShadowCaster" }
            ColorMask 0
            ZWrite On
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex TFShadowVertex
            #pragma fragment TFDepth
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW
            #pragma multi_compile_instancing
            ENDHLSL
        }
        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode"="DepthOnly" }
            ColorMask R
            ZWrite On
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex TFVertex
            #pragma fragment TFDepth
            #pragma multi_compile_instancing
            ENDHLSL
        }
        Pass
        {
            Name "DepthNormalsOnly"
            Tags { "LightMode"="DepthNormalsOnly" }
            ZWrite On
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex TFVertex
            #pragma fragment TFDepthNormals
            #pragma shader_feature_local_fragment _ _TF_LOW
            #pragma shader_feature_local_fragment _ _TF_EYE
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
            #pragma multi_compile_instancing
            ENDHLSL
        }
    }
    FallBack Off
}
