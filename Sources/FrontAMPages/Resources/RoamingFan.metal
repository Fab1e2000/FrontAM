#include <metal_stdlib>
using namespace metal;

// Authentic Discovery Station dual-ink jewel palette (violet <-> sapphire <-> emerald-jade).
constant uint tidalInks[2][5][2] = {
    {{0x399d89, 0x2c69b2}, {0x219779, 0x2862ae}, {0x2e1979, 0x2b4ca4}, {0x2b51aa, 0x2e267e}, {0x502695, 0x30136c}},
    {{0x55269a, 0x2b1267}, {0x421698, 0x2955b4}, {0x301980, 0x2a58b0}, {0x1f977c, 0x2864aa}, {0x399b85, 0x2d6cad}}
};

constant float tidalRestY[4] = {56.0f, 112.0f, 168.0f, 224.0f};
constant float tidalTilts[4] = {56.0f, -50.0f, 44.0f, -36.0f};

static float3 rgbHex(uint hex) {
    return float3((hex >> 16) & 255, (hex >> 8) & 255, hex & 255) / 255.0f;
}

static float3 leafColor(int palette, int layer, float coord, float time) {
    // 11.06 / 2.765 = 4.0000 exact cosine cycles per full period -> 0.000 seam discontinuity.
    float weight = 0.5f - 0.48f * cos(2.0f * M_PI_F * (1.1f * coord - time / 2.765f) + float(layer) * 0.87f);
    return mix(rgbHex(tidalInks[palette][layer][0]), rgbHex(tidalInks[palette][layer][1]), weight);
}

static float appleGlide(float startT, float endT, float t) {
    float u = saturate((t - startT) / (endT - startT));
    float s3 = u * u * (3.0f - 2.0f * u);
    float s5 = u * u * u * (u * (u * 6.0f - 15.0f) + 10.0f);
    return 0.45f * s3 + 0.55f * s5;
}

static float circleCoverage(float2 p, float2 center, float radius) {
    float dist = length(p - center) - radius;
    float aa = max(fwidth(dist), 0.35f);
    return smoothstep(aa * 0.5f, -aa * 0.5f, dist);
}

// 漫游 · 潮汐折面（原版紫罗兰 ↔ 宝蓝 ↔ 翡翠青）
[[ stitchable ]] half4 roamingFan(float2 position, half4 source, float4 bounds, float time) {
    float2 uv = saturate((position - bounds.xy) / max(bounds.zw, float2(1.0f)));
    // Normalize geometry into reference 248 x 330 hero card coordinates.
    float2 p = float2(uv.x * 248.0f, uv.y * 330.0f);

    // 16-degree full-card aurora flow axis (projects all 4 corners cleanly into [0, 1]).
    const float ux = 0.9612617f; // cos(16 deg)
    const float uy = 0.2756374f; // sin(16 deg)
    const float span = ux * 248.0f + uy * 330.0f;
    float coord = saturate(0.5f + ((p.x - 124.0f) * ux + (p.y - 165.0f) * uy) / span);

    int side = time >= 5.53f ? 1 : 0;
    int other = 1 - side;
    float t = time - float(side) * 5.53f;
    float pol = side == 0 ? 1.0f : -1.0f;
    float nextPol = -pol;
    const float R = 390.0f;

    float3 color = leafColor(side, 4, coord, time);

    for (int i = 0; i < 4; ++i) {
        int lyr = 3 - i;
        float sOut = 1.68f + float(i) * 0.22f;
        float surge = appleGlide(sOut, sOut + 1.72f, t);
        float tiltX = mix(tidalTilts[i] * pol, 0.0f, surge);
        float topY = mix(tidalRestY[i], -80.0f, surge);
        float cov = surge >= 0.9995f ? 1.0f : circleCoverage(p, float2(124.0f + tiltX, topY + R), R);

        float3 planeCol;
        if (i == 3) {
            float ripen = appleGlide(1.95f, 3.98f, t);
            planeCol = mix(leafColor(side, 0, coord, time), leafColor(other, 4, coord, time), ripen);
        } else {
            planeCol = leafColor(side, lyr, coord, time);
        }
        color = mix(color, planeCol, cov);
    }

    for (int i = 0; i < 4; ++i) {
        int lyr = 3 - i;
        float sIn = 2.96f + float(i) * 0.22f;
        if (t <= sIn) continue;
        float crest = appleGlide(sIn, sIn + 1.82f, t);
        if (crest <= 0.0005f) continue;

        float targetTiltX = tidalTilts[i] * nextPol;
        float tiltX = mix(targetTiltX * 1.3f, targetTiltX, crest);
        float topY = mix(344.0f, tidalRestY[i], crest);
        float cov = circleCoverage(p, float2(124.0f + tiltX, topY + R), R);
        color = mix(color, leafColor(other, lyr, coord, time), cov);
    }

    return half4(half3(saturate(color)), 1.0h) * source.a;
}
