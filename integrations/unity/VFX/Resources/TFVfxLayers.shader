Shader "TextureForge/VFX/Layers"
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
        Tags { "DisableBatching"="True" "Queue"="Transparent+2" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Atmosphere and filaments"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Off
            ZWrite Off
            Blend One OneMinusSrcAlpha

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex LayerVertex
            #pragma fragment LayerFragment
            #include "TFVfxCommon.hlsl"

            struct Attributes
            {
                float3 p : POSITION;
                float3 axis : NORMAL;
                float4 uv : TEXCOORD0;
                float4 paint : TEXCOORD1;
            };
            struct Varyings
            {
                float4 pos : SV_POSITION;
                float4 uv : TEXCOORD0;
                float4 paint : TEXCOORD1;
            };

            Varyings LayerVertex(Attributes v)
            {
                Varyings o;
                float3 world = TransformObjectToWorld(v.p);
                o.paint = v.paint;
                if (v.uv.z < 6.5)
                {
                    // Expand in the current camera plane. The mesh contains a
                    // centre point and two metric corner offsets per vertex.
                    world += UNITY_MATRIX_V[0].xyz * v.axis.x + UNITY_MATRIX_V[1].xyz * v.axis.y;
                }
                else if (v.uv.z < 9.5)
                {
                    float3 side = cross(GetWorldSpaceNormalizeViewDir(world), v.axis);
                    float width = length(v.axis);
                    float pixel = 2 * abs(TransformWorldToHClip(world).w) /
                        max(1, _ScaledScreenParams.y * abs(UNITY_MATRIX_P._m11));
                    float filtered = max(width, pixel * 1.42);
                    o.paint.w *= saturate(width / max(filtered, 1e-8));
                    world += SafeNormalize(side) * filtered * v.uv.y;
                }
                o.pos = TransformWorldToHClip(world);
                o.uv = v.uv;
                return o;
            }

            half4 LayerFragment(Varyings i) : SV_Target
            {
                float2 p = i.uv.xy;
                float r2 = dot(p,p);
                float t = _Clock * _Speed;
                float phase = i.uv.w;
                float3 tint = Palette(i.paint.rgb);
                int brush = (int)round(i.uv.z);
                float a = i.paint.w;
                float edge = saturate(1 - r2);

                if (brush == 1 || brush == 5 || brush == 6)
                {
                    float spark = exp2(-28 * r2);
                    float glow = exp2(-5.3 * r2) * edge;
                    float rays = 0;
                    if (brush != 5)
                    {
                        float2 star = abs(p);
                        rays = exp2(-7.3 * star.x - 58 * star.y)
                            + exp2(-5.8 * star.y - 62 * star.x);
                        if (brush == 6)
                        {
                            rays += exp2(-152 * p.y * p.y - 3.6 * star.x) * edge;
                            glow += .35 * exp2(-8 * r2);
                        }
                    }
                    return Emit(tint * (.25 * glow + 1.53 * spark + rays), a * edge, .16 * spark);
                }
                if (brush == 2)
                {
                    float halo = exp2(-4.38 * r2) * edge * edge;
                    return Emit(tint, a * halo, .12);
                }
                if (brush >= 7 && brush <= 9)
                {
                    float x = p.y * p.y;
                    float footprint = min(1, fwidth(p.y));
                    float core = exp2(-(brush == 8 ? 34 : 24) * x / (1 + 6 * footprint * footprint))
                        * rsqrt(1 + 4 * footprint * footprint);
                    float soft = exp2(-4.8 * x) * saturate(1 - x);
                    float hard = 1 - smoothstep(.33, 1, abs(p.y));
                    if (brush == 9) return Emit(tint * (.31 + .76 * soft), a * hard, .23);
                    float3 light = tint * (.32 * soft + .76 * core);
                    if (brush == 8) light += _Core.rgb * (.64 * core + .15 * soft);
                    return Emit(light, a * hard, .16 * soft);
                }
                if (brush == 3)
                {
                    // Rising advection, with cooler flame edges and a hot foot.
                    float y = p.y * .5 + .5;
                    float2 uv = float2(.23 * p.x + phase, .39 * p.y - t * .47);
                    float4 field = Field(uv);
                    float curl = (field.r - .5) * (.28 + .66 * _Turbulence);
                    float4 tongues = Field(uv * float2(1.84, 1.12) + float2(curl, -.32 * t));
                    float width = .11 + .66 * (1 - y);
                    float shape = abs(p.x + curl * y + .14 * sin(7 * y + 3 * t + phase) * y) / width;
                    float fuel = 1 - shape - y * .68 + .52 * (tongues.r - .5) + .38 * field.g;
                    float mask = smoothstep(-.05, .29, fuel) * smoothstep(0, .23, y) * (1 - smoothstep(.57, 1, y));
                    mask *= 1 - smoothstep(.72, 1, abs(p.x));
                    float heat = saturate(fuel * .88 + .35 * (1 - y));
                    float3 rgb = lerp(tint, _Accent.rgb, smoothstep(.25, .92, heat));
                    rgb = lerp(rgb, _Core.rgb, smoothstep(.79, 1, heat));
                    return Emit(rgb * (.72 + .5 * heat), a * mask, .61);
                }
                if (brush == 10 || brush == 11)
                {
                    // A Cartesian warp avoids a discontinuity at the polar seam.
                    float r = sqrt(r2);
                    float turn = -radians(_Spin) * _Clock + (1 - r) * (3.4 + _Turbulence);
                    float2 uv = Rotate(p, turn) * .44 + .5;
                    float4 field = Field(uv + .031 * t);
                    float4 lane = Field(uv * 1.51 + float2(field.r, field.b) * .103 - .056 * t);
                    float laneMask = sin(27 * r - 4.7 * t + 6 * field.r + 2.7 * lane.r);
                    float bands = smoothstep(.15, .98, laneMask);
                    float rim = exp2(-161 * (r - .86) * (r - .86));
                    float depth = smoothstep(.04, .81, r);
                    float haze = (.24 + .38 * bands + .33 * lane.g) * field.r * depth;
                    float3 rgb = tint * haze + .47 * _Accent.rgb * rim * (.24 + .75 * field.b);
                    rgb += _Core.rgb * (lane.a * .46 + .25 * field.g * bands) * depth;
                    float opacity = (1 - smoothstep(.84, 1, r)) * a;
                    return Emit(rgb, opacity, brush == 10 ? .92 : .74);
                }

                // Both dry haze and heavy smoke use the field's slow billows.
                float2 uv = .29 * p + float2(phase, phase * .47 - .084 * t);
                float4 cloud = Field(uv);
                float4 fold = Field(1.83 * uv + float2(cloud.r * .15, -.077 * t));
                float curl = cloud.r * .69 + .31 * fold.r;
                float density = smoothstep(.13, .78, curl) * edge * edge;
                if (brush == 4)
                {
                    float light = .12 + .64 * (p.y * .5 + .5) + .24 * fold.b;
                    float3 smoke = lerp(tint * light, _Accent.rgb, .38 * (1 - density) * cloud.r);
                    return Emit(smoke, a * density, .94);
                }
                float wisps = exp2(-94 * (curl - .54) * (curl - .54));
                return Emit(tint * (.59 + .41 * wisps), a * density * .74, .44);
            }
            ENDHLSL
        }
    }
}
