#include <metal_stdlib>
using namespace metal;

[[ stitchable ]] half4 neonBreathAura(float2 position, half4 currentColor, float2 size, float time, float intensity) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = (position / safeSize) * 2.0 - 1.0;
    float dist = length(uv);
    float angle = atan2(uv.y, uv.x);

    float breath = 0.5 + 0.5 * sin(time * 1.65);
    float activeBoost = clamp(intensity, 0.0, 1.5);

    // Фирменная палитра: голубой неон -> индиго -> фиолетовый
    float3 cyan = float3(0.22, 0.78, 1.00);
    float3 indigo = float3(0.45, 0.34, 1.00);
    float3 violet = float3(0.72, 0.28, 0.98);

    float swirl = 0.5 + 0.5 * sin(angle * 2.0 + dist * 3.2 - time * 0.95);
    float3 grad = mix(cyan, indigo, swirl);
    grad = mix(grad, violet, 0.38 * (0.5 + 0.5 * cos(angle - time * 0.65)));

    float radius = 0.52 + 0.08 * breath + 0.14 * activeBoost;
    float coreGlow = exp(-pow(dist / max(radius, 0.1), 2.1) * 2.4);

    float ringRadius = 0.62 + 0.045 * breath + 0.06 * activeBoost;
    float ringGlow = exp(-pow((dist - ringRadius) * 8.0, 2.0)) * (0.38 + 0.25 * activeBoost);

    float alpha = clamp(coreGlow * (0.48 + 0.22 * breath + 0.25 * activeBoost) + ringGlow, 0.0, 0.95);
    float3 rgb = grad * (0.90 + 0.30 * breath + 0.20 * activeBoost);

    // Premultiplied alpha для SwiftUI .colorEffect
    return half4(half3(rgb * alpha), half(alpha));
}
