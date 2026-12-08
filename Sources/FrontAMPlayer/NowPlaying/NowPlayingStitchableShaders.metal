#include <metal_stdlib>
using namespace metal;

[[stitchable]] half4 lyricsViewportFade(
    float2 position,
    half4 color,
    float4 viewportMap,
    float2 bottomEdge
) {
    float viewportY = viewportMap.x + position.y * viewportMap.y;
    float topStart = viewportMap.z;
    float topEnd = viewportMap.w;
    if (viewportY <= topStart || viewportY >= bottomEdge.y) {
        return half4(0.0h);
    }
    float topAlpha = topEnd > topStart ? smoothstep(topStart, topEnd, viewportY) : 1.0f;
    float bottomAlpha = bottomEdge.y > bottomEdge.x ? 1.0f - smoothstep(bottomEdge.x, bottomEdge.y, viewportY) : 1.0f;
    return color * half(min(topAlpha, bottomAlpha));
}

[[stitchable]] half4 trackSwipeHorizontalFade(
    float2 position,
    half4 color,
    float4 edgeBounds,
    float rightEnd
) {
    float x = position.x + edgeBounds.x;
    if (x <= edgeBounds.y || x >= rightEnd) {
        return half4(0.0h);
    }
    float leadSpan = edgeBounds.z - edgeBounds.y;
    float trailSpan = rightEnd - edgeBounds.w;
    float leadAlpha = leadSpan > 0.0f ? clamp((x - edgeBounds.y) / leadSpan, 0.0f, 1.0f) : 1.0f;
    float trailAlpha = trailSpan > 0.0f ? clamp((rightEnd - x) / trailSpan, 0.0f, 1.0f) : 1.0f;
    return color * half(min(leadAlpha, trailAlpha));
}

[[stitchable]] half4 immersiveBottomFade(
    float2 position,
    half4 color,
    float height,
    float strength
) {
    if (strength <= 0.0005f || height <= 0.5f) {
        return color;
    }
    float v = clamp(position.y / height, 0.0f, 1.0f);
    if (v <= 0.68f) {
        return color;
    }
    float t = clamp((v - 0.68f) / 0.32f, 0.0f, 1.0f);
    float u = pow(t, 1.18f);
    float fade = u * u * (3.0f - 2.0f * u);
    float alpha = 1.0f - fade * clamp(strength, 0.0f, 1.0f);
    return color * half(alpha);
}

[[stitchable]] half4 immersiveHorizontalFade(
    float2 position,
    half4 color,
    float width,
    float leadingFraction,
    float trailingFraction
) {
    if (width <= 0.5f || (leadingFraction <= 0.0005f && trailingFraction <= 0.0005f)) {
        return color;
    }
    float u = clamp(position.x / width, 0.0f, 1.0f);
    float alpha = 1.0f;
    if (leadingFraction > 0.0005f && u < leadingFraction) {
        float t = clamp((leadingFraction - u) / leadingFraction, 0.0f, 1.0f);
        float e = pow(t, 1.18f);
        alpha = min(alpha, 1.0f - e * e * (3.0f - 2.0f * e));
    }
    float trailStart = 1.0f - trailingFraction;
    if (trailingFraction > 0.0005f && u > trailStart) {
        float t = clamp((u - trailStart) / trailingFraction, 0.0f, 1.0f);
        float e = pow(t, 1.18f);
        alpha = min(alpha, 1.0f - e * e * (3.0f - 2.0f * e));
    }
    return color * half(alpha);
}
