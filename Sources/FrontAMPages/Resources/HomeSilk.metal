// Featured home backdrop shaders adapted from paper-design/shaders
// (mesh-gradient.frag, swirl.frag, neuro-noise.frag, liquid-metal.frag, grain-gradient.frag)
// and AndreFrelicot/paper-shaders-swift (MeshGradient.swift, Swirl.swift, NeuroNoise.swift,
// LiquidMetal.swift, GrainGradient.swift), licensed under Apache-2.0.
#include <metal_stdlib>
using namespace metal;

struct HomeMeshUniforms {
    float2 resolution;
    float pixelRatio;
    float time;
    float distortion;
    float swirl;
    float grainMixer;
    float grainOverlay;
    float scale;
    float rotation;
    int colorCount;
    int styleIndex;
    float4 darkBase;
    float4 colors[4];
};

struct HomeMeshVertexOut {
    float4 position [[position]];
    float2 ndcPos;
    float2 objectUV;
};

constant float kMeshPi = 3.14159265358979323846f;
constant float kMeshTwoPi = 6.28318530717958647692f;

constant float2 kFullscreenPositions[4] = {
    float2(-1.0f, -1.0f),
    float2( 1.0f, -1.0f),
    float2(-1.0f,  1.0f),
    float2( 1.0f,  1.0f)
};

static inline float2 glslMod(float2 x, float y) {
    return x - y * floor(x / y);
}

static inline float3 glslMod(float3 x, float y) {
    return x - y * floor(x / y);
}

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

static inline float3 meshPermute(float3 x) {
    return glslMod(((x * 34.0f) + 1.0f) * x, 289.0f);
}

static inline float meshSnoise(float2 v) {
    const float4 C = float4(
        0.211324865405187f,
        0.366025403784439f,
        -0.577350269189626f,
        0.024390243902439f
    );
    float2 i = floor(v + dot(v, C.yy));
    float2 x0 = v - i + dot(i, C.xx);
    float2 i1 = (x0.x > x0.y) ? float2(1.0f, 0.0f) : float2(0.0f, 1.0f);
    float4 x12 = x0.xyxy + C.xxzz;
    x12.xy -= i1;
    i = glslMod(i, 289.0f);
    float3 p = meshPermute(
        meshPermute(i.y + float3(0.0f, i1.y, 1.0f))
        + i.x + float3(0.0f, i1.x, 1.0f)
    );
    float3 m = max(
        0.5f - float3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)),
        0.0f
    );
    m = m * m;
    m = m * m;
    float3 x = 2.0f * fract(p * C.www) - 1.0f;
    float3 h = abs(x) - 0.5f;
    float3 ox = floor(x + 0.5f);
    float3 a0 = x - ox;
    m *= 1.79284291400159f - 0.85373472095314f * (a0 * a0 + h * h);
    float3 g;
    g.x = a0.x * x0.x + h.x * x0.y;
    g.yz = a0.yz * x12.xz + h.yz * x12.yw;
    return 130.0f * dot(m, g);
}

static inline float meshDither(float2 fragCoordGL) {
    return (1.0f / 256.0f) * (
        fract(sin(dot(0.014f * fragCoordGL, float2(12.9898f, 78.233f))) * 43758.5453123f) - 0.5f
    );
}

static inline float2 meshColorPosition(int i, float t) {
    float a = float(i) * 0.37f;
    float b = 0.6f + fract(float(i) / 3.0f) * 0.9f;
    float c = 0.8f + fract(float(i + 1) / 4.0f);

    float x = sin(t * b + a);
    float y = cos(t * c + a * 1.5f);

    return 0.5f + 0.5f * float2(x, y);
}

// MARK: - Style 0: Mesh Gradient (流体网格)

static inline float3 evalMeshGradient(
    float2 objectUV,
    float time,
    float distortion,
    float swirl,
    float grainMixer,
    float grainOverlay,
    int colorCount,
    float4 c0,
    float4 c1,
    float4 c2,
    float4 c3
) {
    float2 uv = objectUV + 0.5f;
    float2 grainUV = uv * 1000.0f;

    float mixerGrain = 0.0f;
    if (grainMixer > 0.0001f) {
        float grain = meshValueNoise(grainUV);
        mixerGrain = 0.4f * grainMixer * (grain - 0.5f);
    }

    constexpr float firstFrameOffset = 41.5f;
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
    int count = min(max(colorCount, 1), 4);

    for (int i = 0; i < count; i++) {
        float2 pos = meshColorPosition(i, t) + mixerGrain;
        float4 stop = stops[i];
        float dist = pow(length(uvRotated - pos), 3.5f);
        float weight = 1.0f / (dist + 1e-3f);
        color += (stop.rgb * stop.a) * weight;
        totalWeight += weight;
    }

    color /= max(1e-4f, totalWeight);

    if (grainOverlay > 0.0001f) {
        float overlay = meshValueNoise(meshRotate(grainUV, 1.0f) + float2(3.0f));
        overlay = mix(overlay, meshValueNoise(meshRotate(grainUV, 2.0f) + float2(-1.0f)), 0.5f);
        overlay = pow(overlay, 1.3f);

        float overlayV = overlay * 2.0f - 1.0f;
        float3 overlayColor = float3(step(0.0f, overlayV));
        float overlayStrength = pow(grainOverlay * abs(overlayV), 0.8f);
        color = mix(color, overlayColor, 0.35f * overlayStrength);
    }

    return saturate(color);
}

// MARK: - Style 1: Swirl (旋转光带)

static inline float3 evalSwirl(
    float2 objectUV,
    float2 fragCoordGL,
    float time,
    float3 darkBase,
    float3 c0,
    float3 c1,
    float3 c2
) {
    float2 shapeUV = objectUV;
    float l = max(1e-4f, length(shapeUV));
    float t = time;

    constexpr float bandCount = 4.0f;
    constexpr float twistParam = 0.25f;
    constexpr float centerParam = 0.20f;
    constexpr float proportion = 0.52f;
    constexpr float softness = 0.35f;
    constexpr float noiseAmp = 0.22f;
    constexpr float noiseFreq = 0.38f;
    constexpr float colorsCount = 3.0f;

    float angle = bandCount * atan2(shapeUV.y, shapeUV.x) + t;
    float angleNorm = angle / kMeshTwoPi;

    float twist = 3.0f * twistParam;
    float offset = pow(l, -twist) + angleNorm;

    float shape = fract(offset);
    shape = 1.0f - abs(2.0f * shape - 1.0f);
    shape += noiseAmp * meshSnoise(15.0f * (noiseFreq * noiseFreq) * shapeUV);

    float mid = smoothstep(0.2f, 0.2f + 0.8f * centerParam, pow(l, twist));
    shape = mix(0.0f, shape, mid);

    float exponent = mix(0.25f, 1.0f, proportion * 2.0f);
    exponent = mix(exponent, 10.0f, max(0.0f, proportion * 2.0f - 1.0f));
    shape = pow(max(shape, 0.0f), exponent);

    float mixer = shape * colorsCount;
    float3 stops[3] = {c0, c1, c2};
    float3 gradient = stops[0];
    float outerShape = 0.0f;

    for (int i = 1; i <= 3; i++) {
        float m = clamp(mixer - float(i - 1), 0.0f, 1.0f);
        float aa = fwidth(m);
        m = smoothstep(0.5f - 0.5f * softness - aa, 0.5f + 0.5f * softness + aa, m);
        if (i == 1) {
            outerShape = m;
        }
        gradient = mix(gradient, stops[i - 1], m);
    }

    float midAA = 0.1f * fwidth(pow(l, -twist));
    float outerMid = smoothstep(0.2f, 0.2f + midAA, pow(l, twist));
    outerShape = mix(0.0f, outerShape, outerMid);

    float3 color = gradient * outerShape + darkBase * (1.0f - outerShape);
    color += meshDither(fragCoordGL);
    return saturate(color);
}

// MARK: - Style 2: Neuro Noise (丝缕光网)

static inline float neuroShape(float2 uv, float t) {
    float2 sineAcc = float2(0.0f);
    float2 res = float2(0.0f);
    float scale = 8.0f;

    for (int j = 0; j < 15; j++) {
        uv = meshRotate(uv, 1.0f);
        sineAcc = meshRotate(sineAcc, 1.0f);
        float2 layer = uv * scale + float(j) + sineAcc - t;
        sineAcc += sin(layer);
        res += (0.5f + 0.5f * cos(layer)) / scale;
        scale *= 1.2f;
    }
    return res.x + res.y;
}

static inline float3 evalNeuroNoise(
    float2 patternUV,
    float2 fragCoordGL,
    float time,
    float3 darkBase,
    float3 colorMid,
    float3 colorFront
) {
    float2 shapeUV = patternUV * 0.13f;
    float t = 0.5f * time;

    constexpr float brightness = 0.08f;
    constexpr float contrast = 0.32f;

    float noise = neuroShape(shapeUV, t);
    noise = (1.0f + brightness) * noise * noise;
    noise = pow(max(noise, 0.0f), 0.7f + 6.0f * contrast);
    noise = min(1.4f, noise);

    float blend = smoothstep(0.7f, 1.4f, noise);
    float3 blendFront = mix(colorMid, colorFront, blend);

    float safeNoise = max(noise, 0.0f);
    float3 color = blendFront * safeNoise;
    float opacity = clamp(safeNoise, 0.0f, 1.0f);
    color = color + darkBase * (1.0f - opacity);
    color += meshDither(fragCoordGL);
    return saturate(color);
}

// MARK: - Style 3: Liquid Metal (液态金属)

static inline float lmChannelChange(
    float c1,
    float c2,
    float stripeP,
    float3 w,
    float blur,
    float bump,
    float tint
) {
    float ch = mix(c2, c1, smoothstep(0.0f, 2.0f * blur, stripeP));

    float border = w.x;
    ch = mix(ch, c2, smoothstep(border, border + 2.0f * blur, stripeP));

    border = w.x + 0.4f * (1.0f - bump) * w.y;
    ch = mix(ch, c1, smoothstep(border, border + 2.0f * blur, stripeP));

    border = w.x + 0.5f * (1.0f - bump) * w.y;
    ch = mix(ch, c2, smoothstep(border, border + 2.0f * blur, stripeP));

    border = w.x + w.y;
    ch = mix(ch, c1, smoothstep(border, border + 2.0f * blur, stripeP));

    float gradientT = (stripeP - w.x - w.y) / max(w.z, 1e-4f);
    float gradient = mix(c1, c2, smoothstep(0.0f, 1.0f, gradientT));
    ch = mix(ch, gradient, smoothstep(border, border + 0.5f * blur, stripeP));

    ch = 1.0f - min(1.0f, (1.0f - ch) / max(tint, 0.0001f));
    return ch;
}

static inline float3 evalLiquidMetal(
    float2 objectUV,
    float2 responsiveUV,
    float2 responsiveBoxGivenSize,
    float2 fragCoordGL,
    float time,
    float3 darkBase,
    float3 colorTint
) {
    constexpr float firstFrameOffset = 2.8f;
    constexpr float softness = 0.16f;
    constexpr float repetition = 2.2f;
    constexpr float shiftRed = 0.35f;
    constexpr float shiftBlue = 0.35f;
    constexpr float distortion = 0.10f;
    constexpr float contourParam = 0.40f;

    float t = 0.3f * (time + firstFrameOffset);

    // Initial uv before shape=none remapping (angle = 70° gives 0° rotation)
    float2 uv = objectUV + 0.5f;
    uv.y = 1.0f - uv.y;
    float2 rotatedUV = uv;

    float2 borderUV = responsiveUV + 0.5f;
    float ratio = responsiveBoxGivenSize.x / max(responsiveBoxGivenSize.y, 1.0f);
    float2 mask = min(borderUV, 1.0f - borderUV);
    float2 pixelThickness = min(250.0f / max(responsiveBoxGivenSize, float2(1.0f)), float2(0.5f));
    float maskX = pow(smoothstep(0.0f, pixelThickness.x, mask.x), 0.25f);
    float maskY = pow(smoothstep(0.0f, pixelThickness.y, mask.y), 0.25f);
    float edge = clamp(1.0f - maskX * maskY, 0.0f, 1.0f);

    uv = responsiveUV;
    if (ratio > 1.0f) {
        uv.y /= ratio;
    } else {
        uv.x *= ratio;
    }
    uv += 0.5f;
    uv.y = 1.0f - uv.y;

    float cycleWidth = repetition * 2.0f;
    edge = mix(
        smoothstep(0.9f - 2.0f * fwidth(edge), 0.9f, edge),
        edge,
        smoothstep(0.0f, 0.4f, contourParam)
    );

    float opacity = 1.0f - smoothstep(0.9f - 2.0f * fwidth(edge), 0.9f, edge);
    edge = 1.2f * edge;

    float diagBLtoTR = rotatedUV.x - rotatedUV.y;
    float diagTLtoBR = rotatedUV.x + rotatedUV.y;

    float3 color1 = float3(0.98f, 0.98f, 1.0f);
    float3 color2 = float3(0.1f, 0.1f, 0.1f + 0.1f * smoothstep(0.7f, 1.3f, diagTLtoBR));

    float2 gradUV = uv - 0.5f;
    float dist = length(gradUV + float2(0.0f, 0.2f * diagBLtoTR));
    gradUV = meshRotate(gradUV, (0.25f - 0.2f * diagBLtoTR) * kMeshPi);
    float direction = gradUV.x;

    float bump = 1.0f - pow(max(1.8f * dist, 0.0f), 1.2f);
    float uvYClamped = max(uv.y, 0.0f);
    bump *= pow(uvYClamped, 0.3f);

    float thinStrip1Ratio = 0.12f / cycleWidth * (1.0f - 0.4f * bump);
    float thinStrip2Ratio = 0.07f / cycleWidth * (1.0f + 0.4f * bump);
    float wideStripRatio = 1.0f - thinStrip1Ratio - thinStrip2Ratio;

    float thinStrip1Width = cycleWidth * thinStrip1Ratio;
    float thinStrip2Width = cycleWidth * thinStrip2Ratio;

    float noise = meshSnoise(uv - t);
    edge += (1.0f - edge) * distortion * noise;

    direction += diagBLtoTR;
    float edgeSmooth = smoothstep(0.0f, 1.0f, edge);
    direction -= 2.0f * noise * diagBLtoTR * (edgeSmooth * (1.0f - edgeSmooth));
    direction *= mix(1.0f, 1.0f - edge, smoothstep(0.5f, 1.0f, contourParam));
    direction -= 1.7f * edge * smoothstep(0.5f, 1.0f, contourParam);
    direction += 0.2f * pow(contourParam, 4.0f) * (1.0f - edgeSmooth);

    bump *= clamp(pow(uvYClamped, 0.1f), 0.3f, 1.0f);
    direction *= (0.1f + (1.1f - edge) * bump);

    direction *= (0.4f + 0.6f * (1.0f - smoothstep(0.5f, 1.0f, edge)));
    direction += 0.18f * (smoothstep(0.1f, 0.2f, uv.y) * (1.0f - smoothstep(0.2f, 0.4f, uv.y)));
    direction += 0.03f * (smoothstep(0.1f, 0.2f, 1.0f - uv.y) * (1.0f - smoothstep(0.2f, 0.4f, 1.0f - uv.y)));

    direction *= (0.5f + 0.5f * uv.y * uv.y);
    direction *= cycleWidth;
    direction -= t;

    float colorDispersion = clamp(1.0f - bump, 0.0f, 1.0f);
    float dispersionRed = colorDispersion;
    dispersionRed += 0.03f * bump * noise;
    dispersionRed += 5.0f * (smoothstep(-0.1f, 0.2f, uv.y) * (1.0f - smoothstep(0.1f, 0.5f, uv.y)))
        * (smoothstep(0.4f, 0.6f, bump) * (1.0f - smoothstep(0.4f, 1.0f, bump)));
    dispersionRed -= diagBLtoTR;

    float dispersionBlue = colorDispersion * 1.3f;
    dispersionBlue += (smoothstep(0.0f, 0.4f, uv.y) * (1.0f - smoothstep(0.1f, 0.8f, uv.y)))
        * (smoothstep(0.4f, 0.6f, bump) * (1.0f - smoothstep(0.4f, 0.8f, bump)));
    dispersionBlue -= 0.2f * edge;

    dispersionRed *= (shiftRed / 20.0f);
    dispersionBlue *= (shiftBlue / 20.0f);

    float blur = softness / 15.0f;
    float3 w = float3(
        thinStrip1Width,
        thinStrip2Width - 0.02f * smoothstep(0.0f, 1.0f, edge + bump),
        wideStripRatio
    );

    float stripeR = fract(direction + dispersionRed);
    float r = lmChannelChange(color1.r, color2.r, stripeR, w, blur + fwidth(stripeR), bump, colorTint.r);
    float stripeG = fract(direction);
    float g = lmChannelChange(color1.g, color2.g, stripeG, w, blur + fwidth(stripeG), bump, colorTint.g);
    float stripeB = fract(direction - dispersionBlue);
    float b = lmChannelChange(color1.b, color2.b, stripeB, w, blur + fwidth(stripeB), bump, colorTint.b);

    float3 color = float3(r, g, b) * opacity + darkBase * (1.0f - opacity);
    color += meshDither(fragCoordGL);
    return saturate(color);
}

// MARK: - Style 4: Grain Gradient · Corners (四角柔光)

static inline float ggTiledValueNoise(float2 st) {
    float2 i = floor(st);
    float2 f = fract(st);
    float a = meshHash21(glslMod(i, 100.0f));
    float b = meshHash21(glslMod(i + float2(1.0f, 0.0f), 100.0f));
    float c = meshHash21(glslMod(i + float2(0.0f, 1.0f), 100.0f));
    float d = meshHash21(glslMod(i + float2(1.0f, 1.0f), 100.0f));
    float2 u = f * f * (3.0f - 2.0f * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float4 ggFbm(float2 n0, float2 n1, float2 n2, float2 n3) {
    float amplitude = 0.2f;
    float4 total = float4(0.0f);
    for (int i = 0; i < 3; i++) {
        n0 = meshRotate(n0, 0.3f);
        n1 = meshRotate(n1, 0.3f);
        n2 = meshRotate(n2, 0.3f);
        n3 = meshRotate(n3, 0.3f);
        total.x += ggTiledValueNoise(n0) * amplitude;
        total.y += ggTiledValueNoise(n1) * amplitude;
        total.z += ggTiledValueNoise(n2) * amplitude;
        total.z += ggTiledValueNoise(n3) * amplitude;
        n0 *= 1.99f;
        n1 *= 1.99f;
        n2 *= 1.99f;
        n3 *= 1.99f;
        amplitude *= 0.6f;
    }
    return total;
}

static inline float3 evalGrainCorners(
    float2 objectUV,
    float2 objectBoxSize,
    float time,
    float3 darkBase,
    float3 c0,
    float3 c1,
    float3 c2,
    float3 c3
) {
    constexpr float firstFrameOffset = 7.0f;
    constexpr float softness = 0.65f;
    constexpr float intensity = 0.68f;
    constexpr float noiseParam = 0.22f;
    constexpr float colorsCount = 4.0f;

    float t = 0.1f * (time + firstFrameOffset);
    float2 shapeUV = objectUV;
    float2 grainUV = shapeUV * objectBoxSize * 0.7f;

    float2 sUV = shapeUV * 0.6f;
    float2 outer = float2(0.5f);

    float2 bl = smoothstep(
        float2(0.0f),
        outer,
        sUV + float2(0.1f + 0.1f * sin(3.0f * t), 0.2f - 0.1f * sin(5.25f * t))
    );
    float2 tr = smoothstep(float2(0.0f), outer, 1.0f - sUV);
    float shape = 1.0f - bl.x * bl.y * tr.x * tr.y;

    sUV = -sUV;
    bl = smoothstep(
        float2(0.0f),
        outer,
        sUV + float2(0.1f + 0.1f * sin(3.0f * t), 0.2f - 0.1f * cos(5.25f * t))
    );
    tr = smoothstep(float2(0.0f), outer, 1.0f - sUV);
    shape -= bl.x * bl.y * tr.x * tr.y;
    shape = 1.0f - smoothstep(0.0f, 1.0f, shape);

    float baseNoise = meshSnoise(grainUV * 0.5f);
    float4 fbmVals = ggFbm(
        0.002f * grainUV + 10.0f,
        0.003f * grainUV,
        0.001f * grainUV,
        meshRotate(0.4f * grainUV, 2.0f)
    );
    float grainDist = baseNoise * meshSnoise(grainUV * 0.2f) - fbmVals.x - fbmVals.y;
    float rawNoise = 0.75f * baseNoise - fbmVals.w - fbmVals.z;
    float grainNoise = clamp(rawNoise, 0.0f, 1.0f);

    shape += (intensity * 2.0f / colorsCount) * (grainDist + 0.5f);
    shape += (noiseParam * 10.0f / colorsCount) * grainNoise;

    float aa = fwidth(shape);
    shape = clamp(shape - 0.5f / colorsCount, 0.0f, 1.0f);
    float totalShape = smoothstep(0.0f, softness + 2.0f * aa, clamp(shape * colorsCount, 0.0f, 1.0f));
    float mixer = shape * (colorsCount - 1.0f);

    float3 stops[4] = {c0, c1, c2, c3};
    float3 gradient = stops[0];
    for (int i = 1; i <= 3; i++) {
        float localT = clamp(mixer - float(i - 1), 0.0f, 1.0f);
        localT = smoothstep(0.5f - 0.5f * softness - aa, 0.5f + 0.5f * softness + aa, localT);
        gradient = mix(gradient, stops[i], localT);
    }

    float3 color = gradient * totalShape + darkBase * (1.0f - totalShape);
    return saturate(color);
}

// MARK: - Unified Dispatch (MTKView & Stitchable SwiftUI Preview)

static inline float3 evalHomeRibbonStyle(
    int styleIndex,
    float2 ndcPos,
    float2 objectUV,
    float2 pixelRes,
    float pixelRatio,
    float2 fragCoordGL,
    float time,
    float distortion,
    float swirl,
    float grainMixer,
    float grainOverlay,
    int colorCount,
    float4 darkBase,
    float4 c0,
    float4 c1,
    float4 c2,
    float4 c3
) {
    if (styleIndex == 1) {
        return evalSwirl(objectUV, fragCoordGL, time, darkBase.rgb, c0.rgb, c1.rgb, c2.rgb);
    } else if (styleIndex == 2) {
        float2 patternUV = (ndcPos * 0.5f) * (pixelRes / max(pixelRatio, 1.0f)) * 0.01f;
        return evalNeuroNoise(patternUV, fragCoordGL, time, darkBase.rgb, c0.rgb, c3.rgb);
    } else if (styleIndex == 3) {
        float2 responsiveUV = ndcPos * 0.5f;
        return evalLiquidMetal(objectUV, responsiveUV, pixelRes, fragCoordGL, time, darkBase.rgb, c1.rgb);
    } else if (styleIndex == 4) {
        float2 objectBoxSize = float2(max(pixelRes.x, pixelRes.y));
        return evalGrainCorners(objectUV, objectBoxSize, time, darkBase.rgb, c0.rgb, c1.rgb, c2.rgb, c3.rgb);
    }
    return evalMeshGradient(
        objectUV,
        time,
        distortion,
        swirl,
        grainMixer,
        grainOverlay,
        colorCount,
        c0,
        c1,
        c2,
        c3
    );
}

// Single-pass fullscreen quad vertex shader matching PaperShaders cover-fit objectUV
vertex HomeMeshVertexOut homeMeshVertex(
    uint vid [[vertex_id]],
    constant HomeMeshUniforms &u [[buffer(0)]]
) {
    HomeMeshVertexOut out;
    float2 pos = kFullscreenPositions[vid];
    out.position = float4(pos, 0.0f, 1.0f);
    out.ndcPos = pos;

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
    float2 pixelRes = max(u.resolution, float2(1.0f));
    float2 fragCoordGL = float2(in.position.x, pixelRes.y - in.position.y);
    float3 color = evalHomeRibbonStyle(
        u.styleIndex,
        in.ndcPos,
        in.objectUV,
        pixelRes,
        max(u.pixelRatio, 1.0f),
        fragCoordGL,
        u.time,
        u.distortion,
        u.swirl,
        u.grainMixer,
        u.grainOverlay,
        u.colorCount,
        u.darkBase,
        u.colors[0],
        u.colors[1],
        u.colors[2],
        u.colors[3]
    );
    return float4(color, 1.0f);
}

[[ stitchable ]] half4 homeRibbonPreview(
    float2 position,
    half4 source,
    float4 bounds,
    float time,
    float styleRaw,
    float4 darkBase,
    float4 c0,
    float4 c1,
    float4 c2,
    float4 c3
) {
    float2 boundsRes = max(bounds.zw, float2(1.0f));
    float2 localPos = position - bounds.xy;
    float2 norm = saturate(localPos / boundsRes);
    float2 ndcPos = float2(norm.x * 2.0f - 1.0f, 1.0f - norm.y * 2.0f);

    // Normalize preview UVs to the 248pt-wide Home hero card at 2x scale
    // so scaled-down settings tiles match full-size Home hero cards 1:1.
    float2 virtualPoints = float2(248.0f, 248.0f * (boundsRes.y / boundsRes.x));
    constexpr float pixelRatio = 2.0f;
    float2 pixelRes = virtualPoints * pixelRatio;
    float coverBox = max(pixelRes.x, pixelRes.y);
    float2 objectUV = (ndcPos * 0.5f) * (pixelRes / coverBox);
    float2 fragCoordGL = float2(localPos.x, boundsRes.y - localPos.y) * pixelRatio;

    int styleIndex = int(round(styleRaw));
    float3 color = evalHomeRibbonStyle(
        styleIndex,
        ndcPos,
        objectUV,
        pixelRes,
        pixelRatio,
        fragCoordGL,
        time,
        0.62f,
        0.30f,
        0.0f,
        0.0f,
        4,
        darkBase,
        c0,
        c1,
        c2,
        c3
    );
    return half4(half3(color), 1.0h) * source.a;
}
