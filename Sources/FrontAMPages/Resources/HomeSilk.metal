#include <metal_stdlib>
using namespace metal;

struct SilkClothUniforms {
    float time;
    float aspect;
    float amp;
    int mode;
    float layer;
    float _pad0;
    float _pad1;
    float _pad2;
};

struct SilkShadeUniforms {
    float4 params;    // x = sat
    float4 crest;
    float4 mid;
    float4 deep;
    float4 highlight;
};

struct SilkBokehUniforms {
    float2 texel;
    float2 dir;
    float dof;
    int finalPass;
    float _pad0;
    float _pad1;
    float4 veil;
    float4 highlight;
    float4 deep;
};

struct ClothVertexOut {
    float4 position [[position]];
    float3 normal;
    float3 viewDir;
    float depth;
    float height;
};

struct QuadVertexOut {
    float4 position [[position]];
    float2 uv;
};

constant float kSilkTau = 6.28318530718f;

static float3 silkClothPos(float2 uv, float ph, int mode, float layerShift, float uAmp) {
    float th = ph * kSilkTau;
    float amp = uAmp * mix(1.0f, 0.78f, layerShift);

    float x = (uv.x - 0.5f) * 4.20f;
    float y = (uv.y - 0.5f) * 5.10f;
    float z = mix(0.0f, -0.34f, layerShift);

    if (mode == 0) {
        // S1: 垂坠 V 折轻纱
        float phaseOff = layerShift * 1.38f;
        float bow = -0.64f * cos(x * 1.24f + 0.28f + 0.30f * sin(th + phaseOff));
        float p1 = (y - 0.34f - bow) * 2.55f + x * 0.56f + 0.52f * sin(x * 1.45f - th + phaseOff);
        float s1 = sin(p1 - th + phaseOff * 0.45f);
        float c1 = cos(p1 - th + phaseOff * 0.45f);
        x += -0.30f * amp * c1;
        y += -0.40f * amp * c1;
        z +=  0.46f * amp * s1;

        float p2 = -x * 1.92f + y * 2.30f + 0.58f * cos(y * 1.42f + th - phaseOff);
        float s2 = sin(p2 + th + 0.85f + phaseOff);
        float c2 = cos(p2 + th + 0.85f + phaseOff);
        x +=  0.26f * amp * c2;
        y += -0.22f * amp * c2;
        z +=  0.32f * amp * s2;

        float p3 = x * 3.05f - y * 2.45f + 0.38f * sin(x * 1.75f + th);
        x += -0.07f * amp * cos(p3 + th * 2.0f + phaseOff);
        z +=  0.11f * amp * sin(p3 + th * 2.0f + phaseOff);

        z += 0.16f * sin(x * 0.95f - th + phaseOff) * cos(y * 0.85f + th);
    } else if (mode == 1) {
        // S2: 舒展花瓣丝缎
        float phaseOff = layerShift * 1.55f;
        float bow = 0.56f * sin(x * 1.12f - 0.25f + 0.30f * cos(th + phaseOff));
        float p1 = (x * 1.92f - (y - bow) * 1.55f) + 0.58f * sin(y * 1.38f - th + phaseOff);
        x += -0.28f * amp * cos(p1 + th + phaseOff * 0.55f);
        y +=  0.22f * amp * cos(p1 + th + phaseOff * 0.55f);
        z +=  0.44f * amp * sin(p1 + th + phaseOff * 0.55f);

        float p2 = x * 1.35f + y * 2.25f + 0.52f * cos(x * 1.55f + th);
        x += -0.18f * amp * cos(p2 - th + 1.1f + phaseOff);
        y += -0.22f * amp * cos(p2 - th + 1.1f + phaseOff);
        z +=  0.30f * amp * sin(p2 - th + 1.1f + phaseOff);

        z += 0.09f * amp * sin(-x * 3.1f - y * 2.1f + th * 2.0f);
    } else {
        // S3: 流风斜绸
        float phaseOff = layerShift * 1.42f;
        float p1 = x * 2.45f - y * 1.90f + 0.50f * sin(x * 1.35f + y * 1.25f - th + phaseOff);
        x += -0.36f * amp * cos(p1 - th + phaseOff * 0.5f);
        y +=  0.28f * amp * cos(p1 - th + phaseOff * 0.5f);
        z +=  0.44f * amp * sin(p1 - th + phaseOff * 0.5f);

        float p2 = x * 1.45f + y * 2.25f + 0.48f * sin(x * 1.85f - th);
        x += -0.20f * amp * cos(p2 + th + 0.7f + phaseOff);
        y += -0.20f * amp * cos(p2 + th + 0.7f + phaseOff);
        z +=  0.28f * amp * sin(p2 + th + 0.7f + phaseOff);

        z += 0.08f * amp * sin(x * 3.3f - y * 2.7f - th * 2.0f);
    }

    return float3(x, y, z);
}

// Pass 1: 3D multi-layer silk cloth optical thickness accumulation
vertex ClothVertexOut homeSilkClothVertex(
    const device float2 *grid [[buffer(0)]],
    constant SilkClothUniforms &u [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    float2 aGrid = grid[vid];
    float ph = fract(u.time / 8.8f);
    float3 P = silkClothPos(aGrid, ph, u.mode, u.layer, u.amp);

    float e = 0.0055f;
    float3 Pu = silkClothPos(aGrid + float2(e, 0.0f), ph, u.mode, u.layer, u.amp);
    float3 Pv = silkClothPos(aGrid + float2(0.0f, e), ph, u.mode, u.layer, u.amp);
    float3 N = normalize(cross(Pu - P, Pv - P));

    float pitch = 0.56f;
    float cp = cos(pitch);
    float sp = sin(pitch);
    float3 Pr = float3(P.x, P.y * cp - P.z * sp, P.y * sp + P.z * cp);
    float3 Nr = normalize(float3(N.x, N.y * cp - N.z * sp, N.y * sp + N.z * cp));

    float3 camPos = float3(0.0f, -0.10f, 2.55f);
    float3 rel = Pr - camPos;
    float dist = -rel.z;

    float focal = 1.98f;
    float ndcX = (rel.x * focal) / (dist * max(u.aspect, 0.001f));
    float ndcY = (rel.y * focal) / dist;
    float ndcZ = clamp((dist - 2.55f) / 2.6f, -0.98f, 0.98f) * 0.5f + 0.5f;

    ClothVertexOut out;
    out.position = float4(ndcX, ndcY, ndcZ, 1.0f);
    out.normal = Nr;
    out.viewDir = normalize(camPos - Pr);
    out.depth = dist;
    out.height = P.z;
    return out;
}

fragment float4 homeSilkClothFragment(
    ClothVertexOut in [[stage_in]],
    constant SilkClothUniforms &u [[buffer(1)]]
) {
    float3 N = normalize(in.normal);
    float3 V = normalize(in.viewDir);
    if (dot(N, V) < 0.0f) N = -N;

    float ndotv = clamp(dot(N, V), 0.0f, 1.0f);
    float layerW = mix(1.0f, 0.44f, u.layer);

    float invCos = 1.0f / max(ndotv, 0.25f);
    float3 Lkey = normalize(float3(0.35f, 0.62f, 0.70f));
    float ndotl = dot(N, Lkey);
    float shadowBias = mix(1.22f, 0.80f, smoothstep(-0.25f, 0.90f, ndotl));
    float valleyBias = mix(0.88f, 1.18f, clamp(0.45f - in.height * 0.95f, 0.0f, 1.0f));

    float tau = layerW * (0.048f + 0.088f * invCos) * shadowBias * valleyBias;

    float3 H = normalize(Lkey + V);
    float satin = layerW * pow(max(dot(N, H), 0.0f), 4.2f) * 0.34f * pow(ndotv, 0.75f);

    float coc = clamp(abs(in.depth - 2.48f) * 0.85f, 0.0f, 1.0f);
    return float4(tau, satin, coc * layerW * 0.28f, layerW * 0.28f);
}

constant float2 kQuadPositions[4] = {
    float2(-1.0f, -1.0f),
    float2( 1.0f, -1.0f),
    float2(-1.0f,  1.0f),
    float2( 1.0f,  1.0f)
};

constant float2 kQuadUVs[4] = {
    float2(0.0f, 1.0f),
    float2(1.0f, 1.0f),
    float2(0.0f, 0.0f),
    float2(1.0f, 0.0f)
};

constant float kBokehOffs[4] = { 1.407333f, 3.294215f, 5.21f, 7.15f };
constant float kBokehWeights[4] = { 0.296907f, 0.094470f, 0.036f, 0.012f };

// Shared fullscreen quad vertex shader (Metal UV: (0,0) top-left, (1,1) bottom-right)
vertex QuadVertexOut homeSilkQuadVertex(uint vid [[vertex_id]]) {
    QuadVertexOut out;
    out.position = float4(kQuadPositions[vid], 0.0f, 1.0f);
    out.uv = kQuadUVs[vid];
    return out;
}

// Pass 2: Beer-Lambert translucent backlit silk color grading
fragment float4 homeSilkShadeFragment(
    QuadVertexOut in [[stage_in]],
    texture2d<float> accumTex [[texture(0)]],
    constant SilkShadeUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float4 acc = accumTex.sample(s, in.uv);
    float tau = acc.r;
    float satin = acc.g;
    float coc = clamp(acc.b / max(acc.a, 0.05f), 0.0f, 1.0f);

    float density = clamp((tau - 0.175f) * 1.72f * u.params.x, 0.0f, 1.40f);
    float tMid = smoothstep(0.05f, 0.46f, density);
    float tDeep = smoothstep(0.36f, 0.88f, density);

    float3 col = mix(u.crest.rgb, u.mid.rgb, tMid);
    col = mix(col, u.deep.rgb, tDeep);

    float sheen = clamp(satin * 0.88f * (1.0f - tDeep * 0.88f), 0.0f, 0.40f);
    col = mix(col, u.highlight.rgb, sheen);

    return float4(clamp(col, 0.0f, 1.0f), coc);
}

// Pass 3A & 3B: Separable macro depth-of-field bokeh + lower dreamy veil
fragment float4 homeSilkBokehFragment(
    QuadVertexOut in [[stage_in]],
    texture2d<float> srcTex [[texture(0)]],
    constant SilkBokehUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float topDownY = in.uv.y;
    float4 center = srcTex.sample(s, in.uv);

    float spatialBlur = smoothstep(0.28f, 0.92f, topDownY) * 1.25f;
    float baseLens = 0.24f + center.a * 0.45f + spatialBlur;
    float radius = baseLens * 11.0f * u.dof;

    float3 sum = center.rgb * 0.196482f;
    float wSum = 0.196482f;

    for (int i = 0; i < 4; ++i) {
        float2 stepUv = u.dir * u.texel * (kBokehOffs[i] * radius * 0.30f);
        sum += srcTex.sample(s, clamp(in.uv + stepUv, 0.002f, 0.998f)).rgb * kBokehWeights[i];
        sum += srcTex.sample(s, clamp(in.uv - stepUv, 0.002f, 0.998f)).rgb * kBokehWeights[i];
        wSum += kBokehWeights[i] * 2.0f;
    }
    float3 col = sum / wSum;

    if (u.finalPass == 1) {
        float tl = smoothstep(0.56f, 0.0f, length(float2(in.uv.x, topDownY) - float2(0.04f, 0.04f))) * 0.34f;
        col = mix(col, u.deep.rgb, tl);

        float tr = smoothstep(0.52f, 0.0f, length(float2(in.uv.x, topDownY) - float2(0.92f, 0.08f))) * 0.22f;
        col = mix(col, u.highlight.rgb, tr);

        float veilAmt = smoothstep(0.46f, 1.02f, topDownY) * 0.44f;
        col = mix(col, u.veil.rgb, veilAmt);

        float br = smoothstep(0.56f, 0.0f, length(float2(in.uv.x, topDownY) - float2(0.95f, 0.96f))) * 0.22f;
        col = mix(col, u.highlight.rgb, br);

        // Micro-dither to keep gradients velvety smooth
        float n = fract(sin(dot(in.position.xy, float2(12.9898f, 78.233f))) * 43758.5453f);
        col += (n - 0.5f) / 255.0f;
    }

    return float4(clamp(col, 0.0f, 1.0f), u.finalPass == 1 ? 1.0f : center.a);
}
