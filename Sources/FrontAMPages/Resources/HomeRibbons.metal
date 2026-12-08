#include <metal_stdlib>
using namespace metal;

// Four uniformly spaced knots define a natural cubic spline down each ribbon.
static float centerline(const device float *q, float u) {
    float k = 6.0f * (q[0] - 2.0f * q[1] + q[2]);
    float l = 6.0f * (q[1] - 2.0f * q[2] + q[3]);
    float curvature[] = {0.0f, (4.0f * k - l) / 15.0f, (4.0f * l - k) / 15.0f, 0.0f};
    int j = min(2, int(3.0f * u));
    float v = u * 3.0f - j;
    float w = 1.0f - v;
    return w * q[j] + v * q[j + 1] + ((w * w * w - w) * curvature[j] + (v * v * v - v) * curvature[j + 1]) / 6.0f;
}

// Each ribbon record packs 14 floats:
// [0..3] knots, [4] w0, [5] w1, [6] center, [7] spread, [8] alpha, [9] asymLeft, [10] asymRight, [11..13] rgb.
[[ stitchable ]] half4 homeRibbons(float2 position, half4 source, float4 bounds, float vertical,
                                   const device float *base, int baseCount,
                                   const device float *ribbons, int ribbonCount) {
    float2 uv = saturate((position - bounds.xy) / max(bounds.zw, float2(1.0f)));
    float u = vertical > 0.5f ? uv.y : uv.x;
    float coord = vertical > 0.5f ? uv.x : uv.y;

    float3 topColor = float3(base[0], base[1], base[2]);
    float3 botColor = baseCount >= 6 ? float3(base[3], base[4], base[5]) : topColor;
    float3 color = mix(topColor, botColor, uv.y);

    int count = ribbonCount / 14;
    for (int i = 0; i < count; ++i) {
        const device float *q = ribbons + 14 * i;
        float du = (u - q[6]) / max(q[7], 0.0001f);
        float longEnv = q[8] * exp(-0.5f * du * du);
        if (longEnv < 0.0004f) continue;

        float pos = centerline(q, u);
        float invW = 1.0f / max(mix(q[4], q[5], u), 0.001f);
        float d = (coord - pos) * invW * (coord < pos ? q[9] : q[10]);
        float a = saturate(longEnv * exp(-0.5f * d * d));
        color = mix(color, float3(q[11], q[12], q[13]), a);
    }
    return half4(half3(saturate(color)), 1.0h) * source.a;
}
