Shader "TextureForge/VFX/Shield"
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
        Tags { "Queue"="Transparent" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Lattice"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Back
            ZWrite Off
            Blend One OneMinusSrcAlpha

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex ShieldVertex
            #pragma fragment ShieldFragment
            #include "TFVfxCommon.hlsl"

            struct Attributes { float3 p : POSITION; };
            struct Varyings
            {
                float4 pos : SV_POSITION;
                float3 n : TEXCOORD0;
                float3 view : TEXCOORD1;
            };

            Varyings ShieldVertex(Attributes v)
            {
                Varyings o;
                float3 world = TransformObjectToWorld(v.p);
                o.pos = TransformWorldToHClip(world);
                o.n = v.p * 2;
                o.view = GetWorldSpaceViewDir(world);
                return o;
            }

            float Cells(float2 p)
            {
                float2 extent = float2(1, 1.73205);
                float2 a = p - extent * round(p / extent);
                float2 b = p - extent * (round(p / extent - .5) + .5);
                float2 q = abs(dot(a,a) < dot(b,b) ? a : b);
                float d = .5 - max(q.x, dot(q, float2(.5,.866025)));
                return 1 - smoothstep(.007, .01 + max(.012, .81 * fwidth(d)), d);
            }

            half4 ShieldFragment(Varyings i) : SV_Target
            {
                float3 n = normalize(i.n);
                float incidence = saturate(dot(n, normalize(i.view)));
                float rim = pow(1 - incidence, 2.1);
                n.xz = Rotate(n.xz, _Clock * radians(_Spin));
                float3 w = pow(abs(n), 6);
                w /= max(.001, w.x + w.y + w.z);
                float3 p = n * 4;
                float lattice = dot(w, float3(Cells(p.yz), Cells(p.xz), Cells(p.xy)));
                float y = n.y * .49 + .5;
                float sweep = exp2(-174 * pow(abs(y - frac(_Clock * _Speed * .29)), 2));
                float4 field = Field(n.xy * .43 + n.z * .16 + .04 * _Clock * _Speed);
                float3 rgb = _Color.rgb * (.49 + .43 * field.r) + _Accent.rgb * (.73 * lattice + .78 * rim);
                rgb += _Core.rgb * (.42 * lattice * sweep + .51 * rim * rim);
                return Emit(rgb, .15 + .35 * lattice + .69 * rim + .12 * sweep, .58);
            }
            ENDHLSL
        }
    }
}
