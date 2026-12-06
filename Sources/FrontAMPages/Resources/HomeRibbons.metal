#include <metal_stdlib>
using namespace metal;

// Four uniformly spaced knots define a natural cubic spline down each fold.
static float centerline(const device float *q, float u) {
    float k = 6 * (q[0] - 2*q[1] + q[2]);
    float l = 6 * (q[1] - 2*q[2] + q[3]);
    float curvature[] = {0, (4*k-l)/15, (4*l-k)/15, 0};
    int j = min(2, int(3*u));
    float v = u*3-j, w = 1-v;
    return w*q[j]+v*q[j+1]+((w*w*w-w)*curvature[j]+(v*v*v-v)*curvature[j+1])/6;
}

[[ stitchable ]] half4 homeRibbons(float2 position, half4 source, float4 bounds, float vertical,
                                   const device float *base, int baseCount,
                                   const device float *inks, int inkCount,
                                   const device float *pose, int poseCount) {
    float2 uv = saturate((position-bounds.xy)/bounds.zw);
    float u = vertical ? uv.y : uv.x, v = vertical ? uv.x : uv.y;
    float3 color = float3(base[0],base[1],base[2]);
    for (int i=0; i<poseCount/11; ++i) {
        const device float *q = pose+11*i;
        float d = (v-centerline(q,u))*exp(-mix(q[4],q[5],u));
        float across = abs(d)*exp(d<0 ? q[9] : -q[9]);
        float along = (u-q[6])*exp(-q[7]);
        float alpha = saturate(q[8])*exp(-0.5*(along*along+pow(across,2*exp(q[10]))));
        color = mix(color,float3(inks[3*i],inks[3*i+1],inks[3*i+2]),alpha);
    }
    return half4(half3(color),1)*source.a;
}
