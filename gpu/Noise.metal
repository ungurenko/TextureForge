// Port of TextureForge's Blood fields, scales and patterns. The lattice kernels
// below derive from Blood pkg/noise, Copyright (c) 2026 Anomaly, MIT.
// See LICENSE-Blood.txt. Keep arithmetic in float and compile without fast math.
constant float tfTau = 6.28318530718f;
inline float sat(float x) { return clamp(x, 0.f, 1.f); }
inline float sq(float x) { return x*x; }
inline float frac(float x) { return x-floor(x); }
inline float len2(float x, float y) { return sqrt(x*x+y*y); }
inline float wave(float x) { return sin(tfTau*x); }
inline float mix1(float x, float y, float a) { return x+(y-x)*a; }
inline float smooth(float a, float b, float x) {
    // Decreasing edges are intentional in Blood. MSL smoothstep requires a < b.
    float t = sat((x-a)/(b-a));
    return t*t*(3.f-2.f*t);
}

constant uint tfHX = 0x9e3779b1u, tfHY = 0x85ebca77u, tfHZ = 0xc2b2ae3du, tfHW = 0x27d4eb2fu;
inline uint noise_mix(uint h) {
    uint s = h*747796405u+2891336453u;
    uint m = ((s>>((s>>28u)+4u))^s)*277803737u;
    return (m>>22u)^m;
}
inline float hash01(uint h) { return float(h>>8u)*(1.f/16777216.f); }
inline float jitter(uint h) { return (float(h&65535u)+.5f)*(1.f/65536.f); }
inline float cell_hash01(uint id, uint s) { return hash01(noise_mix(id^(s*tfHX+tfHW*tfHY))); }
inline uint lattice_wrap(int x, int k) {
    if (uint(x)<uint(k)) return uint(x);
    int r = x%k;
    return uint(r<0 ? r+k : r);
}
inline float fade(float x) {
    float t = x>.5f ? 1.f-x : x;
    float y = t*t*t*(t*(t*6.f-15.f)+10.f);
    return x>.5f ? 1.f-y : y;
}
inline float corner2(uint h, float x, float y, bool perlin) {
    if (!perlin) return 2.f*hash01(h)-1.f;
    if (h&4u) return ((h&1u ? -x : x)+(h&2u ? -y : y))*.70710678f;
    return (h&1u ? -1.f : 1.f)*(h&2u ? y : x);
}
inline float lattice2(float x, float y, int kx, int ky, uint s, bool perlin) {
    int i = int(floor(x)), j = int(floor(y));
    float a = frac(x), b = frac(y);
    uint x0 = lattice_wrap(i,kx)*tfHX, x1 = lattice_wrap(i+1,kx)*tfHX;
    uint y0 = lattice_wrap(j,ky)*tfHY, y1 = lattice_wrap(j+1,ky)*tfHY;
    float n00 = corner2(noise_mix(s^(x0+y0)),a,b,perlin);
    float n10 = corner2(noise_mix(s^(x1+y0)),a-1.f,b,perlin);
    float n01 = corner2(noise_mix(s^(x0+y1)),a,b-1.f,perlin);
    float n11 = corner2(noise_mix(s^(x1+y1)),a-1.f,b-1.f,perlin);
    float t = fade(a);
    float n = mix1(mix1(n00,n10,t),mix1(n01,n11,t),fade(b));
    return perlin ? clamp(n*1.41421356f,-1.f,1.f) : n;
}
inline float periodic_value2(float x, float y, int kx, int ky, uint s) {
    return lattice2(x,y,kx,ky,s,false);
}
inline float periodic_perlin2(float x, float y, int kx, int ky, uint s) {
    return lattice2(x,y,kx,ky,s,true);
}
inline float field(float u, float v, int k, uint s) {
    return periodic_perlin2(u*k,v*k,k,k,s);
}
inline float fb(float u, float v, int k, uint s) {
    float sum = 0.f, norm = 0.f, amp = 1.f;
    for (int i=0; i<4; ++i) {
        sum += amp*field(u,v,k,s);
        norm += amp;
        amp *= .53f;
        k *= 2;
        s += 0x9e3779b9u;
    }
    return clamp(sum/norm,-1.f,1.f);
}
struct Cell { float f1, f2, edge; uint cell_id; };
inline Cell cell(float u, float v, int k, uint s) {
    float x = u*k, y = v*k;
    int i = int(floor(x)), j = int(floor(y));
    float a = frac(x), b = frac(y), d1 = 100.f, d2 = 100.f;
    uint best = 0;
    // The full 5x5 ring matters for second-nearest distances at high jitter.
    // Pre-wrap columns once per point, including negative warped coordinates.
    uint cols[5];
    for (int ox=-2; ox<=2; ++ox) cols[ox+2] = lattice_wrap(i+ox,k)*tfHX;
    for (int oy=-2; oy<=2; ++oy) {
        uint row = lattice_wrap(j+oy,k)*tfHY;
        for (int ox=-2; ox<=2; ++ox) {
            uint id = cols[ox+2]+row;
            uint h = noise_mix(s^id);
            float dx = float(ox)+(.5f+(jitter(h)-.5f)*.86f)-a;
            float dy = float(oy)+(.5f+(jitter(h>>16)-.5f)*.86f)-b;
            float r = dx*dx+dy*dy;
            if (r<d1) { d2 = d1; d1 = r; best = id; }
            else d2 = min(d2,r);
        }
    }
    float f1 = sqrt(d1), f2 = sqrt(d2);
    return Cell{f1,f2,f2-f1,noise_mix((s^0x517cc1b7u)^best)};
}

inline float gabor(float x, float y, int k, uint s, float shape) {
    int i = int(floor(x)), j = int(floor(y));
    float a = frac(x), b = frac(y), sum = 0.f;
    float cs = cos(shape*3.14f), sn = sin(shape*3.14f);
    for (int oy=-1; oy<=1; ++oy) {
        uint row = lattice_wrap(j+oy,k)*tfHY;
        for (int ox=-1; ox<=1; ++ox) {
            uint id = lattice_wrap(i+ox,k)*tfHX+row;
            for (uint p=0; p<4; ++p) {
                uint h = id+2u*p*tfHZ;
                uint hp = noise_mix(s^h);
                float du = a-(float(ox)+jitter(hp));
                float dv = b-(float(oy)+jitter(hp>>16));
                float r = du*du+dv*dv;
                if (r>=1.f) continue;
                float phase = hash01(noise_mix(s^(h+tfHZ)));
                float env = sq(1.f-r)*exp((-3.14159265f*1.1f*1.1f)*r);
                sum += env*cos(frac(1.7f*(du*cs+dv*sn)+phase)*tfTau);
            }
        }
    }
    return .5f*sum;
}
inline float corner3(uint h, float x, float y, float z) {
    uint plane = (h>>2)%3u;
    return (h&1u ? -.70710678f : .70710678f)*(plane==2u ? y : x)
          +(h&2u ? -.70710678f : .70710678f)*(plane==0u ? y : z);
}
inline float perlin3(float x, float y, float z, uint s) {
    uint i = uint(int(floor(x))), j = uint(int(floor(y))), k = uint(int(floor(z)));
    float a = frac(x), b = frac(y), c = frac(z);
    float lines[4];
    for (uint q=0; q<4; ++q) {
        uint dy = q&1u, dz = q>>1;
        uint id = i*tfHX+(j+dy)*tfHY+(k+dz)*tfHZ;
        lines[q] = mix1(corner3(noise_mix(s^id),a,b-dy,c-dz),
                        corner3(noise_mix(s^(id+tfHX)),a-1.f,b-dy,c-dz),fade(a));
    }
    return mix1(mix1(lines[0],lines[1],fade(b)),mix1(lines[2],lines[3],fade(b)),fade(c))*1.15470054f;
}
inline float simplex4(float4 point, uint s) {
    float skew = (point.x+point.y+point.z+point.w)*.309016994375f;
    float4 a = point+skew, delta = a-floor(a);
    int4 base = int4(floor(a));
    const float g = .1381966011f;
    float origin = (delta.x+delta.y+delta.z+delta.w)*g;
    int4 rank = int4(0);
    for (int i=0; i<4; ++i)
        for (int j=i+1; j<4; ++j)
            if (delta[j]>delta[i]) ++rank[i]; else ++rank[j];
    float sum = 0.f;
    for (int t=0; t<=4; ++t) {
        int4 offset = select(int4(0),int4(1),rank<int4(t));
        float4 r = delta-float4(offset)+(float(t)*g-origin);
        float fall = .5f-dot(r,r);
        if (fall<=0.f) continue;
        uint4 c = uint4(base+offset);
        uint h = noise_mix(s^(c.x*tfHX+c.y*tfHY+c.z*tfHZ+c.w*tfHW));
        uint skip = (h>>3)&3u;
        float3 v = float3(skip==0u ? r.y : r.x,skip<=1u ? r.z : r.y,skip<=2u ? r.w : r.z);
        float3 grad = float3(h&1u ? -1.f : 1.f,h&2u ? -1.f : 1.f,h&4u ? -1.f : 1.f)*.57735027f;
        sum += sq(sq(fall))*dot(grad,v);
    }
    return 96.f*sum;
}

// TextureForge fields.blood
inline float open_field(float u, float v, int k, uint s) {
    float a = float(k), b = floor(a*1.7320508f+.5f);
    float p = a*u+b*v, q = a*u-b*v, total = 0.f;
    for (int m=0; m<4; ++m) {
        for (int j=0; j<4; ++j) {
            float i = floor(p)+m-1.f, l = floor(q)+j-1.f;
            float skew = (p-i+q-l)*.3660254f;
            float x = p-i+skew, y = q-l+skew;
            float fall = 2.f-x*x-y*y;
            if (fall<=0.f) continue;
            uint col = lattice_wrap(int(i+l),2*k), row = lattice_wrap(int(i-l),2*int(b));
            uint g = uint(cell_hash01(col+512u*row,s)*8.f);
            float dx = g%2u==0 ? 5.f : 2.f, dy = 7.f-dx;
            total += sq(sq(fall))*((g%4u<2u ? dx : -dx)*x+(g<4u ? dy : -dy)*y);
        }
    }
    return total/47.f;
}
inline float white_cell(int x, int y, int k, uint s) {
    return cell_hash01(lattice_wrap(x,k)+2048u*lattice_wrap(y,k),s)*2.f-1.f;
}
inline float blue_field(float u, float v, int k, uint s) {
    int t = k*16, x = int(floor(u*t)), y = int(floor(v*t));
    float mean = white_cell(x-1,y,t,s)+white_cell(x+1,y,t,s)+white_cell(x,y-1,t,s)+white_cell(x,y+1,t,s);
    return (white_cell(x,y,t,s)-.25f*mean)*.77f;
}
inline float ridges(float u, float v, int k, uint s) {
    float sum = 0.f, weight = 1.f, amp = .5f;
    for (uint i=0; i<5; ++i) {
        float signal = sq(1.f-abs(field(u,v,k,s+i)))*weight;
        sum += amp*signal;
        weight = sat(2.f*signal);
        k *= 2;
        amp *= .5f;
    }
    return sum*2.f-1.f;
}

inline float ornament(float x, float y) {
    float a = abs(frac(x)-.5f), b = abs(frac(y)-.5f);
    float leaf = abs(len2(a*1.35f,b-.31f)-.18f);
    float frame = abs(a+b-.47f), star = abs(a*.52f+b-.26f);
    return 1.f-smooth(.007f,.023f,min(leaf,min(frame,star)));
}
inline float scutes(float u, float v, int k, uint s, float shape, float a, float b) {
    int rows = k+k%2;
    float x = u*k+.115f*a, y = v*rows+.085f*b;
    float best = 0.f;
    for (int j=0; j<2; ++j) {
        float cy = floor(y)-j, shift = frac(cy*.5f);
        float cx = floor(x+shift), z = frac(x+shift)-.5f;
        uint id = lattice_wrap(int(cx),k)+256u*lattice_wrap(int(cy),rows);
        float variance = cell_hash01(id,s);
        float pos = (y-cy)/(1.51f+.14f*variance);
        float edge = 1.f-pos-sq(z)*(.72f+.92f*shape);
        float bevel = smooth(0.f,.12f,edge)*smooth(.5f,.435f,abs(z))*smooth(0.f,.21f,pos);
        float keel = .09f*smooth(.15f,0.f,abs(z));
        best = max(best,bevel*(.62f+.22f*pos+keel-.88f*sq(z)+.13f*variance));
    }
    return best;
}
inline float sd_box(float x, float y, float w, float h, float radius) {
    float a = abs(x)-w+radius, b = abs(y)-h+radius;
    return len2(max(a,0.f),max(b,0.f))+min(max(a,b),0.f)-radius;
}

// Indices follow pattern_registry.blood, separate namespaces for noise and pattern.
inline float noise_sample(int idx, float u, float v, int k, uint s, float shape) {
    float f = float(k), x = u*f, y = v*f;
    switch (idx) {
        case 0: return periodic_value2(x,y,k,k,s);
        case 1: return field(u,v,k,s);
        case 2: return simplex4(float4(wave(u),wave(u+.25f),wave(v),wave(v+.25f))*f*.16f,s);
        case 3: return open_field(u,v,k,s);
        case 4: return perlin3(wave(u)*f*.19f,wave(v)*f*.19f,(wave(u+.25f)+wave(v+.25f))*f*.13f+shape,s);
        case 5: return cell(u,v,k,s).f1*2.f-1.f;
        case 6: return cell_hash01(cell(u,v,k,s).cell_id,s)*2.f-1.f;
        case 7: return cell(u,v,k,s).edge*2.f-1.f;
        case 8: return fb(u,v,k,s);
        case 9: return ridges(u,v,k,s);
        case 10: return abs(field(u,v,k,s))+.55f*abs(field(u,v,k*2,s+1))-.46f;
        case 11: return fb(u+.12f*field(u,v,k,s),v+.12f*field(u,v,k,s+13),k,s+2);
        case 12: return (field(u,v+.001f/f,k,s)-field(u,v-.001f/f,k,s))*175.f;
        case 13: return cell_hash01(uint(floor(x*16.f))+uint(floor(y*16.f))*2048u,s)*2.f-1.f;
        case 14: return blue_field(u,v,k,s);
        case 15: return wave(x+.22f*wave(y));
        case 16: return gabor(x,y,k,s,shape);
        default: return 0.f;
    }
}
inline float structured_sample(int idx, float u, float v, int k, uint s, float shape) {
    float f = float(k), x = u*f, y = v*f;
    float a = frac(x)-.5f, b = frac(y)-.5f, d = .02f+shape*.08f;
    switch (idx) {
        case 0: // tile
        case 1: { // brick
            float line = idx==1 ? v*float(k+k%2) : y;
            float offset = idx==1 ? .5f*floor(line) : 0.f;
            float border = max(abs(frac(x+offset)-.5f),abs(frac(line)-.5f));
            return 1.f-2.f*smooth(.5f-d,.5f,border);
        }
        case 2: return 1.f-2.f*smooth(-.04f,0.f,sd_box(a,b,.48f,.48f,.08f))
                           -1.3f*smooth(.052f,.025f,len2(abs(a)-.36f,abs(b)-.36f));
        case 3: return 1.f-2.f*smooth(.44f,.49f,abs(a))-.46f*abs(wave(x*5.f+fb(u,v,5,s)));
        case 4: { // chain
            float ring = 1.f-smooth(.014f,d+.02f,abs(len2(a*.88f,b*1.1f)-.4f));
            float link = 1.f-smooth(.014f,d+.02f,abs(len2((.5f-abs(a))*1.1f,(.5f-abs(b))*.88f)-.4f));
            float over = smooth(-.02f,.02f,a*b);
            return 2.f*max(ring*(.62f+.38f*over),link*(1.f-.38f*over))-1.f;
        }
        case 5: return 2.f*smooth(.5f-d,.49f,max(abs(a),abs(b)))-1.f;
        case 6: return 2.f*smooth(.14f,.08f,len2(a*.4f,b))-1.f;
        case 7: return wave(x)*wave(y);
        case 8: return 1.f-2.f*smooth(0.f,d,cell(u,v,k,s).edge);
        case 9: { // honeycomb
            float h = min(max(abs(a),.5f*abs(a)+.75f*abs(b)),max(.5f-abs(a),.5f*(.5f-abs(a))+.75f*(.5f-abs(b))));
            return 1.f-2.f*smooth(.25f-d,.25f,h);
        }
        case 10: return wave(atan2(b,a)*f/tfTau+len2(a,b)*2.f)*smooth(.5f,.35f,len2(a,b));
        default: break;
    }
    // cosmos() computes normalized coordinates from the scaled inputs.
    u = x/f;
    v = y/f;
    float z;
    if (idx>=14 && idx<=18) {
        Cell c = cell(u,v,k,s);
        switch (idx) {
            case 14: z = smooth(0.f,.13f,c.edge)*sat(.7f+.3f*fb(u,v,4,s)); break;
            case 15: z = smooth(0.f,.08f,c.edge)*sat(.89f+.12f*cell_hash01(c.cell_id,s)); break;
            case 16: z = smooth(0.f,.06f,c.edge)*cell_hash01(c.cell_id,s); break;
            case 17: z = 1.f-smooth(.02f,.12f,c.f1+.12f*fb(u,v,4,s)); break;
            default: z = sat(.16f+1.23f*c.edge); break;
        }
    } else {
        float warp = fb(u,v,4,s);
        switch (idx) {
            case 12: { // parquet
                float tx = int(floor(x)+floor(y))%2==0 ? a : b;
                z = smooth(.5f,.47f,max(abs(a),abs(b)))*smooth(.5f,.43f,abs(frac(tx*3.f+.5f)-.5f))
                     *(.78f+.17f*wave(15.f*tx+warp));
                break;
            }
            case 13: z = scutes(u,v,k,s,.6f,warp,0.f); break;
            case 19: z = smooth(-.1f,.12f,wave(x+1.7f*warp)+wave(y+.43f*warp)); break;
            case 20: z = .5f+.5f*wave(x*4.f+1.74f*warp); break;
            case 21: z = .5f+.5f*wave(y+.88f*warp); break;
            case 22: z = smooth(.10f,0.f,abs(b+.03f*warp)); break;
            case 23: z = ornament(x,y)*(.7f+.3f*wave(x*12.f+y*8.f)); break;
            case 24: z = smooth(.89f,.998f,wave(x*4.f+y*3.f+.12f*warp))*smooth(-.07f,.23f,warp); break;
            case 25: z = smooth(.017f,.006f,min(abs(abs(a)+abs(b)-.32f),abs(a)))*smooth(.47f,.38f,abs(b)); break;
            default: z = ornament(x,y); break;
        }
    }
    return 2.f*z-1.f;
}
inline float pattern(int generator, int idx, float u, float v, int k, uint s, float shape) {
    float z = generator==11 ? noise_sample(idx,u,v,k,s,shape) : structured_sample(idx,u,v,k,s,shape);
    return sat(.5f+.5f*z);
}
