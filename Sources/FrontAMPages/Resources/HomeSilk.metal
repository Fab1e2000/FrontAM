// Mesh gradient shader adapted from paper-design/shaders (mesh-gradient.frag)
// and AndreFrelicot/paper-shaders-swift (MeshGradient.swift), licensed under Apache-2.0.
#include <metal_stdlib>
using namespace metal;

struct HomeMeshUniforms {
    float2 resolution;
    float time;
    float distortion;
    float swirl;
    float grainMixer;
    float grainOverlay;
    float scale;
    float rotation;
    int colorCount;
    float _pad0;
    float _pad1;
    float4 colors[4];
};

struct HomeMeshVertexOut {
    float4 position [[position]];
    float2 objectUV;
};

constant float kMeshPi = 3.14159265358979323846f;

constant float2 kFullscreenPositions[4] = {
    float2(-1.0f, -1.0f),
    float2( 1.0f, -1.0f),
    float2(-1.0f,  1.0f),
    float2( 1.0f,  1.0f)
};

static inline float2 meshRotate(float2 uv, float th) {
    return float2x2(float2(cos(th), sin(th)), float2(-sin(th), cos(th))) * uv;
}

static inline float meshHash21(float2 p) {
    p = fract(p * float2(0.3183099f, 0.3678794f)) + 0.1f;
    p += dot(p, p + 19.19f);
    return fract(p.x * p.y);
}

static inline float meshValueNoise(float2 st) {
    float2 i = floor(st);
    float2 f = fract(st);
    float a = meshHash21(i);
    float b = meshHash21(i + float2(1.0f, 0.0f));
    float c = meshHash21(i + float2(0.0f, 1.0f));
    float d = meshHash21(i + float2(1.0f, 1.0f));
    float2 u = f * f * (3.0f - 2.0f * f);
    float x1 = mix(a, b, u.x);
    float x2 = mix(c, d, u.x);
    return mix(x1, x2, u.y);
}

static inline float2 meshColorPosition(int i, float t) {
    float a = float(i) * 0.37f;
    float b = 0.6f + fract(float(i) / 3.0f) * 0.9f;
    float c = 0.8f + fract(float(i + 1) / 4.0f);

    float x = sin(t * b + a);
    float y = cos(t * c + a * 1.5f);

    return 0.5f + 0.5f * float2(x, y);
}

// Single-pass fullscreen quad vertex shader matching PaperShaders cover-fit objectUV
vertex HomeMeshVertexOut homeMeshVertex(
    uint vid [[vertex_id]],
    constant HomeMeshUniforms &u [[buffer(0)]]
) {
    HomeMeshVertexOut out;
    float2 pos = kFullscreenPositions[vid];
    out.position = float4(pos, 0.0f, 1.0f);

    float2 res = max(u.resolution, float2(1.0f));
    float coverBox = max(res.x, res.y);
    float2 objectWorldScale = res / coverBox;

    float2 objectUV = (pos * 0.5f) * objectWorldScale;
    objectUV /= max(u.scale, 0.001f);
    if (u.rotation != 0.0f) {
        objectUV = meshRotate(objectUV, u.rotation * kMeshPi / 180.0f);
    }
    out.objectUV = objectUV;
    return out;
}

fragment float4 homeMeshFragment(
    HomeMeshVertexOut in [[stage_in]],
    constant HomeMeshUniforms &u [[buffer(0)]]
) {
    float2 uv = in.objectUV + 0.5f;
    float2 grainUV = uv * 1000.0f;

    float mixerGrain = 0.0f;
    if (u.grainMixer > 0.0001f) {
        float grain = meshValueNoise(grainUV);
        mixerGrain = 0.4f * u.grainMixer * (grain - 0.5f);
    }

    constexpr float firstFrameOffset = 41.5f;
    float t = 0.5f * (u.time + firstFrameOffset);

    float radius = smoothstep(0.0f, 1.0f, length(uv - 0.5f));
    float center = 1.0f - radius;
    for (float i = 1.0f; i <= 2.0f; i += 1.0f) {
        uv.x += u.distortion * center / i
            * sin(t + i * 0.4f * smoothstep(0.0f, 1.0f, uv.y))
            * cos(0.2f * t + i * 2.4f * smoothstep(0.0f, 1.0f, uv.y));
        uv.y += u.distortion * center / i
            * cos(t + i * 2.0f * smoothstep(0.0f, 1.0f, uv.x));
    }

    float2 uvRotated = uv - float2(0.5f);
    float angle = 3.0f * u.swirl * radius;
    uvRotated = meshRotate(uvRotated, -angle);
    uvRotated += float2(0.5f);

    float3 color = float3(0.0f);
    float opacity = 0.0f;
    float totalWeight = 0.0f;
    int count = min(max(u.colorCount, 1), 4);

    for (int i = 0; i < count; i++) {
        float2 pos = meshColorPosition(i, t) + mixerGrain;
        float4 stop = u.colors[i];
        float dist = length(uvRotated - pos);
        dist = pow(dist, 3.5f);
        float weight = 1.0f / (dist + 1e-3f);
        color += (stop.rgb * stop.a) * weight;
        opacity += stop.a * weight;
        totalWeight += weight;
    }

    color /= max(1e-4f, totalWeight);
    opacity /= max(1e-4f, totalWeight);

    if (u.grainOverlay > 0.0001f) {
        float grainOverlay = meshValueNoise(meshRotate(grainUV, 1.0f) + float2(3.0f));
        grainOverlay = mix(grainOverlay, meshValueNoise(meshRotate(grainUV, 2.0f) + float2(-1.0f)), 0.5f);
        grainOverlay = pow(grainOverlay, 1.3f);

        float grainOverlayV = grainOverlay * 2.0f - 1.0f;
        float3 grainOverlayColor = float3(step(0.0f, grainOverlayV));
        float grainOverlayStrength = pow(u.grainOverlay * abs(grainOverlayV), 0.8f);
        color = mix(color, grainOverlayColor, 0.35f * grainOverlayStrength);
        opacity += 0.5f * grainOverlayStrength;
    }

    return float4(color, clamp(opacity, 0.0f, 1.0f));
}

[[ stitchable ]] half4 homeMeshPreview(
    float2 position,
    half4 source,
    float4 bounds,
    float time,
    float4 c0,
    float4 c1,
    float4 c2,
    float4 c3
) {
    float2 res = max(bounds.zw, float2(1.0f));
    float2 norm = saturate((position - bounds.xy) / res);
    float2 pos = float2(norm.x * 2.0f - 1.0f, 1.0f - norm.y * 2.0f);
    float coverBox = max(res.x, res.y);
    float2 objectUV = (pos * 0.5f) * (res / coverBox);
    float2 uv = objectUV + 0.5f;

    constexpr float firstFrameOffset = 41.5f;
    constexpr float distortion = 0.62f;
    constexpr float swirl = 0.30f;
    float t = 0.5f * (time + firstFrameOffset);

    float radius = smoothstep(0.0f, 1.0f, length(uv - 0.5f));
    float center = 1.0f - radius;
    for (float i = 1.0f; i <= 2.0f; i += 1.0f) {
        uv.x += distortion * center / i
            * sin(t + i * 0.4f * smoothstep(0.0f, 1.0f, uv.y))
            * cos(0.2f * t + i * 2.4f * smoothstep(0.0f, 1.0f, uv.y));
        uv.y += distortion * center / i
            * cos(t + i * 2.0f * smoothstep(0.0f, 1.0f, uv.x));
    }

    float2 uvRotated = uv - float2(0.5f);
    float angle = 3.0f * swirl * radius;
    uvRotated = meshRotate(uvRotated, -angle);
    uvRotated += float2(0.5f);

    float4 stops[4] = {c0, c1, c2, c3};
    float3 color = float3(0.0f);
    float totalWeight = 0.0f;

    for (int i = 0; i < 4; i++) {
        float2 p = meshColorPosition(i, t);
        float4 stop = stops[i];
        float dist = pow(length(uvRotated - p), 3.5f);
        float weight = 1.0f / (dist + 1e-3f);
        color += stop.rgb * weight;
        totalWeight += weight;
    }

    color /= max(1e-4f, totalWeight);
    return half4(half3(saturate(color)), 1.0h) * source.a;
}
