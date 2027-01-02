#include <metal_stdlib>
using namespace metal;

// Authentic Discovery Station dual-ink jewel palette (violet <-> sapphire <-> emerald-jade).
constant uint tidalInks[2][5][2] = {
    {{0x399d89, 0x2c69b2}, {0x219779, 0x2862ae}, {0x2e1979, 0x2b4ca4}, {0x2b51aa, 0x2e267e}, {0x502695, 0x30136c}},
    {{0x55269a, 0x2b1267}, {0x421698, 0x2955b4}, {0x301980, 0x2a58b0}, {0x1f977c, 0x2864aa}, {0x399b85, 0x2d6cad}}
};

constant float origFanAngles[5] = {45.0f, 55.0f, 69.5f, 82.0f, 90.0f};
constant float asymFanAngles[5] = {23.0f, 36.0f, 50.0f, 66.0f, 90.0f};
constant float tidalRestY[4] = {56.0f, 112.0f, 168.0f, 224.0f};
constant float tidalTilts[4] = {56.0f, -50.0f, 44.0f, -36.0f};
constant float laminarRestW[4] = {0.76f, 0.57f, 0.39f, 0.21f};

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

static float sdfCoverage(float sdf, float px) {
    return smoothstep(px * 0.5f, -px * 0.5f, sdf);
}

static float axisCoord(float2 p, int style) {
    if (style == 0) {
        return saturate(p.x / 248.0f);
    }
    float angleDeg = 16.0f;
    if (style == 2) angleDeg = 18.0f;
    else if (style == 3) angleDeg = 142.0f;
    else if (style == 4) angleDeg = -24.0f;
    else if (style == 5) angleDeg = 164.0f;

    float rad = angleDeg * (M_PI_F / 180.0f);
    float ux = cos(rad);
    float uy = sin(rad);
    float span = fabs(ux) * 248.0f + fabs(uy) * 330.0f;
    return saturate(0.5f + ((p.x - 124.0f) * ux + (p.y - 165.0f) * uy) / max(span, 1.0f));
}

static float fanWedgeCoverage(int style, float2 p, float angleDeg, float px) {
    float rad = angleDeg * (M_PI_F / 180.0f);
    float s = sin(rad);
    float c = cos(rad);
    if (style == 0) {
        float num = fabs(p.y - 165.0f) * (248.0f * c) - (248.0f - p.x) * (165.0f * s);
        float den = length(float2(165.0f * s, 248.0f * c));
        return sdfCoverage(num / max(den, 1e-4f), px);
    } else {
        float num = p.y * (248.0f * c) - (248.0f - p.x) * (330.0f * s);
        float den = length(float2(330.0f * s, 248.0f * c));
        return sdfCoverage(num / max(den, 1e-4f), px);
    }
}

static float laminarPlaneCoverage(int style, float2 p, float w, float px) {
    if (w <= 0.0005f) return 0.0f;
    if (w >= 0.9995f) return 1.0f;
    if (style == 3) {
        const float oy = 330.0f * 0.14f;
        const float maxR = length(float2(248.0f, 330.0f - oy)) + 4.0f;
        return sdfCoverage(length(p - float2(248.0f, oy)) - w * maxR, px);
    }
    if (style == 4) {
        const float invNorm = 1.0f / length(float2(1.0f / 248.0f, 1.0f / 330.0f));
        float sdf = ((p.x / 248.0f) + (p.y / 330.0f) - 2.0f * w) * invNorm;
        return sdfCoverage(sdf, px);
    }
    // style == 5 (SAIL)
    const float R = 275.0f;
    float xLeft = 248.0f - w * 316.0f;
    return sdfCoverage(length(p - float2(xLeft + R, 330.0f * 0.48f)) - R, px);
}

// 漫游 · 6 种动态几何样式（原版紫罗兰 ↔ 宝蓝 ↔ 翡翠青）
[[ stitchable ]] half4 roamingFan(float2 position, half4 source, float4 bounds, float time, float styleIndex) {
    float2 safeSize = max(bounds.zw, float2(1.0f));
    float2 uv = saturate((position - bounds.xy) / safeSize);
    // Normalize geometry into reference 248 x 330 hero card coordinates.
    float2 p = float2(uv.x * 248.0f, uv.y * 330.0f);
    float px = max(max(fwidth(p.x), fwidth(p.y)), 0.35f);

    int style = clamp(int(round(styleIndex)), 0, 5);
    float coord = axisCoord(p, style);

    int side = time >= 5.53f ? 1 : 0;
    int other = 1 - side;
    float t = time - float(side) * 5.53f;

    if (style == 0 || style == 2) {
        float3 color = leafColor(other, 0, coord, time);
        float close = smoothstep(3.26f, 3.78f, t);

        for (int i = 4; i >= 0; --i) {
            float fold = smoothstep(2.26f + float(i) * 0.09f, 3.04f + float(i) * 0.11f, t);
            float baseAngle = style == 0 ? origFanAngles[i] : asymFanAngles[i];
            float minAngle = style == 0 ? origFanAngles[0] : asymFanAngles[0];
            float angle = mix(baseAngle, minAngle, fold) * (1.0f - close);
            if (angle <= 0.02f) continue;
            float cov = angle >= 89.98f ? 1.0f : fanWedgeCoverage(style, p, angle, px);
            color = mix(color, leafColor(side, i, coord, time), cov);
        }

        for (int i = 1; i < 5; ++i) {
            float settle = smoothstep(3.37f + float(i) * 0.10f, 4.99f + float(i) * 0.07f, t);
            float targetAngle = style == 0 ? origFanAngles[i - 1] : asymFanAngles[i - 1];
            float angle = mix(90.0f, targetAngle, settle);
            if (angle >= 89.98f) continue;
            float cov = angle <= 0.02f ? 1.0f : (1.0f - fanWedgeCoverage(style, p, angle, px));
            color = mix(color, leafColor(other, i, coord, time), cov);
        }

        return half4(half3(saturate(color)), 1.0h) * source.a;
    }

    float3 color = leafColor(side, 4, coord, time);

    if (style == 1) {
        float pol = side == 0 ? 1.0f : -1.0f;
        float nextPol = -pol;
        const float R = 390.0f;

        for (int i = 0; i < 4; ++i) {
            int lyr = 3 - i;
            float sOut = 1.68f + float(i) * 0.22f;
            float surge = appleGlide(sOut, sOut + 1.72f, t);
            float tiltX = mix(tidalTilts[i] * pol, 0.0f, surge);
            float topY = mix(tidalRestY[i], -80.0f, surge);
            float cov = surge >= 0.9995f ? 1.0f : sdfCoverage(length(p - float2(124.0f + tiltX, topY + R)) - R, px);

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
            float cov = sdfCoverage(length(p - float2(124.0f + tiltX, topY + R)) - R, px);
            color = mix(color, leafColor(other, lyr, coord, time), cov);
        }

        return half4(half3(saturate(color)), 1.0h) * source.a;
    }

    for (int i = 0; i < 4; ++i) {
        int lyr = 3 - i;
        float sOut = 1.68f + float(i) * 0.22f;
        float surge = appleGlide(sOut, sOut + 1.72f, t);
        float w = mix(laminarRestW[i], 1.0f, surge);
        float cov = laminarPlaneCoverage(style, p, w, px);
        if (cov <= 0.0f) continue;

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
        float w = laminarRestW[i] * crest;
        float cov = laminarPlaneCoverage(style, p, w, px);
        if (cov <= 0.0f) continue;
        color = mix(color, leafColor(other, lyr, coord, time), cov);
    }

    return half4(half3(saturate(color)), 1.0h) * source.a;
}
