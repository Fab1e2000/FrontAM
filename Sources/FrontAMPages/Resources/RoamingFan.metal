#include <metal_stdlib>
using namespace metal;

// Each fan has five gradient leaves, ordered from the centre out.
constant uint fanInks[2][5][2] = {
    {{0x399d89,0x2c69b2}, {0x219779,0x2862ae}, {0x2e1979,0x2b4ca4}, {0x2b51aa,0x2e267e}, {0x502695,0x30136c}},
    {{0x55269a,0x2b1267}, {0x421698,0x2955b4}, {0x301980,0x2a58b0}, {0x1f977c,0x2864aa}, {0x399b85,0x2d6cad}}
};
constant float fanAngles[5] = {45, 55, 69.5, 82, 90};

static float3 rgb(uint hex) {
    return float3((hex >> 16) & 255, (hex >> 8) & 255, hex & 255) / 255.;
}

static float3 leafColor(int palette, int layer, float x, float time) {
    float weight = .5 - .48 * cos(2 * M_PI_F * (1.1 * x - time / 2.765) + layer * .87);
    return mix(rgb(fanInks[palette][layer][0]), rgb(fanInks[palette][layer][1]), weight);
}

static float coverage(float angle, float2 fromTip) {
    if (angle <= 0) return 0;
    if (angle >= 90) return 1;
    float radians = angle * M_PI_F / 180.;
    float edge = fromTip.x * sin(radians) - fromTip.y * cos(radians);
    float aa = max(fwidth(edge), .0001f);
    return smoothstep(-aa * .5, aa * .5, edge);
}

[[ stitchable ]] half4 roamingFan(float2 position, half4 source, float4 bounds, float time) {
    float2 uv = saturate((position - bounds.xy) / bounds.zw);
    float2 fromTip = float2(1 - uv.x, abs(2 * uv.y - 1));
    int side = time >= 5.53 ? 1 : 0;
    float t = time - side * 5.53;
    float3 color = leafColor(1-side, 0, uv.x, time);
    float close = smoothstep(3.26, 3.78, t);
    for (int i = 4; i >= 0; --i) {
        float fold = smoothstep(2.26 + i * .09, 3.04 + i * .11, t);
        float angle = mix(fanAngles[i], 45.f, fold) * (1 - close);
        color = mix(color, leafColor(side, i, uv.x, time), coverage(angle, fromTip));
    }
    for (int i = 1; i < 5; ++i) {
        float settle = smoothstep(3.37 + i * .10, 4.99 + i * .07, t);
        float angle = mix(90.f, fanAngles[i-1], settle);
        color = mix(color, leafColor(1-side, i, uv.x, time), 1 - coverage(angle, fromTip));
    }
    return half4(half3(color), 1) * source.a;
}
