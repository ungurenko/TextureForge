#include <metal_stdlib>
using namespace metal;

// All distances are expressed in the current camera's reference diameters.
// The PNG bound at slot 0 is an unpacked four-field data texture, never sRGB.
struct Params {
    float4 viewport, color, core, accent, frame, motion, scene, seed;
    float4 eye, right, up, forward, center, origin, options, layers;
};
struct Seed { float4 point, motion; };
using Field = texture2d<float>;
constexpr sampler wrap(coord::normalized, address::repeat, filter::linear);
constant float pi = 3.14159265359;
constant float tau = 6.28318530718;

float2 turn(float2 p, float a) {
    float s = sin(a), c = cos(a);
    return float2(c*p.x-s*p.y, s*p.x+c*p.y);
}
float sq(float x) { return x*x; }
float silky(float d, float width) { return exp2(-sq(d / max(width, 0.00001))); }
float3 hdr(float3 v) { return 1.0 - exp2(-1.55 * max(v, 0.0)); }
float3 brighten(float3 bg, float3 rgb) { return bg + (1.0-bg) * hdr(rgb); }
float3 local(float3 v, constant Params &u) {
    return float3(dot(v,u.right.xyz), dot(v,u.up.xyz), -dot(v,u.forward.xyz));
}
float3 object(float3 v, constant Params &u) {
    v.xz = turn(v.xz, u.viewport.z * u.motion.x);
    return v;
}
float3 environment(float3 dir, constant Params &u, float energy) {
    if (u.options.y < 0) return float3(0); // isolated composer layer, screen blended
    float3 dark = float3(0.032,0.052,0.076);
    float3 pale = float3(0.87,0.888,0.907);
    float3 bg = mix(dark,pale,u.options.x);
    float horizon = exp2(-3.8 * abs(dir.y));
    bg += (0.03 - 0.012 * u.options.x) * horizon;
    if (dir.y >= -0.0001 || u.eye.y <= u.origin.w) return bg;
    float d = (u.origin.w - u.eye.y) / dir.y;
    float3 point = u.eye.xyz + d*dir;
    float2 g = point.xz * 4.0;
    float2 w = max(fwidth(g), float2(0.0001));
    float2 lines = abs(fract(g + 0.5) - 0.5) / w;
    float grid = 1.0 - smoothstep(0.12,1.08,min(lines.x,lines.y));
    float mask = smoothstep(0.02,0.34,-dir.y) * exp2(-0.027 * dot(point.xz,point.xz));
    bg += (1.0-2.0*u.options.x) * mask * (0.018 + 0.056*grid) * u.options.y;
    float span = u.scene.w;
    float3 delta = point-u.center.xyz;
    float falloff = exp2(-3.8 * dot(delta,delta) / max(0.00001,span*span));
    float pool = falloff * 0.38 + 0.32*exp2(-7.0*dot(delta.xz,delta.xz)) * falloff;
    bg = mix(bg, u.color.rgb, saturate(energy * pool * 0.41));
    return bg;
}

// The central octahedron and the refracted chord use the Unity kit's orbital
// coordinates. Decode sRGB parameters before evaluating emissive radiance.
float3 toLinear(float3 c) {
    return select(pow((c+0.055)/1.055,float3(2.4)),c/12.92,c<=0.04045);
}
float3 toScreen(float3 c) {
    return select(1.055*pow(max(c,0.0),float3(1.0/2.4))-0.055,c*12.92,c<=0.0031308);
}
float4 prism(float3 origin, float3 direction, float beam) {
    float3 axes = float3(6.7,2.95,6.7);
    float enter = -8.0, leave = 8.0;
    float3 face = 0, opposite = 0;
    for (int i=0; i<8; ++i) {
        float3 plane = axes*float3((i&1)?1:-1,(i&2)?1:-1,(i&4)?1:-1);
        float b = 1.0-dot(plane,origin);
        float a = dot(plane,direction);
        float d = b/((a<0 ? -1.0 : 1.0)*max(abs(a),0.0001));
        if (a<0 && d>enter) { enter=d; face=plane; }
        if (a>=0 && d<leave) { leave=d; opposite=plane; }
    }
    float cover = smoothstep(-beam,beam,leave-enter);
    float3 hinge = abs((origin+direction*enter)*axes);
    float bevel = min(hinge.x,min(hinge.y,hinge.z));
    float cut = dot(face,float3(0.074,0.21,0.095));
    float lower = dot(opposite,float3(-0.068,0.15,-0.062));
    float ridge = 1.0-smoothstep(0.002,0.026+beam*3.2,bevel);
    float thickness = saturate(3.8*(leave-enter));
    return float4(cover,saturate(0.46+0.32*cut+0.17*lower),ridge,thickness);
}
float3 ice(float3 point, float3 ray, float3 bg, Field field, constant Params &u, float power, float aa) {
    float t = u.viewport.z;
    float3 body = toLinear(u.color.rgb), ice = toLinear(u.accent.rgb), heart = toLinear(u.core.rgb);
    float r = length(point)*2.0;
    float3 haze = u.color.rgb*0.17*silky(r-0.60,0.77) + u.accent.rgb*0.14*silky(r-0.98,0.10);
    bg = brighten(bg,haze*power);
    if (r>1.0+aa*3.0) return bg;
    float front = sqrt(max(0.0,1.0-r*r));
    float3 n = normalize(point*2.0 - ray*front);
    float incidence = saturate(-dot(n,ray));
    float3 d = refract(ray,n,0.767);
    float depth = -dot(n,d);
    float3 mid = n+d*depth;
    float r2 = dot(mid,mid);
    float footprint = clamp(length(fwidth(mid)),0.002,0.25);
    float closeUp = 1.0-smoothstep(0.04,0.115,footprint);
    float phase = fract(u.seed.x*65521.0*0.000373057)*tau;
    float angle = u.motion.x*t;
    float wave = 0.5+0.5*sin(t*u.accent.w*tau);
    float3 eye = mid;
    eye.xz = turn(eye.xz,phase+angle);
    d.xz = turn(d.xz,phase+angle);
    eye.xy = turn(eye.xy,0.17341);
    d.xy = turn(d.xy,0.17341);
    float4 stone = prism(eye,d,footprint*1.35);
    float3 p = eye-d*depth;
    float3 back = eye+d*depth;
    float turbulence = saturate(u.motion.w*0.5);
    float2 uv = float2(p.x+0.53*p.z,p.y-0.41*p.z);
    float2 drift = float2(0.031,-0.052)*t*u.motion.y;
    float4 glaze = field.sample(wrap,uv*0.383+0.71+phase*0.051);
    float4 split = field.sample(wrap,(p.zy+p.x*float2(-0.37,0.64))*0.55+0.08*glaze.r+0.14);
    float4 deep = field.sample(wrap,(back.xy+back.z*float2(0.35,-0.84))*0.43);
    float2 warp = float2(glaze.r,deep.r)-0.5;
    float pin = saturate(1.0-1.6*footprint);
    float frost = max(sq(glaze.g),sq(split.g)*0.84);
    float gate = smoothstep(0.29,0.74,deep.r*0.67+split.b*0.33);
    float vein = frost*(0.14+0.86*gate)*closeUp;

    float fog=0, light=0, stars=0;
    int count = u.seed.y<0.5 ? 2 : (u.seed.y<1.5 ? 3 : (u.seed.y<2.5 ? 5 : (u.seed.y<3.5 ? 8 : 12)));
    float stepSize = 2.0*depth/float(count);
    float3 at = back-0.5*stepSize*d;
    for (int k=0; k<count; k++) {
        float dist = dot(at,at);
        float2 flow = at.xy+at.z*float2(0.48,-0.41);
        float4 noise = field.sample(wrap,0.25*flow+drift+0.58+warp*(0.03+0.16*turbulence));
        float fold = at.y+0.22*at.z-0.27*at.x+
            (0.34+0.64*turbulence)*(noise.r-0.5)+0.095*sin(4*at.z+angle*1.7);
        float plume = exp2(-58*fold*fold);
        float vapour = saturate(noise.r*0.9+0.2*noise.b-0.24);
        float envelope = saturate(1-dist);
        fog += stepSize*(0.16+plume)*vapour*envelope;
        light += stepSize*exp2(-139*sq(fold-0.043))*(0.22+0.78*noise.b)*(1-0.7*dist);
        stars += stepSize*pow(saturate(noise.a),6.0)*envelope;
        at -= stepSize*d;
    }
    float rim = pow(1.0-incidence,2.4);
    float3 reflected = reflect(ray,n);
    float key = saturate(dot(reflected,normalize(float3(-0.57,0.74,0.38))));
    float sky = saturate(0.5+0.5*reflected.y);
    float bevel = exp2(-92*sq(incidence-0.27));
    float arc = 0.5+0.5*sin(7*reflected.y+split.r*2.7+angle);
    float focus = exp2(-9.8*r2);
    float glint = exp2(-88*r2);
    float3 radiance = body*(0.18+0.5*glaze.b+0.18*sky)*(0.7-0.3*gate);
    radiance += body*(0.16+1.6*fog+(0.08+0.27*closeUp)*(1.0-0.44*depth)*deep.g+0.21*deep.b);
    radiance += ice*(light*1.14+fog*0.49+(0.31+0.19*wave)*focus);
    radiance += ice*(0.22+1.6*arc)*bevel*(0.36+0.59*split.b);
    radiance += mix(ice,heart,glaze.b)*vein*(0.93+0.37*wave);
    radiance += heart*(0.08*focus+0.35*glint+0.58*stars*pin);
    float brilliance = sq(stone.y);
    float translucent = 0.32+0.20*split.b;
    float3 facet = mix(body*0.37,ice*(0.76+0.2*wave),brilliance);
    facet += heart*(0.06+0.21*brilliance+0.4*pow(brilliance,3.0));
    facet = mix(facet,radiance,translucent*(1-stone.w*0.67));
    facet += heart*(stone.z*(0.5+0.43*wave)+0.51*pow(stone.w,9.0));
    radiance = mix(radiance,facet,stone.x*(0.48+0.48*closeUp));
    float3 crown = eye;
    crown.y *= 0.83;
    float2 st = turn(crown.xy,-0.23*angle);
    float spokes = exp2(-1350*st.y*st.y)
        +exp2(-1850*sq(dot(st,float2(0.866025,0.5))))
        +exp2(-1850*sq(dot(st,float2(-0.866025,0.5))));
    radiance += (0.18+0.36*wave)*ice*spokes*exp2(-9*r2)*pin*(1-0.79*stone.x);
    radiance += 0.26*heart*stars*pin*closeUp;
    radiance += ice*0.22*exp2(-125*sq(r2-0.215))*gate;
    radiance += 0.16*body*saturate(split.b-deep.b)*closeUp;
    radiance += mix(ice,heart,0.64)*((0.54+0.56*sky)*rim+0.8*pow(key,32.0)+2.12*pow(key,156.0));
    radiance += heart*pow(saturate(dot(reflected,normalize(float3(0.71,-0.56,0.43)))),55.0)*0.76;
    float alpha = saturate(u.color.w*(0.69+0.14*glaze.r+0.23*rim+0.20*focus+0.17*stone.x));
    alpha *= (1.0-smoothstep(1.0-aa,1.0+aa,r))*min(1.0,u.frame.y*2.0);
    float3 rgb = radiance * u.frame.y*u.core.w * (0.86+0.14*wave);
    return toScreen(mix(toLinear(bg),rgb,alpha));
}

// The light passes below use a linear target. The drawable performs the
// final sRGB transfer, just as a Unity project using linear lighting does.
float3 tint(constant Params &u, float3 paint) {
    return toLinear(u.color.rgb)*paint.x + toLinear(u.core.rgb)*paint.y + toLinear(u.accent.rgb)*paint.z;
}
float4 emitGlow(float3 light, float alpha, float cover, constant Params &u) {
    float fade = u.color.w*min(1.0,2.0*u.frame.y);
    float a = saturate(alpha*fade);
    float pulse = 0.944+0.056*cos(u.viewport.z*u.accent.w*tau);
    return float4(light*(u.frame.y*u.core.w*pulse*a),a*cover);
}
float3 composite(float3 bg, float4 layer) { return layer.rgb+bg*(1.0-layer.a); }
float3 spiral(float3 p, float3 ray, float3 bg, Field field, constant Params &u, bool portal) {
    float3 n = portal ? float3(0,0,1) : float3(0,1,0);
    float dr = dot(n,ray);
    if (abs(dr)<0.00001) return bg;
    float3 hit = p - ray*(dot(p,n)/dr);
    float2 q = portal ? hit.xy/0.53 : hit.xz/0.62;
    float r = length(q);
    if (r>1.0) return bg;
    float time = u.viewport.z*u.motion.y;
    float theta = -u.motion.x*u.viewport.z+(1.0-r)*(3.4+u.motion.w);
    float2 uv = turn(q,theta)*0.44+0.5;
    float4 cloud = field.sample(wrap,uv+0.031*time);
    float4 lane = field.sample(wrap,uv*1.51+cloud.rb*0.103-0.056*time);
    float mask = sin(27*r-4.7*time+6*cloud.r+2.7*lane.r);
    float bands = smoothstep(0.15,0.98,mask);
    float rim = exp2(-161*sq(r-0.86));
    float depth = smoothstep(0.04,0.81,r);
    float haze = (0.24+0.38*bands+0.33*lane.g)*cloud.r*depth;
    float3 tone = portal ? float3(0.77,0.05,0.32) : float3(0.72,0.06,0.37);
    float3 rgb = tint(u,tone)*haze + 0.47*toLinear(u.accent.rgb)*rim*(0.24+0.75*cloud.b);
    rgb += toLinear(u.core.rgb)*(lane.a*0.46+0.25*cloud.g*bands)*depth;
    float a = (1.0-smoothstep(0.84,1.0,r))*(portal ? 1.0 : 0.94);
    return composite(bg,emitGlow(rgb,a,portal ? 0.92 : 0.74,u));
}
float cells(float2 p) {
    float2 extent = float2(1,1.73205);
    float2 a = p-extent*round(p/extent);
    float2 b = p-extent*(round(p/extent-0.5)+0.5);
    float2 q = abs(dot(a,a)<dot(b,b) ? a : b);
    float d = 0.5-max(q.x,dot(q,float2(0.5,0.866025)));
    return 1.0-smoothstep(0.007,0.01+max(0.012,0.81*fwidth(d)),d);
}
float3 shield(float3 p, float3 ray, float3 bg, Field field, constant Params &u, float aa) {
    float r = length(p)*2.0;
    if (r>1.0+aa*2.0) return bg;
    float z = sqrt(max(0.0,1.0-r*r));
    float3 n = object(normalize(p*2.0-ray*z),u);
    float rim = pow(1.0-z,2.1);
    float3 w = pow(abs(n),float3(6));
    w /= max(0.001,w.x+w.y+w.z);
    float3 q = n*4.0;
    float lattice = dot(w,float3(cells(q.yz),cells(q.xz),cells(q.xy)));
    float time = u.viewport.z*u.motion.y;
    float sweep = exp2(-174*sq(n.y*0.49+0.5-fract(time*0.29)));
    float4 cloud = field.sample(wrap,n.xy*0.43+n.z*0.16+0.04*time);
    float3 rgb = toLinear(u.color.rgb)*(0.49+0.43*cloud.r)+toLinear(u.accent.rgb)*(0.73*lattice+0.78*rim);
    rgb += toLinear(u.core.rgb)*(0.42*lattice*sweep+0.51*rim*rim);
    float a = (1.0-smoothstep(1.0-aa,1.0+aa,r))*(0.15+0.35*lattice+0.69*rim+0.12*sweep);
    return composite(bg,emitGlow(rgb,a,0.58,u));
}
float3 flash(float3 p, float3 bg, constant Params &u, float2 size, float angle, float opacity) {
    float2 uv = turn(local(p,u).xy,-angle)*2.0/size;
    float r2 = dot(uv,uv);
    float edge = saturate(1.0-r2);
    float flare = exp2(-28*r2);
    float glow = exp2(-5.3*r2)*edge+0.35*exp2(-8*r2);
    float rays = exp2(-7.3*abs(uv.x)-58*abs(uv.y))+exp2(-5.8*abs(uv.y)-62*abs(uv.x));
    rays += exp2(-152*sq(uv.y)-3.6*abs(uv.x))*edge;
    float light = 0.25*glow+1.53*flare+rays;
    return composite(bg,emitGlow(tint(u,float3(0.17,0.64,0.36))*light,opacity*edge,0.16*flare,u));
}

vertex float4 vfxFullScreen(uint index [[vertex_id]]) {
    return float4(index==1 ? 3.0 : -1.0,index==2 ? 3.0 : -1.0,0.0,1.0);
}
fragment float4 vfxScene(float4 coord [[position]],constant Params &u [[buffer(0)]],Field field [[texture(0)]]) {
    float2 uv = (coord.xy-0.5*u.viewport.xy)*float2(1,-1)/u.viewport.y;
    float3 ray = normalize(u.forward.xyz*u.eye.w + u.right.xyz*uv.x + u.up.xyz*uv.y);
    float power = u.color.w*u.frame.y*u.core.w;
    float3 bg = toLinear(environment(ray,u,u.layers.x*power));
    if (power<0.0001 || u.frame.x<0.0001) return float4(bg,1);
    float3 eye = u.eye.xyz-u.center.xyz;
    float radius = u.center.w;
    float3 p = (eye-ray*dot(ray,eye))/radius;
    float aa = max(0.0005,length(eye)/(u.eye.w*u.viewport.y*radius));
    int kind = int(u.viewport.w);
    float shell = 1.0-smoothstep(0.08,0.73,u.frame.w);
    if (u.layers.x>0.0) {
        if (kind==0 && shell>0.001) {
            float3 crystal = ice(p/shell,ray,toScreen(bg),field,u,power,aa/shell);
            bg = mix(bg,toLinear(crystal),shell);
        } else if (kind==4 || kind==8) {
            bg = spiral(p,ray,bg,field,u,kind==8);
        } else if (kind==7 && shell>0.001) {
            bg = mix(bg,shield(p/shell,ray,bg,field,u,aa/shell),shell);
        } else if (kind==1 || kind==2 || kind==3 || kind==9) {
            float width = kind==1 ? 1.73 : (kind==2 ? 1.44 : (kind==3 ? 1.30 : 1.37));
            float r2 = dot(p,p)*4.0/sq(width);
            float glow = exp2(-4.38*r2)*sq(saturate(1.0-r2));
            bg = composite(bg,emitGlow(tint(u,float3(0.77,0.0,0.23)),glow*(kind==1 ? 0.46 : 0.31),0.12,u));
            if (kind==3) {
                float3 source = float3(-0.13*cos(u.motion.x*u.viewport.z),0.59,-0.13*sin(u.motion.x*u.viewport.z));
                bg = flash(p+source,bg,u,float2(0.72,0.31),0.01,0.55);
                bg = flash(p-source,bg,u,float2(0.21,0.31),0.18,0.8);
            }
            if (kind==9) bg = flash(p,bg,u,float2(1.64,0.76),-0.19,0.76);
        }
    }
    if (u.options.w>0 && u.frame.w>0) {
        bg = flash(p,bg,u,float2(2.48,1.38),0.12,sin(pi*u.frame.w)*(1.0-u.frame.w)*0.6);
    }
    return float4(bg,1.0);
}

float4 project(float3 pos, constant Params &u) {
    float3 v = local(pos+u.center.xyz-u.eye.xyz,u);
    return float4(v.x*u.eye.w*2.0*u.viewport.y/u.viewport.x, v.y*u.eye.w*2.0,0.0,-v.z);
}
float3 radial(float a) { return float3(cos(a),0,sin(a)); }
struct Chip {
    float4 position [[position]];
    float3 normal;
    float3 view;
    float4 bary;
    float3 paint;
    float3 pos;
};
constant ushort3 faces[16] = {
    {0,1,2},{0,2,3},{0,3,4},{0,4,1},
    {1,5,2},{6,2,5},{2,6,3},{7,3,6},
    {3,7,4},{8,4,7},{4,8,1},{5,1,8},
    {9,6,5},{9,7,6},{9,8,7},{9,5,8}
};
constant float heights[10] = {1,0.59,0.71,0.64,0.56,0.28,0.33,0.16,0.29,0};
vertex Chip vfxShard(uint index [[vertex_id]], uint instance [[instance_id]],
                     constant Params &u [[buffer(0)]], const device Seed *seeds [[buffer(1)]]) {
    Seed s = seeds[instance];
    float clock = u.viewport.z, age = clock*u.motion.y;
    float rate = s.motion.x, tilt = s.motion.y;
    float seed = s.point.x, r = s.point.y, h = s.point.z, size = s.point.w;
    float scatter = u.frame.w;
    float scale = u.center.w;
    bool frost = u.viewport.w==2;
    float phi = seed*tau + clock*u.motion.x*(frost ? 0.18 : 0.89+0.11*rate);
    float3 radialDir = radial(phi);
    float3 side = float3(-radialDir.z,0,radialDir.x);
    float3 up = float3(0,1,0);
    float drift = sin(age*1.68*rate+seed*9.2);
    float3 pos, axis;
    float span;
    if (frost) {
        float edge = fract(r*1.83 + tilt*0.62);
        axis = normalize(up+radialDir*(0.09+edge*0.94)+side*(0.2*tilt));
        span = scale*(0.54+0.47*size)*(1.0-0.58*edge);
        pos = scale*(radialDir*(edge*0.24*u.motion.z)-up*0.32)+axis*(0.42*span);
    } else {
        float elevation = 0.64*h + 0.09*drift*u.motion.w;
        float radius = 0.572 + 0.158*r*u.motion.z + 0.038*tilt;
        pos = scale*radius*(radialDir*cos(elevation)+up*sin(elevation));
        axis = normalize(up*(0.65+0.52*h)+radialDir*(0.15+tilt*0.79)+side*(0.44*drift-0.31));
        span = scale*size*(0.136+tilt*0.042);
    }
    float3 exit = normalize(radialDir+up*(0.29+h*0.82));
    pos += u.scene.x*scatter*u.motion.z*(exit*(0.27+r)-up*(0.31*scatter));
    axis = normalize(axis + side*(scatter*rate)+radialDir*(tilt*scatter));
    float3 east = normalize(cross(axis,side)), north = cross(axis,east);
    float radius = span*((frost ? 0.105 : 0.151)+0.048*r);
    float roll = seed*5+age*(frost ? 0.08 : 0.93*rate)+scatter*4;
    east = (east*cos(roll)+north*sin(roll))*radius;
    north = cross(axis,east);
    axis *= span;
    float3 v[10];
    v[0] = pos+axis*0.53+east*(0.58*tilt)+north*0.27;
    v[1] = pos+east*0.78+axis*(0.12+tilt*0.12);
    v[2] = pos+north*0.82+axis*(0.24+tilt*0.11);
    v[3] = pos-east*0.86+axis*0.17;
    v[4] = pos-north*0.91+axis*0.09+east*0.19;
    v[5] = pos+east-axis*0.19;
    v[6] = pos+north*0.92-axis*(0.14+tilt*0.11);
    v[7] = pos-east*0.77-axis*0.31+north*0.15;
    v[8] = pos-north-axis*(0.18-tilt*0.14);
    v[9] = pos-axis*0.47-east*(0.37+tilt*0.34);
    uint f = index/3, vi = index%3;
    ushort3 ids = faces[f];
    Chip o;
    o.pos = v[ids[vi]];
    o.position = project(o.pos,u);
    o.view = u.eye.xyz-u.center.xyz-o.pos;
    o.normal = normalize(cross(v[ids.y]-v[ids.x],v[ids.z]-v[ids.x]));
    o.bary = float4(vi==0 || (f>=4 && f<12) ? 1 : 0, vi==1 ? 1 : 0,vi==2 ? 1 : 0,heights[ids[vi]]);
    o.paint = f==0 || f==2 ? float3(0.48,0.11,0.41) :
              f==4 || f==5 || f==8 || f==9 || f==13 || f==15 ? float3(0.88,0.013,0.14) : float3(0.74,0.018,0.28);
    return o;
}

fragment float4 vfxFacet(Chip i [[stage_in]],constant Params &u [[buffer(0)]], Field field [[texture(0)]]) {
    float3 n = normalize(i.normal);
    float3 view = normalize(i.view);
    if (dot(n,view)<0.0) discard_fragment();
    float3 reflection = reflect(-view,n);
    float sky = saturate(0.48+0.52*dot(n,float3(-0.44,0.78,-0.44)));
    float rim = pow(1.0-saturate(dot(view,n)),3.0);
    float spec = pow(saturate(dot(reflection,float3(-0.52,0.78,-0.34))),15.0);
    float3 pixel = max(fwidth(i.bary.xyz),0.00001);
    float3 edge = 1.0-smoothstep(float3(0.001),0.005+0.62*pixel,i.bary.xyz);
    float seam = max(max(edge.x,edge.y),edge.z);
    float h = i.bary.w;
    float4 glacial = field.sample(wrap,float2(0.63*h,0.13*i.bary.z)+n.xy*0.5);
    float depth = 0.34+0.53*h+0.29*glacial.b;
    float tilt = 0.24+0.76*abs(n.y);
    float caustic = exp2(-109*sq(h-0.24+0.11*glacial.r+0.09*reflection.y));
    float3 accent = toLinear(u.accent.rgb), core = toLinear(u.core.rgb);
    float3 color = toLinear(u.color.rgb)*i.paint.x+core*i.paint.y+accent*i.paint.z;
    float3 rgb = color*(0.16+1.26*sky*sky)*depth;
    rgb += accent*(0.24*rim+0.26*h*sky+0.13*sq(glacial.g)+0.17*caustic);
    rgb += core*(0.97*spec+(0.13+0.61*tilt)*seam+0.025*glacial.r);
    float opacity = saturate(u.color.w*1.14*(1.0-0.51*u.frame.w))*min(1.0,2.0*u.frame.y);
    if ((u.viewport.w==0 || u.viewport.w==7) && u.layers.x>0 && dot(i.pos,view)<0.0) {
        float distance = length(i.pos-view*dot(view,i.pos));
        float body = 1.0-smoothstep(0.08,0.73,u.frame.w);
        if (distance<0.5*u.center.w*body) opacity *= 0.26;
    }
    return float4(rgb*u.core.w*u.frame.y*opacity,opacity);
}

struct Fragment {
    float4 position [[position]];
    float2 uv;
    float4 params;
};
// Camera-facing smoke cards and individual flame tongues have distinct
// positions in world space. Their flow reads the same seamless field as URP.
struct Atmosphere {
    float4 position [[position]];
    float2 uv;
    float3 params;
};
vertex Atmosphere vfxAtmosphere(uint idx [[vertex_id]],uint instance [[instance_id]],
                                constant Params &u [[buffer(0)]],constant uint &brush [[buffer(1)]]) {
    const float2 quad[6] = { {-1,-1},{1,-1},{-1,1},{-1,1},{1,-1},{1,1} };
    float spin = u.viewport.z*u.motion.x, flow = u.viewport.z*u.motion.y;
    float i = float(instance), seed = u.seed.x;
    float3 pos;
    float2 size;
    float rot, opacity, phase;
    if (brush==1) {
        float a = i*2.4+spin;
        float sway = sin(flow*3.65+a)*u.motion.w;
        pos = instance==0 ? float3(0) : 0.26*u.motion.z*radial(a);
        float h = instance==0 ? 1.63 : 1.08+0.24*cos(a+flow*2.6);
        float w = instance==0 ? 1.09 : 0.51+0.1*sin(a+flow);
        pos.y = -0.48+0.5*h;
        size = float2(w,h);
        rot = 0.13*sway;
        phase = seed+i*0.38197;
        opacity = 0.89;
    } else if (brush==5) {
        phase = fract(seed+i*0.618034);
        float f = fract(phase+flow*0.33);
        float a = spin+i*2.38+0.9*f;
        pos = radial(a)*(0.13+0.19*f)*u.motion.z;
        pos.y = -0.29+1.19*f;
        pos.x += u.motion.w*sq(f)*0.36;
        size = (0.62+0.69*f)*float2(1,1.18);
        opacity = sin(pi*f)*(0.49+0.5*u.scene.z);
        rot = 0.41*cos(a)+0.27*f;
    } else {
        const float3 shape[10] = {
            {0.55,-0.13,0.56}, {0.23,0.48,0.86}, {0.24,-0.22,0.69}, {0.21,0,0.42},
            {0.48,0.08,0.59}, {0,0,0}, {0.38,0.05,0.49}, {0.42,-0.23,0.27},
            {0.43,-0.08,0.55}, {0.33,0.07,0.63}
        };
        float3 v = shape[int(u.viewport.w)];
        phase = i*0.618034+seed;
        float angle = phase*tau+spin*0.67;
        float drift = sin(angle+flow*1.31);
        pos = radial(angle)*(v.x+drift*0.038)+float3(0,v.y+0.19*drift,0);
        size = (v.z+0.34*fract(phase*3.41))*float2(1,0.72);
        rot = drift*0.29;
        opacity = u.scene.z*(0.64+0.18*drift)*(1.0-0.52*u.frame.w);
    }
    float2 offset = turn(quad[idx]*size*0.5,rot);
    Atmosphere o;
    o.position = project((pos+u.right.xyz*offset.x+u.up.xyz*offset.y)*u.center.w,u);
    o.uv = quad[idx];
    o.params = float3(phase,opacity,float(brush));
    return o;
}

fragment float4 vfxVapour(Atmosphere i [[stage_in]],constant Params &u [[buffer(0)]],Field field [[texture(0)]]) {
    float2 p = i.uv;
    float t = u.viewport.z*u.motion.y;
    float phase = i.params.x, opacity = i.params.y;
    int brush = int(round(i.params.z));
    if (brush==1) {
        float y = p.y*0.5+0.5;
        float2 uv = float2(0.23*p.x+phase,0.39*p.y-t*0.47);
        float4 cloud = field.sample(wrap,uv);
        float curl = (cloud.r-0.5)*(0.28+0.66*u.motion.w);
        float4 tongues = field.sample(wrap,uv*float2(1.84,1.12)+float2(curl,-0.32*t));
        float width = 0.11+0.66*(1.0-y);
        float shape = abs(p.x+curl*y+0.14*sin(7*y+3*t+phase)*y)/width;
        float fuel = 1.0-shape-y*0.68+0.52*(tongues.r-0.5)+0.38*cloud.g;
        float mask = smoothstep(-0.05,0.29,fuel)*smoothstep(0.0,0.23,y)*(1.0-smoothstep(0.57,1.0,y));
        mask *= 1.0-smoothstep(0.72,1.0,abs(p.x));
        float heat = saturate(fuel*0.88+0.35*(1.0-y));
        float3 rgb = mix(tint(u,float3(0.93,0,0.07)),toLinear(u.accent.rgb),smoothstep(0.25,0.92,heat));
        rgb = mix(rgb,toLinear(u.core.rgb),smoothstep(0.79,1.0,heat));
        return emitGlow(rgb*(0.72+0.5*heat),opacity*mask,0.61,u);
    }
    float2 uv = 0.29*p+float2(phase,phase*0.47-0.084*t);
    float4 cloud = field.sample(wrap,uv);
    float4 fold = field.sample(wrap,1.83*uv+float2(cloud.r*0.15,-0.077*t));
    float curl = cloud.r*0.69+0.31*fold.r;
    float density = smoothstep(0.13,0.78,curl)*sq(saturate(1.0-dot(p,p)));
    if (brush==5) {
        float light = 0.12+0.64*(p.y*0.5+0.5)+0.24*fold.b;
        float3 smoke = mix(tint(u,float3(0.81,0.11,0.08))*light,toLinear(u.accent.rgb),0.38*(1.0-density)*cloud.r);
        return emitGlow(smoke,opacity*density,0.94,u);
    }
    // Occlude the haze behind solid shells using the projected radius.
    float2 uvScreen = (i.position.xy-0.5*u.viewport.xy)/u.viewport.y;
    float3 dir = normalize(u.forward.xyz*u.eye.w+u.right.xyz*uvScreen.x-u.up.xyz*uvScreen.y);
    float3 eye = u.eye.xyz-u.center.xyz;
    float r = length(eye-dir*dot(eye,dir))/u.center.w;
    if (u.viewport.w==0 && u.layers.x>0.0) opacity *= smoothstep(0.46,0.53,r);
    float wisps = exp2(-94*sq(curl-0.54));
    return emitGlow(tint(u,float3(0.57,0.08,0.35))*(0.59+0.41*wisps),opacity*density*0.74,0.44,u);
}
float3 boltPoint(float3 a, float3 b, float phase, int i, int count, float flow, float spin, float curl) {
    float tick = flow*8.0, beat = floor(tick), f = float(i)/float(count);
    float h = phase*4.0+17.73*float(i);
    float3 noise = mix(radial(h+beat*h),radial(h+(beat+1.0)*h),smoothstep(0.0,1.0,fract(tick)));
    float3 bend = radial(7*f+spin+phase)*1.29+radial(17*f+0.56*spin)*0.86;
    return mix(a,b,f)+(0.019+0.034*curl)*length(b-a)*sin(pi*f)*(noise+bend);
}

// Instanced triangle strips follow world-space centre lines. Each pass
// expands the knot tangent into a camera-facing, pixel-filtered ribbon.
vertex Fragment vfxRing(uint index [[vertex_id]],uint instance [[instance_id]],
                       constant Params &u [[buffer(0)]],constant uint &mode [[buffer(1)]]) {
    float t = float(index/2)/56.0, edge = index%2 ? 1.0 : -1.0;
    float spin = u.viewport.z*u.motion.x, flow = u.viewport.z*u.motion.y;
    float seed = u.seed.x, spread = u.motion.z, scatter = u.frame.w;
    float pulse = 0.5+0.5*sin(tau*u.viewport.z*u.accent.w);
    float taper = sin(t*pi);
    float3 up = float3(0,1,0), right = float3(1,0,0), forward = float3(0,0,1);
    float3 axis = right, other = forward, pos = 0, tangent = up;
    float angle = t*tau, radius = 0.5, width = 0.027, opacity = 0.71;
    float3 paint = float3(0.29,0.26,0.63);
    int brush = 7;
    bool ring = true, closed = false, line = false;
    float3 a = 0, b = 0;
    int j = int(instance);
    if (mode==0) {
        float tilt = 0.31+0.11*sin(flow*1.1);
        axis = normalize(float3(0.91,0.17,0.38));
        other = normalize(cross(axis,float3(-0.22,1,tilt)));
        radius = 0.55+0.061*spread;
        angle = seed*tau+spin*1.28+t*3.64;
        opacity = 0.54*(1.0-scatter);
        if (j==1) {
            axis = float3(0.87,-0.49,0);
            other = forward;
            radius = 0.69;
            width = 0.016;
            angle = spin*0.92-3.1+t*2.14;
        }
    } else if (mode==2) {
        line = true;
        float3 ray = radial(float(j/3)*tau/6.0+spin*0.18);
        float3 side = cross(ray,up);
        a = -0.32*up;
        b = a+ray*0.63;
        width = 0.046;
        if (j%3!=0) {
            a += ray*0.32;
            b = a+ray*0.18+side*(j%3==1 ? -0.12 : 0.12);
            width = 0.024;
        }
    } else if (mode==3) {
        ring = false;
        int n = 16+2*int(u.seed.y);
        a = 0.59*up-0.13*radial(spin);
        b = -a;
        float phase = seed*9.0;
        float strength = 1.0;
        if (j>0) {
            float k = float(j-1);
            float f = fract(seed+k*0.618034);
            int knot = 2+int(round(float(n-7)*fract(k*0.317+seed)));
            a = boltPoint(a,b,phase,knot,n,flow,spin,u.motion.w);
            b = a+0.38*spread*radial(f*tau+spin*0.93)-up*(0.35+0.18*cos(flow*3.7+f));
            n = 7+int(u.seed.y);
            phase = f*7;
            strength = 0.41;
        }
        float k = t*float(n);
        int start = min(int(k),n-1);
        pos = mix(boltPoint(a,b,phase,start,n,flow,spin,u.motion.w),
                  boltPoint(a,b,phase,start+1,n,flow,spin,u.motion.w),k-float(start));
        tangent = b-a;
        float branch = j==0 ? 1.0 : 1.0-t;
        width = strength*(0.059+0.041*taper)*(0.56+0.44*branch);
        opacity = 0.86*branch;
        paint = float3(0.38,0.22,0.64);
        brush = 8;
    } else if (mode==4) {
        ring = false;
        angle = spin+float(j)*tau/3.0+5.3*t;
        pos = radial(angle)*(1.0-0.91*t)*0.62;
        pos.y = 0.27-0.49*t+0.054*cos(flow+2*angle);
        tangent = radial(angle+0.5*pi);
        width = 0.064+0.112*taper;
        opacity = taper*0.68;
        paint = float3(0.42,0.11,0.66);
    } else if (mode==6) {
        if (j<3) {
            float f = fract(flow*0.38+float(j)/3.0);
            pos.y = 0.24*f-0.036;
            radius = 0.49+0.061*f;
            width = 0.032+float(j)*0.009;
            opacity = sin(pi*f);
            closed = true;
        } else {
            ring = false;
            float az = 2.4*float(j-3)+spin;
            float h = 0.47+0.22*sin(3.92*az+flow*2.5);
            pos = 0.49*radial(az)+up*(h*t-0.041)+radial(az+1.41+0.73*t)*(0.14*t*t);
            width = 0.17-0.11*t;
            opacity = sin(pi*sqrt(t))*0.39;
            paint = float3(0.6,0.12,0.31);
            brush = 9;
        }
    } else if (mode==7) {
        axis = radial(spin);
        other = radial(spin+pi*0.5);
        if (j==0) { closed = true; radius = 0.505; width = 0.018; opacity = 0.61; }
        else { other = normalize(0.5*other+up); radius = 0.51; angle = spin+4.36*t; opacity = 0.87; }
    } else if (mode==8) {
        other = up;
        if (j==0) {
            radius = 0.48;
            width = 0.072;
            opacity = 0.93;
            paint = float3(0.21,0.44,0.58);
            closed = true;
        } else {
            float az = -spin*0.74+float((j-1)%7)*tau/7.0;
            radius = 0.56;
            angle = az+0.65*t;
            width = 0.046;
            opacity = 0.88;
            if (j>7) {
                line = true;
                float3 dir = float3(cos(az),sin(az),0);
                a = 0.51*dir;
                b = 0.61*dir+0.02*float3(-dir.y,dir.x,0);
                width = 0.019;
            }
        }
    } else if (mode==9) {
        if (j==0) { radius = 0.53+pulse*0.13; width = 0.056; opacity = 0.84; closed = true; }
        else {
            line = true;
            float k = float(j-1), f = fract(seed+k*0.414214);
            float3 dir = normalize(radial(seed*tau+spin*0.26+k*2.4)+up*(1.72*f-0.71));
            a = 0.06*dir;
            b = (0.3+0.48*fract(k*0.317)+0.064*pulse)*spread*dir;
            width = 0.018+0.051*f;
            paint = float3(0.34,0.37,0.32);
        }
    } else if (mode==10) {
        float f = sin(pi*scatter);
        radius = scatter*(0.78+0.45*spread)/max(u.frame.x,0.0001);
        width = 0.072*f/max(u.frame.x,0.0001);
        opacity = f*(1.0-scatter);
        closed = true;
    } else if (mode==11) {
        ring = false;
        float3 path = u.center.xyz-u.origin.xyz;
        float span = min(length(path),u.scene.x*(3.4+0.48*u.motion.y));
        float3 along = normalize(path);
        float3 side = normalize(cross(along,abs(along.y)>0.93 ? right : up));
        float3 lift = cross(side,along);
        angle = spin+float(j)*2.09+4.7*t;
        radius = j==0 ? 0.0 : (0.36+0.1*u.motion.w)*(1.0-t);
        pos = -along*(span*t/u.center.w)+radius*(side*cos(angle)+lift*sin(angle));
        tangent = along;
        width = (j==0 ? 0.85 : 0.088)*(1.0-0.94*t);
        opacity = (j==0 ? 0.47 : 0.87)*min(1.0,span/u.scene.x)*(1.0-scatter/0.65)*sq(1-t);
        paint = j==0 ? float3(0.82,0.06,0.24) : float3(0.21,0.34,0.6);
    }
    if (line) {
        tangent = b-a;
        pos = mix(a,b,t);
        opacity *= smoothstep(0.0,0.14,t)*(1.0-smoothstep(0.17,1.0,t));
        width *= 1.0-0.95*t;
        brush = 9;
    } else if (ring) {
        pos += radius*(axis*cos(angle)+other*sin(angle));
        tangent = other*cos(angle)-axis*sin(angle);
        if (!closed) { width *= 0.27+0.73*taper; opacity *= taper; }
    }
    float3 view = u.eye.xyz-u.center.xyz-pos*u.center.w;
    float3 side = normalize(cross(view,tangent));
    float pixel = length(view)/(u.eye.w*u.viewport.y);
    float halfWidth = 0.5*width*u.center.w;
    float filtered = max(halfWidth,1.42*pixel);
    opacity *= saturate(halfWidth/max(filtered,0.000001));
    Fragment o;
    o.position = project(pos*u.center.w+side*edge*filtered,u);
    o.uv = float2(brush,edge);
    o.params = float4(paint,opacity);
    return o;
}
fragment float4 vfxRibbon(Fragment i [[stage_in]],constant Params &u [[buffer(0)]]) {
    float x = sq(i.uv.y);
    float span = min(1.0,fwidth(i.uv.y));
    int brush = int(round(i.uv.x));
    float core = exp2(-(brush==8 ? 34.0 : 24.0)*x/(1.0+6.0*span*span))*rsqrt(1.0+4.0*span*span);
    float soft = exp2(-4.8*x)*saturate(1.0-x);
    float hard = 1.0-smoothstep(0.33,1.0,abs(i.uv.y));
    float3 color = tint(u,i.params.rgb);
    if (brush==9) return emitGlow(color*(0.31+0.76*soft),i.params.w*hard,0.23,u);
    float3 light = color*(0.32*soft+0.76*core);
    if (brush==8) light += toLinear(u.core.rgb)*(0.64*core+0.15*soft);
    return emitGlow(light,i.params.w*hard,0.16*soft,u);
}

vertex Fragment vfxParticle(uint idx [[vertex_id]], uint instance [[instance_id]],
                            constant Params &u [[buffer(0)]], const device Seed *seeds [[buffer(1)]]) {
    const float2 quad[6] = { {-1,-1},{1,-1},{-1,1},{-1,1},{1,-1},{1,1} };
    Seed s = seeds[instance];
    float2 uv = quad[idx];
    float t = u.viewport.z, age = t*u.motion.y, speed = s.motion.x;
    float seed = s.point.x, r = s.point.y, height = s.point.z, tilt = s.motion.y;
    float spread = u.motion.z, turbulence = u.motion.w;
    float phase = fract(seed+age*0.37*speed);
    float3 radialDir = radial(tau*seed + t*u.motion.x*speed);
    float drift = sin(age*2.8*speed+8.6*tilt);
    float2 dims = float2(0.0335)*s.point.w;
    bool star = instance%5==0;
    int kind = int(u.viewport.w);
    float3 pos;
    if (kind==1 || kind==5 || kind==6) {
        float base = kind==6 ? 0.48 : 0.3*r;
        pos = radialDir*(base+drift*0.042*turbulence)*spread;
        pos.y = kind==6 ? phase*(0.71+0.32*r) : -0.24+phase*(1.13+r*0.5);
        dims *= float2(0.48,1.93);
        star = false;
    } else if (kind==2) {
        pos = radialDir*(0.58*spread*r+drift*0.066);
        pos.y = 0.92-phase*1.29;
    } else if (kind==8) {
        pos = float3(radialDir.x,radialDir.z,0)*(0.44+r*0.22*spread);
        pos.z = height*0.26;
    } else if (kind==4) {
        pos = radialDir*0.61*spread*(1.0-phase);
        pos.y = 0.18*height+0.22*(1.0-phase);
    } else if (kind==9) {
        pos = normalize(radialDir+float3(0,height,0))*(0.21+0.65*r*spread);
    } else {
        float elevation = height*1.1+0.19*drift*turbulence;
        pos = (radialDir*cos(elevation)+float3(0,sin(elevation),0))*(0.52+0.39*r*spread);
    }
    if (star) dims *= float2(1.68,2.14);
    float3 exit = normalize(radialDir+float3(0,height,0))*(0.62+r);
    pos = u.center.w*pos + u.scene.x*u.frame.w*spread*(exit-float3(0,u.frame.w*0.38,0));
    float2 offset = turn(uv*dims,tilt*0.34)*u.center.w;
    Fragment o;
    o.position = project(pos+u.right.xyz*offset.x+u.up.xyz*offset.y,u);
    o.uv = uv;
    o.params = float4(sq(sin(phase*pi))*(0.62+0.17*drift),star ? 1 : 0,age*speed+tau*seed,r);
    return o;
}

fragment float4 vfxStar(Fragment i [[stage_in]],constant Params &u [[buffer(0)]]) {
    float2 v = i.uv;
    float r2 = dot(v,v);
    float edge = saturate(1.0-r2);
    float spark = exp2(-28*r2);
    float halo = exp2(-5.3*r2)*edge;
    float beams = (exp2(-7.3*abs(v.x)-58*abs(v.y))+exp2(-5.8*abs(v.y)-62*abs(v.x)))*i.params.y;
    float3 tone = tint(u,float3(0.12,0.82,0.28))*(0.25*halo+1.53*spark+beams);
    return emitGlow(tone,i.params.x*edge,0.16*spark,u);
}
