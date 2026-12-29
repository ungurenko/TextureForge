// Planar PNG scanlines. The first lane of each SIMD group fetches the
// preceding pixel so every output lane has its Sub predictor in a register.
struct TFPlane {
    uint offsets[18];    // byte offset per active plane, UINT_MAX when omitted
    uint channels[4];    // user-defined RGBA channel selectors
    uint writeQuality;
};
struct TFRange {
    float minH, maxH, minR, maxR;
    uint invalid;
};

inline float3 tfEncodeRGB(float3 c) {
    return select(1.055f * pow(max(c, 0.f), float3(1.f/2.4f)) - 0.055f,
                  12.92f * c, c <= 0.0031308f);
}

inline uchar4 tfQuantize(float4 v) {
    return uchar4(saturate(v) * 255.f + 0.5f);
}

template<uint C>
inline void tfSub(device uchar *dst, uint offset, uint n, uint x, uint y,
                  bool emitPixel, uchar4 pixel) {
    if (offset == 0xffffffffu) return;
    uchar4 prev = as_type<uchar4>(simd_shuffle_up(as_type<uint>(pixel), 1));
    if (!emitPixel) return;
    uint row = offset + y * (n * C + 1);
    if (x == 0) dst[row] = 1;
    else pixel -= prev;
    for (uint j = 0; j < C; ++j) dst[row + 1 + C*x + j] = pixel[j];
}

inline float tfChannel(uint key, Surface p) {
    switch (key) {
        case 0: return p.m;
        case 1: return p.rough;
        case 2: return 1.f-p.rough;
        case 3: return p.h;
        case 4: return p.mask;
        case 5: return p.alpha;
        case 6: return 1.f;
        default: return 0.f;
    }
}

kernel void tfMaps(device const Surface *surface [[buffer(0)]],
                   constant Params &r [[buffer(1)]],
                   constant TFPlane &plan [[buffer(2)]],
                   device uchar *scan [[buffer(3)]],
                   device uchar4 *base [[buffer(4)]],
                   device TFRange *ranges [[buffer(5)]],
                   constant uint &start [[buffer(6)]],
                   uint2 pos [[thread_position_in_grid]],
                   uint lane [[thread_index_in_simdgroup]],
                   uint width [[threads_per_simdgroup]]) {
    uint n = r.n;
    uint group = pos.x/width;
    uint y = pos.y + start;
    uint col = group*(width-1) + lane;
    bool emitPixel = lane != 0 && col <= n;
    uint x = min(max(col, 1u)-1, n-1);
    uint i = y*n+x;
    uint row = (1 + pos.y)*n;
    Surface p = surface[row+x];

    float left  = surface[row + (x ? x-1 : n-1)].h;
    float right = surface[row + (x+1==n ? 0 : x+1)].h;
    float up    = surface[row-n+x].h;
    float down  = surface[row+n+x].h;
    float strength = float(n)*0.008f/r.tile;
    float2 slope = float2(right-left,down-up)*strength;
    float inv = 1.f/sqrt(1.f+slope.x*slope.x+slope.y*slope.y);
    float3 norm = float3(-slope.x*inv,slope.y*inv,inv);
    float curve = (4.f*p.h-left-right-up-down)*strength;
    float ao = saturate(1.f+curve*0.43f);
    float light = saturate(0.76f*norm.z-0.39f*norm.x+0.48f*norm.y);
    float spec = pow(saturate(0.947f*norm.z-0.20f*norm.x+0.25f*norm.y),2.f+30.f*(1.f-p.rough));
    float3 lit = p.col*(ao*(0.32f+0.78f*light+spec*p.m*0.38f)) + p.light;
    float3 encodedNorm = 0.5f+norm*float3(0.5f,r.dx ? -0.5f : 0.5f,0.5f);
    uchar4 dye = tfQuantize(float4(tfEncodeRGB(p.col),p.alpha));
    uint height = uint(saturate(p.h)*65535.f+0.5f);
    float anisotropy = r.generator == TFFabric || r.generator == TFHair ? 0.72f :
                       r.generator == TFMetal ? r.micro*0.6f :
                       r.generator == TFDamascus ? r.micro*(0.6f-0.18f*p.mask) :
                       r.generator == TFTextile ? 0.51f+0.20f*r.shape+0.17f*p.mask :
                       r.generator == TFEmbroidery || r.generator == TFLace ? 0.44f+0.39f*p.mask : 0.f;

    if (plan.writeQuality) {
        if (emitPixel) base[i] = dye;
        float4 props = float4(p.h,p.rough,p.alpha,p.m);
        bool valid = all(props >= 0.f) && all(props <= 1.f) &&
                     isfinite(p.col.r+p.col.g+p.col.b+p.light.r+p.light.g+p.light.b);
        TFRange block = {simd_min(p.h),simd_max(p.h),simd_min(p.rough),simd_max(p.rough),
                         simd_sum(uint(emitPixel && !valid))};
        if (lane==0) ranges[y*((n+width-2)/(width-1))+group] = block;
    }

    tfSub<4>(scan,plan.offsets[0],n,x,y,emitPixel,dye);
    tfSub<3>(scan,plan.offsets[1],n,x,y,emitPixel,tfQuantize(float4(encodedNorm,1.f)));
    tfSub<1>(scan,plan.offsets[2],n,x,y,emitPixel,tfQuantize(float4(p.rough)));
    tfSub<1>(scan,plan.offsets[3],n,x,y,emitPixel,tfQuantize(float4(p.m)));
    tfSub<2>(scan,plan.offsets[4],n,x,y,emitPixel,uchar4(height>>8,height&255,0,0));
    tfSub<1>(scan,plan.offsets[5],n,x,y,emitPixel,tfQuantize(float4(ao)));
    tfSub<3>(scan,plan.offsets[6],n,x,y,emitPixel,tfQuantize(float4(tfEncodeRGB(p.light),1.f)));
    tfSub<1>(scan,plan.offsets[7],n,x,y,emitPixel,tfQuantize(float4(p.alpha)));
    tfSub<4>(scan,plan.offsets[8],n,x,y,emitPixel,tfQuantize(float4(float3(p.m),1.f-p.rough)));
    tfSub<1>(scan,plan.offsets[9],n,x,y,emitPixel,tfQuantize(float4(1.f-p.rough)));
    tfSub<1>(scan,plan.offsets[10],n,x,y,emitPixel,tfQuantize(float4(-curve)));
    tfSub<1>(scan,plan.offsets[11],n,x,y,emitPixel,tfQuantize(float4(0.5f+curve*0.5f)));
    tfSub<1>(scan,plan.offsets[12],n,x,y,emitPixel,tfQuantize(float4(p.mask)));
    tfSub<1>(scan,plan.offsets[13],n,x,y,emitPixel,tfQuantize(float4(0.5f+0.25f*p.h-0.23f*p.mask)));
    tfSub<1>(scan,plan.offsets[14],n,x,y,emitPixel,tfQuantize(float4(r.generator==3 ? 0.21f+0.45f*p.mask : 0.f)));
    tfSub<1>(scan,plan.offsets[15],n,x,y,emitPixel,tfQuantize(float4(anisotropy)));
    tfSub<4>(scan,plan.offsets[16],n,x,y,emitPixel,tfQuantize(float4(tfEncodeRGB(lit),p.alpha)));
    if (plan.offsets[17] != 0xffffffffu) {
        float4 value;
        for (uint j=0; j<4; ++j) value[j] = tfChannel(plan.channels[j],p);
        tfSub<4>(scan,plan.offsets[17],n,x,y,emitPixel,tfQuantize(value));
    }
}
