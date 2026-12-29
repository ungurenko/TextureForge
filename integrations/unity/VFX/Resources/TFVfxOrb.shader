// The sphere is a boundary, not a billboard. Refract the view ray at that
// boundary and shade its passage through the material in local space.
// Background transmission uses the framebuffer blend, no opaque copy required.
Shader "TextureForge/VFX/Orb"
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
        _Speed("Flow speed", Float) = 1
        _Pulse("Frequency", Float) = .82
        _Turbulence("Curl", Float) = .42
        _Seed("Phase", Float) = 0
        _Detail("Quality", Float) = 3
        [HideInInspector] _DepthWrite("Depth", Float) = 1
    }
    SubShader
    {
        Tags { "Queue"="Transparent" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Refracted Heart"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Back
            ZWrite [_DepthWrite]
            ZTest LEqual
            Blend One OneMinusSrcAlpha

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex OrbVertex
            #pragma fragment OrbFragment
            #pragma multi_compile_instancing
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            TEXTURE2D(_Field);
            SAMPLER(sampler_Field);
            CBUFFER_START(UnityPerMaterial)
                float4 _Color, _Core, _Accent;
                float _Energy, _Opacity, _Clock, _Spin, _Speed, _Pulse, _Turbulence, _Seed, _Detail;
            CBUFFER_END

            struct Input
            {
                float3 positionOS : POSITION;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };
            struct Varyings
            {
                float4 clip : SV_POSITION;
                float3 p : TEXCOORD0;
                float3 view : TEXCOORD1;
                UNITY_VERTEX_OUTPUT_STEREO
            };

            Varyings OrbVertex(Input v)
            {
                Varyings o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
                float3 world = TransformObjectToWorld(v.positionOS);
                o.clip = TransformWorldToHClip(world);
                o.p = v.positionOS;
                o.view = TransformWorldToObjectDir(GetWorldSpaceViewDir(world),false);
                return o;
            }
            float2 Turn(float2 p, float2 cs)
            {
                return float2(p.x*cs.x - p.y*cs.y, p.x*cs.y + p.y*cs.x);
            }
            float2 Rotor(float a)
            {
                return float2(cos(a),sin(a));
            }

            // Intersect a rotating, elongated octahedron. Eight half spaces
            // give an exact front face, exit face and thickness without marching.
            float4 Prism(float3 origin, float3 direction, float beam)
            {
                float3 axes = float3(6.7, 2.95, 6.7);
                float enter = -8, leave = 8;
                float3 face = 0, opposite = 0;
                [unroll] for (int i=0; i<8; ++i)
                {
                    float3 plane = axes*float3((i&1)?1:-1,(i&2)?1:-1,(i&4)?1:-1);
                    float b = 1-dot(plane,origin);
                    float a = dot(plane,direction);
                    float d = b/((a < 0 ? -1 : 1)*max(abs(a),.0001));
                    if (a<0 && d>enter) { enter=d; face=plane; }
                    if (a>=0 && d<leave) { leave=d; opposite=plane; }
                }
                float cover = smoothstep(-beam,beam,leave-enter);
                float3 hinge = abs((origin+direction*enter)*axes);
                float bevel = min(hinge.x,min(hinge.y,hinge.z));
                float cut = dot(face,float3(.074,.21,.095));
                float lower = dot(opposite,float3(-.068,.15,-.062));
                // Keep the bevel thin at portrait distance. Specular cuts
                // become a single quiet accent at the combat camera.
                float ridge = 1-smoothstep(.002,.026+beam*3.2,bevel);
                float thickness = saturate(3.8*(leave-enter));
                return float4(cover, saturate(.46+.32*cut+.17*lower),ridge,thickness);
            }

            half4 OrbFragment(Varyings i) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);
                float3 n = normalize(i.p);
                float3 v = normalize(i.view);
                float incidence = saturate(dot(n,v));
                float3 d = refract(-v,n,.767);
                float depth = -dot(n,d);
                float3 mid = n+d*depth;
                float r2 = dot(mid,mid);
                float footprint = clamp(length(fwidth(mid)),.002,.25);
                float closeUp = 1-smoothstep(.04,.115,footprint);
                float phase = frac(_Seed*.000373057)*6.283185;
                float turn = radians(_Spin)*_Clock;
                float wave = .5+.5*sin(_Clock*_Pulse*6.283185);
                float2 cs = Rotor(phase+turn);
                float3 eye = mid;
                eye.xz = Turn(eye.xz,cs);
                d.xz = Turn(d.xz,cs);
                // The crystal is tilted in the current, so an orbit never
                // degenerates into a front-facing screen-space highlight.
                eye.xy = Turn(eye.xy,float2(.985,.17255));
                d.xy = Turn(d.xy,float2(.985,.17255));
                float4 stone = Prism(eye,d,footprint*1.35);
                float3 body = _Color.rgb;
                float3 ice = _Accent.rgb;
                float3 heart = _Core.rgb;
                float3 p = eye-d*depth;
                float3 back = eye+d*depth;
                float turbulence = saturate(_Turbulence*.5);
                float2 uv = float2(p.x+.53*p.z,p.y-.41*p.z);
                float2 drift = float2(.031,-.052)*_Clock*_Speed;
                float4 glaze = SAMPLE_TEXTURE2D(_Field,sampler_Field,uv*.383+.71+phase*.051);
                float4 split = SAMPLE_TEXTURE2D(_Field,sampler_Field,
                    (p.zy+p.x*float2(-.37,.64))*.55+.08*glaze.r+.14);
                float4 deep = SAMPLE_TEXTURE2D(_Field,sampler_Field,
                    (back.xy+back.z*float2(.35,-.84))*.43);
                float2 warp = float2(glaze.r,deep.r)-.5;
                float pin = saturate(1.0-1.6*footprint);
                float frost = max(glaze.g*glaze.g, split.g*split.g*.84);
                float gate = smoothstep(.29,.74,deep.r*.67+split.b*.33);
                float vein = frost*(.14+.86*gate)*closeUp;

                // Quadrature on a refracted chord. Tilted folds of vapour
                // circulate at two speeds with a dark channel between them.
                float fog=0, light=0, stars=0;
                int count = _Detail<.5 ? 2 : (_Detail<1.5 ? 3 : (_Detail<2.5 ? 5 : (_Detail<3.5 ? 8 : 12)));
                float stepSize = 2*depth/count;
                float3 at = back-.5*stepSize*d;
                [loop] for (int k=0; k<count; k++)
                {
                    float dist = dot(at,at);
                    float2 field = at.xy+at.z*float2(.48,-.41);
                    float4 noise = SAMPLE_TEXTURE2D_LOD(_Field,sampler_Field,
                        .25*field + drift + .58 + warp*(.03+.16*turbulence),0);
                    float fold = at.y+.22*at.z-.27*at.x+
                        (.34+.64*turbulence)*(noise.r-.5)+.095*sin(4*at.z+turn*1.7);
                    float plume = exp2(-58*fold*fold);
                    float vapour = saturate(noise.r*.9+.2*noise.b-.24);
                    float envelope = saturate(1-dist);
                    fog += stepSize * (.16+plume)*vapour*envelope;
                    light += stepSize * exp2(-139*abs(fold-.043)*abs(fold-.043)) *
                        (.22+.78*noise.b) * (1-.7*dist);
                    stars += stepSize * pow(saturate(noise.a),6)*envelope;
                    at -= stepSize*d;
                }

                float rim = pow(1-incidence,2.4);
                float3 reflected = reflect(-v,n);
                float key = saturate(dot(reflected,normalize(float3(-.57,.74,.38))));
                float skydome = saturate(.5+.5*reflected.y);
                float bevel = exp2(-92*(incidence-.27)*(incidence-.27));
                float arc = .5+.5*sin(7*reflected.y+split.r*2.7+turn);
                float focus = exp2(-9.8*r2);
                float glint = exp2(-88*r2);
                float3 radiance = body*(.18+.5*glaze.b+.18*skydome) * (.7-.3*gate);
                radiance += body*(.16+1.6*fog+(.08+.27*closeUp)*(1-.44*depth)*deep.g+.21*deep.b);
                radiance += ice*(light*1.14+fog*.49+(.31+.19*wave)*focus);
                radiance += ice*(.22+1.6*arc)*bevel*(.36+.59*split.b);
                radiance += lerp(ice,heart,glaze.b)*vein*(.93+.37*wave);
                radiance += heart*(.08*focus+.35*glint+.58*stars*pin);
                // Broken internal reflections. The coloured back cut stays
                // visible through the front face with a crisp spectral edge.
                float brilliance = stone.y*stone.y;
                float translucent = .32+.20*split.b;
                float3 facet = lerp(body*.37,ice*(.76+.2*wave),brilliance);
                facet += heart*(.06+.21*brilliance+.4*pow(brilliance,3));
                facet = lerp(facet,radiance,translucent*(1-stone.w*.67));
                facet += heart*(stone.z*(.5+.43*wave)+.51*pow(stone.w,9));
                radiance = lerp(radiance,facet,stone.x*(.48+.48*closeUp));
                // Sun dogs originate on the refracted chord. Their axis
                // tilts with the ice, without a view-locked particle quad.
                float halo = exp2(-9.0*r2);
                float3 crown = eye;
                crown.y *= .83;
                float2 st = Turn(crown.xy,Rotor(-.23*turn));
                float spokes = exp2(-1350*st.y*st.y)
                    +exp2(-1850*pow(abs(dot(st,float2(.866025,.5))),2))
                    +exp2(-1850*pow(abs(dot(st,float2(-.866025,.5))),2));
                radiance += (.18+.36*wave)*ice*spokes*halo*pin*(1-.79*stone.x);
                radiance += .26*heart*stars*pin*closeUp;
                radiance += ice*.22*exp2(-125*(r2-.215)*(r2-.215))*gate;
                radiance += .16*body*saturate(split.b-deep.b)*closeUp;
                radiance += lerp(ice,heart,.64)*((.54+.56*skydome)*rim+.8*pow(key,32)+2.12*pow(key,156));
                radiance += heart*pow(saturate(dot(reflected,normalize(float3(.71,-.56,.43)))),55)*.76;
                float alpha = saturate(_Opacity*(.69+.14*glaze.r+.23*rim+.20*focus+.17*stone.x));
                clip(alpha-.0001);
                float3 rgb = radiance * max(0,_Energy)*(.86+.14*wave);
                #if defined(UNITY_COLORSPACE_GAMMA)
                rgb = LinearToSRGB(max(0,rgb));
                #endif
                return half4(rgb*alpha,alpha);
            }
            ENDHLSL
        }
    }
}
