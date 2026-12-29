// Wrap both axes. Preserve the CPU path's 8-bit boundary between color and spatial passes.
inline float tfEdge(uint p,uint n) {
    float t=clamp((float(min(p,n-1-p))+.5f)/float(n)/.19f,0.f,1.f);
    return 1.f-t*t*(3.f-2.f*t);
}
inline float4 tfRead(device const uchar4 *src,uint i) { return float4(src[i])/255.f; }
inline uchar4 tfByte(float4 v) { return uchar4(clamp(v,0.f,1.f)*255.f+.5f); }
inline float tfLuma(uchar4 c) {
    return (float(c.r)*.2126f+float(c.g)*.7152f+float(c.b)*.0722f)/255.f;
}
kernel void tfFilter(device const uchar4 *src [[buffer(0)]],device uchar4 *dst [[buffer(1)]],
                     constant uint &n [[buffer(2)]],constant uint &op [[buffer(3)]],
                     constant float4 &adjust [[buffer(4)]],uint2 p [[thread_position_in_grid]]) {
    uint i=p.y*n+p.x;
    float4 v=tfRead(src,i);
    if(op==0) {
        float l=tfLuma(src[i]);
        float3 rgb=l+(v.rgb-l)*adjust.y;
        v.rgb=pow(clamp(.5f+(rgb-.5f)*adjust.z+float3(adjust.w,0.f,-adjust.w)*.1f,0.f,1.f),float3(1.f/adjust.x));
    } else if(op==1) {
        uint x2=(p.x+n/2)%n,y2=(p.y+n/2)%n;
        float wx=tfEdge(p.x,n),wy=tfEdge(p.y,n);
        float4 a=v+(tfRead(src,p.y*n+x2)-v)*wx;
        float4 b=tfRead(src,y2*n+p.x);
        b+=(tfRead(src,y2*n+x2)-b)*wx;
        v=a+(b-a)*wy;
    } else if(op==2) {
        float l=tfLuma(src[i]);
        v.rgb=.48f+((l+(v.rgb-l)*.79f)-.48f)*.90f;
    } else {
        float4 low=1.f,high=0.f,sum=0.f;
        for(uint j=0;j<9;++j) {
            uint x=(p.x+n+j%3-1)%n, y=op==4?p.y:(p.y+n+j/3-1)%n;
            float4 t=tfRead(src,y*n+x);
            low=min(low,t); high=max(high,t); sum+=t;
        }
        v=op==5?low:op==6?high:op==7?float4((high-low).rgb,v.a):sum/9.f;
    }
    dst[i]=tfByte(v);
}

// Shortest paths on the same eight-neighbour grid as Blood's chamfer filter.
// One diagonal plus one axial segment reaches every shortest distance. Each
// dispatch owns disjoint lines and visits them in both directions.
kernel void tfChamfer(device const uchar4 *src [[buffer(0)]],device float *d [[buffer(1)]],
                      device uchar4 *dst [[buffer(2)]],constant uint &n [[buffer(3)]],
                      constant uint &axis [[buffer(4)]],uint x [[thread_position_in_grid]]) {
    uint count = n, start = x, step = n;
    if (axis < 2) {
        uint off = x < n ? x : x-n+1;
        start = (x < n ? 0u : off*n) + (axis==0 ? (x<n ? off : 0u) : (x<n ? n-1-off : n-1));
        step = axis==0 ? n+1 : n-1;
        count -= off;
    } else if (axis == 2) {
        start = x*n;
        step = 1;
    }
    float weight = axis < 2 ? 1.414214f : 1.f;
    float best = float(2*n);
    for (uint j=0;j<count;++j) {
        uint i = start+j*step;
        float here = axis==0 ? (src[i].r>127 ? 0.f : float(2*n)) : d[i];
        d[i] = best = min(here,best+weight);
    }
    for (uint j=count;j>0;--j) {
        uint i = start+(j-1)*step;
        d[i] = best = min(d[i],best+weight);
        if (axis==3) dst[i] = tfByte(float4(float3(best/float(n)),1.f));
    }
}
