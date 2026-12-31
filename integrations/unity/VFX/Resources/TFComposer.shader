Shader "TextureForge/VFX/Composer"
{
    SubShader
    {
        Tags { "Queue"="Transparent+32" "RenderType"="Transparent" "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "Crystal, ink and filaments"
            Tags { "LightMode"="SRPDefaultUnlit" }
            Cull Off
            ZWrite Off
            Blend One OneMinusSrcAlpha
            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            struct App { float4 pos : POSITION; float4 tint : COLOR; float4 uv : TEXCOORD0; };
            struct Out { float4 pos : SV_POSITION; half4 tint : COLOR; float4 uv : TEXCOORD0; };
            Out Vert(App v)
            {
                Out o;
                float3 w=TransformObjectToWorld(v.pos.xyz);
                // Only spark glyphs face the active camera. Everything else is real geometry.
                if (v.uv.w>1.5 && v.uv.w<2.5) w += (UNITY_MATRIX_V[0].xyz*v.uv.x + UNITY_MATRIX_V[1].xyz*v.uv.y)*v.uv.z;
                o.pos=TransformWorldToHClip(w);
                o.tint=v.tint;
                o.uv=v.uv;
                return o;
            }
            half4 Frag(Out i) : SV_Target
            {
                half3 col=i.tint.rgb;
                half a=i.tint.a;
                half cover=1;
                if(i.uv.w>17.5)
                {
                    float x=i.uv.x, h=i.uv.y, phase=i.uv.z;
                    float eddy=sin(12*h-3*phase+x*3.7)+.4*sin(19*h-5*phase-x*5);
                    float d=abs(x+eddy*(.05+.16*h));
                    float gas=.65-h*.62-d+.095*sin(x*8-4*phase+h*17)+.058*sin(x*17+2*phase-h*23);
                    float core=saturate(gas*2.8);
                    float foot=smoothstep(.01,.18,h);
                    float smoke=smoothstep(-.19,.06,gas)*(1-smoothstep(.63,1,h));
                    col=col*(.96+core*.5)+half3(.68,.53,.071)*core*core;
                    a*=smoke*foot*(.69+.24*core);
                    cover=.57;
                }
                else if(i.uv.w>9.5)
                {
                    float mode=round(i.uv.w)-10, t=i.uv.z;
                    float2 p=i.uv.xy;
                    float r=length(p);
                    float h=atan2(p.y,p.x+.00001);
                    float2 g=p+float2(.021*sin(p.y*18+1.54),.034*cos(p.x*11-p.y*8));
                    float rough=.53+.21*sin(g.x*19+g.y*15)+.15*cos(g.x*32-g.y*27)+.11*sin(g.y*53+g.x*16);
                    float lane=h*6+.56*sin(r*15+4*h)+.19*sin(48*r+8*h)+.071*sin(110*r);
                    float split=exp2(-20*abs(sin(lane))*max(.36,r));
                    float vein=exp2(-27*abs(sin(lane*1.41+4*r)));
                    float ring=exp2(-36*abs(r-.76+.054*rough));
                    float hot=saturate(1.37-1.42*t);
                    float core=exp2(-14*r*r);
                    float emission=split*(.27+.79*rough)+vein*.34+ring*.24;
                    float surf=rough*.13+.021;
                    a*=1-smoothstep(.72,.96,r-.09*rough);
                    cover=.91;
                    if (mode<1.5 || mode>6.5)
                    {
                        float pool=mode==1 ? core*(.52+1.82*hot) : .014;
                        col=half3(.012,.008,.015)+col*(pool+surf*.59+emission*(.46+1.24*hot));
                        col+=half3(.97,.51,.18)*hot*(pool*.26+emission*emission*.32);
                        a*=.68+.32*saturate(emission*4+pool);
                    }
                    else if (mode==4 || mode==5)
                    {
                        float ripple=pow(saturate(.51+.49*sin(49*r-21*t+2*rough)),6);
                        col=col*(.028+.094*rough+.34*ripple+.21*ring);
                        if(mode==5) col=col*(.4+sin(h*4+7*r+11*t)*.3);
                        cover=mode==5 ? .92 : .48;
                    }
                    else
                    {
                        col=col*(.02+.27*core+.13*rough+.83*ring+emission);
                        cover=mode==2 ? .72 : .17;
                    }
                }
                else if(i.uv.w>7.5)
                {
                    float2 p=i.uv.xy;
                    float r=length(p), t=i.uv.z;
                    float theta=atan2(p.y,p.x+.00001);
                    float wave=6*theta+26*r-9*t+sin(7*theta-13*r+8*t)*.81;
                    float edge=abs(r-.28-.046*sin(4*theta+12*t));
                    float bands=saturate(.6+.42*sin(wave)+.08*cos(4*wave+14*t));
                    float iris=exp2(-41*edge)+.24*exp2(-9*edge);
                    col=half3(.002,.003,.014)+col*(.026+.56*bands*bands+.25*iris);
                    col+=half3(.088,.91,1.0)*(.41*pow(bands,13)*r+iris);
                    col*=smoothstep(.096,.26,r);
                    a*=.93*(1-smoothstep(.57,1,r));
                }
                else if(i.uv.w>6.5)
                {
                    float x=i.uv.x, t=i.uv.y, k=i.uv.z;
                    float crest=saturate(1-abs(x*2-1));
                    half pearl=pow(saturate(1-abs(x*2-.42+.23*sin(21*t+k))),4);
                    col=lerp(col,half3(.012,.69,.97),.45+.4*sin(k+t*9));
                    col=col*(.13+1.29*pearl+.26*t)+.22*pearl;
                    a*=crest*sin(t*3.141593)*.94;
                    cover=.74;
                }
                else if(i.uv.w>5.5)
                {
                    float x=i.uv.x, t=i.uv.y, f=i.uv.z;
                    float groove=abs(sin(t*51-abs(x)*3.2+f*7));
                    float quill=exp2(-62*x*x);
                    float rim=smoothstep(.72,1,abs(x));
                    half3 base=lerp(half3(.44,.016,.012),col,smoothstep(.05,.69,t));
                    col=base*(.44+.44*groove+.42*rim+.58*t)+half3(1,.92,.79)*(.61*quill+t*t*.57);
                    a*=.83*smoothstep(0,.14,t)*(1-rim*.46);
                }
                else if(i.uv.w>4.5)
                {
                    float2 p=i.uv.xy;
                    float r=length(p), t=i.uv.z;
                    float2 q=p*5.7+float2(12.,17.);
                    float2 cell=floor(q), f=frac(q);
                    float nearest=3,second=3;
                    [unroll] for(int y=-1;y<=1;y++) [unroll] for(int x=-1;x<=1;x++)
                    {
                        float2 g=float2(x,y);
                        float2 h=float2(dot(cell+g,float2(13.71,73.41)),dot(cell+g,float2(82.31,29.03)));
                        float2 delta=g-f+.12+.76*frac(sin(h)*1156.42);
                        float d=dot(delta,delta);
                        second=min(second,max(nearest,d));
                        nearest=min(nearest,d);
                    }
                    float seam=exp2(-25*(second-nearest));
                    float lava=1-smoothstep(.09,.78,r+t*.62);
                    float hot=seam*(1-t)*1.62+lava*2.7;
                    col=half3(.025,.013,.024)+col*(.035+hot)+half3(.84,.59,.22)*lava*lava;
                    a*=.94*(1-smoothstep(.87,1.,r));
                }
                else if(i.uv.w>3.5)
                {
                    float x=i.uv.x, t=i.uv.y, k=i.uv.z;
                    float lane=x+.09*sin(t*24+k*5)+.055*sin(t*60+k);
                    half vein=pow(saturate(1-abs(sin(lane*13+t*3))),6);
                    half rim=pow(abs(x),4);
                    half glint=exp2(-26*(lane-.22)*(lane-.22));
                    col=col*(.065+.36*(1-x*x)+.66*rim+.37*vein)+half3(.09,.31,.33)*glint;
                    a*=smoothstep(0,.094,t)*.92;
                }
                else if(i.uv.w>2.5)
                {
                    float x=i.uv.x, t=i.uv.y, k=i.uv.z;
                    float d=x+.18*sin(16*t+4*k)+.1*sin(47*t+13*k)+.07*sin(87*t+x);
                    float fault=abs(sin(5*d+11*k+3*t));
                    half hot=exp2(-160*fault*fault)*(1-smoothstep(.19,.76,t));
                    half edge=pow(abs(x),5);
                    half3 basalt=half3(.025,.013,.028)+col*(.035+.16*abs(d)+.58*edge);
                    half3 enamel=lerp(col,half3(1,.85,.56),t*t)*(.44+.6*(1-abs(x))+.36*edge);
                    col=lerp(basalt,enamel,smoothstep(.15,.83,t+.058*sin(6*d)));
                    col+=i.tint.rgb*(hot*1.72+edge*.49+t*t*t*.74);
                }
                else if(i.uv.w>1.5)
                {
                    float d=dot(i.uv.xy,i.uv.xy);
                    float star=exp2(-80*d);
                    a*=saturate(1-d);
                    col=col*(exp2(-6*d)*.52+star)+star*.7;
                    cover=.18;
                }
                else if(i.uv.w>.5)
                {
                    half f=abs(i.uv.x);
                    half h=saturate(1-f);
                    half core=exp2(-35*f*f);
                    col=(.48*h*h+core)*col + .36*core*core;
                    cover=.45*h;
                    a*=h;
                }
                return half4(col*a,a*cover);
            }
            ENDHLSL
        }
    }
}
