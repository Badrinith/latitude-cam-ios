#include <metal_stdlib>
using namespace metal;

// The brush raster, plan 7A: one instanced quad per dab on an r8Unorm mask. Paint and erase differ only in their blending.

struct Dab {               // must match MaskRaster.Dab: texels, 24 bytes
    float2 centre;
    float radius, hardness, flow;
    bool erase;
};

struct DabOut {
    float4 position [[position]];
    float2 offset;                       // from the dab's centre, in texels
    float radius [[flat]], hardness [[flat]], flow [[flat]];
};

vertex DabOut brushDabVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                             const device Dab *dabs [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
    Dab d = dabs[iid];
    float2 corner = float2(vid & 1, vid >> 1) * 2 - 1;          // a triangle strip over the four corners
    float2 offset = corner * (d.radius + 1);
    float2 p = (d.centre + offset) / size;
    DabOut o;
    o.position = float4(p.x * 2 - 1, 1 - p.y * 2, 0, 1);       // top row first
    o.offset = offset; o.radius = d.radius; o.hardness = d.hardness; o.flow = d.flow;
    return o;
}

fragment float4 brushDabFragment(DabOut in [[stage_in]]) {
    float r = in.radius;
    float a = in.flow * (1 - smoothstep(r * in.hardness, r, length(in.offset)));
    return float4(a);
}
