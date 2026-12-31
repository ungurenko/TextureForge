Shader "TextureForge/VFX/Refraction"
{
    SubShader
    {
        Tags { "Queue"="Transparent-150" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Local pressure and refraction"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Blend SrcAlpha OneMinusSrcAlpha, Zero One
            Cull Off ZWrite Off ZTest LEqual
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareOpaqueTexture.hlsl"
            struct App { float4 pos:POSITION; float4 tint:COLOR; float4 data:TEXCOORD0; float4 info:TEXCOORD1; };
            struct Out { float4 pos:SV_POSITION; half4 tint:COLOR; float2 p:TEXCOORD0; float4 info:TEXCOORD1; };
            Out Vert(App v)
            {
                Out o;
                float3 w=TransformObjectToWorld(v.pos.xyz);
                w+=UNITY_MATRIX_V[0].xyz*v.data.x*v.data.z+UNITY_MATRIX_V[1].xyz*v.data.y*v.data.w;
                o.pos=TransformWorldToHClip(w);
                o.tint=v.tint; o.p=v.data.xy; o.info=v.info;
                return o;
            }
            half4 Frag(Out i):SV_Target
            {
                float2 p=i.p;
                float r=max(length(p),.0001);
                clip(1-r);
                float2 n=p/r, tang=float2(-n.y,n.x);
                float u=i.info.z, style=i.info.w, width=i.info.y;
                float2 uv=GetNormalizedScreenSpaceUV(i.pos);
                float ring=0, mask=0;
                float2 field=0;
                float fade=1-smoothstep(.88,1,r);
                if (style<.5)
                {
                    float d=(r-.04-.93*(1-(1-u)*(1-u)))/width;
                    mask=exp2(-2*d*d);
                    field=n*(mask*(1-2.7*d*d));
                    ring=exp2(-22*(d-.18)*(d-.18))*.17;
                }
                else if (style<1.5)
                {
                    float2 a=p*float2(11,7)-float2(2,15)*u;
                    float curl=sin(a.y+2*sin(1.63*a.x+a.y*.77))+sin(2.04*a.x-2.3*a.y+sin(a.x)*3);
                    mask=(1-r*r)*(.74+.26*sin(a.x-a.y+curl));
                    field=float2(.55*curl,.18*cos(a.y-a.x*2)+.18)*mask;
                }
                else if (style<2.5)
                {
                    float phi=atan2(n.y,n.x);
                    float wave=sin(5*phi+10*r+u*5);
                    float d=r-(.81-.66*smoothstep(.12,.8,u));
                    mask=saturate(.67*(1-r*r)+.49*exp2(-d*d*30));
                    field=(-n*(.53+.24*wave)+tang*(.46+.33*sin(8*r-u*7)))*mask*smoothstep(0,.12,r);
                    ring=.14*exp2(-900*(d+.034*wave)*(d+.034*wave));
                }
                else
                {
                    float rays=abs(cos(6*atan2(n.y,n.x)+u*1.6));
                    float d=(r-.26-.63*u)/width;
                    mask=(.3+.7*pow(rays,6))*exp2(-1.32*d*d);
                    field=(n+.13*tang)*mask;
                    ring=.22*mask*mask;
                }
                float2 border=min(uv,1-uv);
                fade*=smoothstep(0,.055,min(border.x,border.y));
                float2 delta=field*(i.info.x/1080.0)*float2(_ScaledScreenParams.y/_ScaledScreenParams.x,1)*fade;
                delta.y*=_ProjectionParams.x;
                float2 at=clamp(uv+delta,.001,.999);
                half3 col=SampleSceneColor(at);
                if (style>1.5 || style<.5)
                {
                    col.r=SampleSceneColor(clamp(at+delta*.22,.001,.999)).r;
                    col.b=SampleSceneColor(clamp(at-delta*.22,.001,.999)).b;
                }
                return half4(col+ring*i.tint.rgb,fade*saturate(3*mask)*i.tint.a);
            }
            ENDHLSL
        }
    }
}
