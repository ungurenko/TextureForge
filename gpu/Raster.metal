inline float linearChannel(uchar byteValue) {
    float x = float(byteValue)/255.f;
    return x <= .04045f ? x/12.92f : pow((x+.055f)/1.055f,2.4f);
}

kernel void tfRaster(constant Params &r [[buffer(0)]],constant Layer *layers [[buffer(1)]],
                     constant Node *nodes [[buffer(2)]], device Surface *out [[buffer(3)]],
                     device const uchar4 *image [[buffer(4)]],device const float *height [[buffer(5)]],
                     device const uchar4 *rough [[buffer(6)]],device const uchar4 *mask [[buffer(7)]],
                     device const float *geo [[buffer(8)]],device const float *anatomy [[buffer(9)]],
                     constant uint &start [[buffer(10)]],device const float *cached [[buffer(11)]],
                     device const float4 *fibres [[buffer(12)]],
                     uint2 p [[thread_position_in_grid]]) {
    // Recompute one halo row on each side so every strip has its own wrapped stencil.
    uint localIndex=p.y*r.n+p.x;
    p.y=(start+p.y+r.n-1)%r.n;
    uint i=p.y*r.n+p.x;
    float2 uv=(float2(p)+.5f)/float(r.n);
    float3 base=r.base;
    if(r.flags&1) {
        uchar4 c=image[i];
        base=float3(linearChannel(c.x),linearChannel(c.y),linearChannel(c.z));
    }
    float control=(r.flags&8)?float(mask[i].r)/255.f:1.f;
    Surface value=makeSurface(r,layers,nodes,uv.x,uv.y,base,control,geo,anatomy,cached,i,(r.flags&32)?fibres[i]:float4(0.f));
    if(r.flags&2) value.h=sat(height[i]+(value.h-.5f));
    if(r.flags&4) value.rough=clamp(float(rough[i].r)/255.f+value.rough-r.roughness,.045f,1.f);
    if(r.flags&1) value.alpha*=float(image[i].a)/255.f;
    out[localIndex]=value;
}
