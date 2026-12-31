Shader "TextureForge/VFX/Stage"
{
    SubShader
    {
        Tags { "Queue"="Transparent-250" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Atmosphere and lens"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Off ZWrite Off ZTest Always Blend Off
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareOpaqueTexture.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"
            CBUFFER_START(UnityPerMaterial)
                float4 _Mood, _SkyInk, _LightFx, _OriginFx, _Beat, _CutFx, _LensFx, _Strike;
                float4 _Anchors[12],_Ends[12],_Pigments[12],_Masks[12];
            CBUFFER_END
            struct Vertex { float3 pos:POSITION; };
            struct Varyings { float4 pos:SV_POSITION; };
            Varyings Vert(Vertex input)
            {
                Varyings o;
                o.pos=float4(input.pos.xy,0,1);
                return o;
            }
            float Field(float2 p)
            {
                return .5+.21*sin(p.x*3.1+sin(p.y*4.4))+.18*sin(p.y*5.7+sin(p.x*4.2))+.11*sin(p.y*8.3+p.x*11.7);
            }
            half4 Frag(Varyings input):SV_Target
            {
                float2 uv=GetNormalizedScreenSpaceUV(input.pos);
                float2 px=rcp(_ScaledScreenParams.xy);
                float t=_LensFx.z;
                float depth=SampleSceneDepth(uv);
                float eye=LinearEyeDepth(depth,_ZBufferParams);
                #if !UNITY_REVERSED_Z
                    depth=lerp(UNITY_NEAR_CLIP_VALUE,1,depth);
                #endif
                float3 w=ComputeWorldSpacePosition(uv,depth,UNITY_MATRIX_I_VP);
                float3 dx=ddx(w),dy=ddy(w);
                float3 n=SafeNormalize(cross(dx,dy));
                float rim=1-saturate(abs(dot(n,GetWorldSpaceNormalizeViewDir(w))));
                float edge=saturate((length(dx)+length(dy))*50/max(1.,eye)-.32);
                float3 base=SampleSceneColor(uv);
                float3 col=base;
                float blur=_LensFx.y*smoothstep(.55,4.,abs(eye-_LensFx.x));
                float gain=_Mood.x;
                if (blur>.012 || _LightFx.y*gain>.002)
                {
                    float2 d=px*(1.+4.7*blur);
                    float3 around=.25*(SampleSceneColor(uv+d)+SampleSceneColor(uv-d)
                        +SampleSceneColor(uv+float2(-d.x,d.y))+SampleSceneColor(uv+float2(d.x,-d.y)));
                    col=lerp(col,around,blur*.74);
                    col+=max(0.,around-.46)*_LightFx.y*gain*.38;
                }
                const float3 rgb=float3(.2126,.7152,.0722);
                float2 screen=(uv-.5)*float2(1.48,1);
                float vignette=smoothstep(.16,.88,length(screen));
                if (gain>.0001)
                {
                    float mode=_LightFx.w;
                    float3 p=w-_OriginFx.xyz;
                    float3 ink=_SkyInk.xyz;
                    float axis=screen.x+.37*screen.y;
                    float beams=.5+.27*sin(axis*37+t*.72)+.14*sin(axis*82-3*t)+.09*sin(axis*164+t);
                    beams=beams*beams*(.16+.84*smoothstep(2.,21.,eye));
                    float ground=saturate(1-abs(w.y)*2.1);
                    float shadow=saturate(vignette*.47+.46*smoothstep(1.,8.,length(p.xz)));
                    float3 a=col*exp2(_Mood.y);
                    a=lerp(dot(a,rgb).xxx,a,_Mood.z);
                    a*=lerp(1.,.51+ink*1.14,_SkyInk.w);
                    float3 haze=ink*.08+float3(.002,.003,.009);
                    float fog=smoothstep(3.,29.,eye)*_Mood.w;
                    if (mode==2 || mode==6)
                    {
                        // Crossed wave fronts are evaluated in world space, including on skin.
                        float2 q=(w.xz+float2(.33,-.62)*w.y)*(mode==6?1.77:.73);
                        float2 v=sin(q*3.9+cos(q.yx*3.3+t*1.37)+t*.78);
                        float lines=abs(v.x+v.y+.34*cos(t*2+q.y*5.2));
                        float caustic=(exp2(-9*lines)+.23*exp2(-3*lines))*(.15+.85*abs(n.y));
                        a+=ink*caustic*_LightFx.y*.33;
                        haze*=1.24;
                        if (mode==2)
                        {
                            float2 q2=screen*float2(4,2)+float2(.3*t,0);
                            float shade=smoothstep(.23,.74,Field(q2));
                            a*=1-shade*ground*_LightFx.z*.54;
                        }
                    }
                    if (mode==1 || mode==4)
                    {
                        float halo=exp2(-.8*length(p.xz))*saturate(1.43-w.y*.43);
                        float flicker=.76+.24*Field(w.xz*.87+float2(t,0));
                        a+=ink*(.015+.092*halo)*flicker*(.32+abs(n.y));
                        haze*=.59;
                    }
                    if (mode==3)
                    {
                        float glow=exp2(-.26*dot(p.xz,p.xz));
                        a+=ink*(.063*glow+.08*rim*rim)*_LightFx.y;
                        haze=lerp(haze,float3(.21,.17,.13),.35);
                    }
                    a*=1-shadow*_LightFx.z;
                    a=lerp(a,haze,fog);
                    a+=ink*_LightFx.x*beams*(.046+.118*smoothstep(4.,12.,eye));
                    col=lerp(col,max(0.,a),gain);
                }
                [loop] for (int j=0;j<(int)_LensFx.w;j++)
                {
                    float3 d=w-_Anchors[j].xyz;
                    float r=_Anchors[j].w;
                    float along=0;
                    if (_Masks[j].x==4)
                    {
                        float3 run=_Ends[j].xyz-_Anchors[j].xyz;
                        along=saturate(dot(d,run)/max(.0001,dot(run,run)));
                        d-=along*run;
                    }
                    float k=1-smoothstep(.55,1.,length(d*float3(1.,.63,1.))/r);
                    k*=smoothstep(.02,.21,w.y);
                    if (k<.001) continue;
                    float3 ink=_Pigments[j].rgb;
                    float amount=k*_Pigments[j].w;
                    float mode=_Masks[j].x;
                    float u=_Masks[j].y;
                    float2 q=float2(w.x+.67*w.z,w.y-.38*w.z);
                    float accent=pow(rim,2.4)*.69+edge*.4;
                    if (mode==1)
                    {
                        float2 v=q*float2(7.7,3.8)+_Masks[j].w*.069;
                        float vein=abs(sin(v.x+.73*sin(v.y*2)+.32*sin(v.x*2.7+v.y*4)+.09*cos(v.y*11+t)));
                        accent=accent*.72+exp2(-20*vein)*(.64+.55*sin(6.7*w.y-17*t));
                    }
                    else if (mode==2)
                    {
                        float height=d.y/r+Field(q*2.1)*.52+1.25-3.1*u;
                        float hot=exp2(-13*abs(height));
                        col=lerp(col,ink*.11,amount*.64*smoothstep(-.05,.25,height));
                        accent=.56*accent+1.56*hot;
                    }
                    else if (mode==3)
                    {
                        // The core of the metal reaches white last. Keep the
                        // engraved grooves visible as the hot edge rolls up.
                        float burn=saturate(.38+u*.88-.29*d.y/r+.31*(Field(q*3.1)-.5));
                        float relief=smoothstep(.03,.54,dot(base,rgb));
                        float3 metal=lerp(ink*float3(.98,.19,.015),ink*1.41,burn);
                        col=lerp(col,metal*(.18+relief*.89),saturate(amount*burn*.73));
                        accent=.27*accent+.084*relief;
                    }
                    else if (mode==4)
                    {
                        // Drive a line of heat from the shoulder to the striking
                        // edge. Use the actual metal's creases, patina and vents.
                        float red=max(0,base.r-.82*base.b);
                        float relief=smoothstep(.019,.34,dot(base,rgb));
                        float vein=smoothstep(.21,.98,red);
                        float lead=1.65*u-.063-along+.093*relief;
                        float front=smoothstep(-.09,.055,lead);
                        float flux=saturate(amount*front);
                        float hot=pow(saturate(1.79*vein+relief*.49+rim*.21),1.42);
                        float3 coat=lerp(ink*.055+base*.49,ink*1.41,hot);
                        coat+=float3(1,.68,.19)*pow(vein,3)*.95;
                        coat+=lerp(ink,float3(1,.83,.33),.6)*exp2(-abs(lead)*34)*.57;
                        col=lerp(col,coat,flux);
                        accent=front*(.56*accent+rim*rim*.23+.082*relief);
                    }
                    col+=ink*amount*accent;
                }
                if (_Beat.a>.001)
                {
                    float value=dot(base,rgb);
                    float bright=smoothstep(.095,.21,value);
                    float3 graphic=lerp(float3(.003,.004,.012),_Beat.rgb*.84,bright);
                    graphic+=_Beat.rgb*saturate(edge+rim*rim*.62)*.42;
                    if (_Strike.w>0)
                    {
                        // Preserve the fighters' depth silhouettes. Put the
                        // hottest, shortest glint at the point of contact only.
                        float4 h=ComputeScreenPos(TransformWorldToHClip(_Strike.xyz));
                        float2 at=h.xy/max(h.w,.001);
                        float2 p=(uv-at)*float2(_ScaledScreenParams.x/_ScaledScreenParams.y,1);
                        float phase=_Strike.w-1;
                        float r=length(p);
                        float falloff=saturate((h.w+1.64-eye)*.85)*smoothstep(.01,.26,w.y);
                        float3 ink=float3(.003,.002,.009);
                        float3 light=_Beat.rgb;
                        float3 flame=lerp(light,float3(1,.115,.007),.926);
                        float glint=saturate(edge*.9+rim*rim*.81);
                        float volume=smoothstep(.19,.62,value)*.34+glint*.487;
                        graphic=ink+light*volume*falloff+flame*glint*.048;
                        float2 cut=mul(float2x2(.978,.208,-.208,.978),p);
                        float thin=abs(cut.y);
                        float angle=atan2(p.y,p.x+.00001);
                        float splinter=sin(angle*13.0+sin(angle*25.0)*2.3+phase*.47);
                        float tooth=pow(saturate(splinter),18);
                        float beam=exp2(-thin*221-abs(p.x)*4.5);
                        float pinLight=exp2(-r*22)+exp2(-r*5)*.49;
                        float ring=exp2(-abs(length(cut*float2(1.37,.91))-.092-.31*phase)*61);
                        float rays=tooth*exp2(-r*7.2);
                        graphic+=flame*(.42*ring+.696*pinLight+.831*rays);
                        graphic+=light*(beam*1.81+pinLight*.56+.44*rays);
                    }
                    col=lerp(col,graphic,_Beat.a);
                }
                if (_CutFx.x>.001)
                {
                    float axis=uv.x+.33*uv.y;
                    float s=axis-.66-.87*_CutFx.y;
                    float wave=Field(uv*3+float2(0,t*.7));
                    float3 ink=_CutFx.z==2 ? float3(1,.79,.53) : _CutFx.z==3 ? float3(.97,.91,.72) : float3(.003,.008,.024);
                    float stripe=_CutFx.z==3 ? .64+.23*cos(axis*41+uv.y*uv.y*23) : .59+wave*.41;
                    float k=_CutFx.z==2 ? _CutFx.x*.48 : stripe*_CutFx.x*(1-smoothstep(.07,.65,abs(s+wave*.16)));
                    col=lerp(col,ink,k);
                }
                return half4(max(col,0.),1);
            }
            ENDHLSL
        }
    }
}
