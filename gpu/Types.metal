#include <metal_stdlib>
using namespace metal;
#pragma clang fp contract(off)

// Binary layout is produced by metal.blood. float3 occupies 16 bytes.
struct Surface { float3 col; float3 light; float h,rough,m,mask,alpha; };
struct Params {
    uint n,seed;
    int generator,pattern,scale,rotation;
    float shape,roughness,metallic,depth,micro,wear,glow,tile;
    uint layerCount,nodeCount,geo,anatomy,flags,dx;
    float3 base,accent;
};
struct Layer { int type,blend,mask; uint seed; float opacity; uint enabled,pad1,pad2; float3 color; };
struct Node { int op,a,b,scale; uint seed; float value; };
static_assert(sizeof(Params)==112 && sizeof(Layer)==48 && sizeof(Node)==24 && sizeof(Surface)==64,"ABI mismatch");
