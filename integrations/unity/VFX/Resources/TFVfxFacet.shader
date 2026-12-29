Shader "TextureForge/VFX/Facet"
{
    Properties
    {
        _Field("Density, veins, facets, sparks", 2D) = "gray" {}
        _Color("Body", Color) = (.15,.45,.95,1)
        _Core("Prism", Color) = (.87,1,1,1)
        _Accent("Rim", Color) = (.23,.93,1,1)
        _Energy("Power", Float) = 1
        _Opacity("Opacity", Range(0,1)) = .9
        _Clock("Effect time", Float) = 0
        _Spin("Angular speed", Float) = 28
        _Pulse("Frequency", Float) = .82
        _Turbulence("Curl", Float) = .42
        _Seed("Phase", Float) = 0
        _Detail("Quality", Float) = 3
        _Speed("Advection speed", Float) = 1
    }
    SubShader
    {
        Tags { "Queue"="Transparent-3" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Faceted chips"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Back
            ZWrite On
            Blend One OneMinusSrcAlpha

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex FacetVertex
            #pragma fragment FacetFragment
            #include "TFVfxCommon.hlsl"

            struct Attributes
            {
                float3 p : POSITION;
                float3 n : NORMAL;
                float4 bary : TEXCOORD0;
                float4 paint : TEXCOORD1;
            };
            struct Varyings
            {
                float4 pos : SV_POSITION;
                float3 n : TEXCOORD0;
                float3 view : TEXCOORD1;
                float4 bary : TEXCOORD2;
                float4 paint : TEXCOORD3;
            };

            Varyings FacetVertex(Attributes v)
            {
                Varyings o;
                float3 world = TransformObjectToWorld(v.p);
                o.pos = TransformWorldToHClip(world);
                o.n = SafeNormalize(v.n);
                o.view = GetWorldSpaceViewDir(world);
                o.bary = v.bary;
                o.paint = v.paint;
                return o;
            }

            half4 FacetFragment(Varyings i) : SV_Target
            {
                float3 n = normalize(i.n);
                float3 view = normalize(i.view);
                float3 reflection = reflect(-view, n);
                float sky = saturate(.48 + .52 * dot(n, float3(-.44, .78, -.44)));
                float rim = pow(1 - saturate(dot(view, n)), 3);
                float spec = pow(saturate(dot(reflection, float3(-.52, .78, -.34))), 15);
                float3 pixel = max(fwidth(i.bary.xyz), .00001);
                float3 edge = 1 - smoothstep(.001, .005 + .62 * pixel, i.bary.xyz);
                float seam = max(max(edge.x, edge.y), edge.z);
                float h = i.bary.w;
                float2 uv = float2(.63 * h, .13 * i.bary.z) + n.xy * .5;
                float4 glacial = Field(uv);
                float vein = glacial.g * glacial.g;
                float tilt = .24 + .76 * abs(n.y);
                float depth = .34 + .53 * h + .29 * glacial.b;
                float caustic = exp2(-109 * pow(abs(h - .24 + .11 * glacial.r + .09 * reflection.y), 2));
                float3 rgb = Palette(i.paint.rgb) * (.16 + 1.26 * sky * sky) * depth;
                rgb += _Accent.rgb * (.24 * rim + .26 * h * sky + .13 * vein + .17 * caustic);
                rgb += _Core.rgb * (.97 * spec + (.13 + .61 * tilt) * seam + .025 * glacial.r);
                return Emit(rgb, i.paint.a * 1.14, 1);
            }
            ENDHLSL
        }
    }
}
