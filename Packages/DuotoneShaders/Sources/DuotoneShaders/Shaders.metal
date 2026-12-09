#include <metal_stdlib>
using namespace metal;

struct StageUniforms {
    float time;
    float bass;
    float mid;
    float treble;
    float2 resolution;
    float2 touchPoint;
    float touchImpulse;
    int mode; // 0 = Aura Mesh, 1 = Ink Ripple, 2 = Stardust Pulse
    float4 color0;
    float4 color1;
    float4 color2;
    float4 color3;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut duotoneFullscreenVertex(uint vertexID [[vertex_id]]) {
    float2 positions[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    VertexOut out;
    out.position = float4(positions[vertexID], 0.0, 1.0);
    out.uv = positions[vertexID] * 0.5 + 0.5;
    return out;
}

// Smooth value noise for organic fluid motion
float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise2D(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    float2x2 rot = float2x2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = rot * p * 2.02;
        a *= 0.5;
    }
    return v;
}

// Mode 0: Aura Glass — luxury slow-breathing 4-color fluid mesh
float3 renderAuraMesh(float2 uv, constant StageUniforms& u) {
    float t = u.time * 0.16;
    float beatLift = u.bass * 0.25 + u.mid * 0.15;

    float2 p0 = float2(0.28 + 0.18 * sin(t * 1.1), 0.30 + 0.16 * cos(t * 0.9));
    float2 p1 = float2(0.74 + 0.16 * cos(t * 0.8), 0.34 + 0.18 * sin(t * 1.2));
    float2 p2 = float2(0.32 + 0.19 * cos(t * 1.3), 0.72 + 0.14 * sin(t * 0.7));
    float2 p3 = float2(0.70 + 0.15 * sin(t * 0.9), 0.74 + 0.16 * cos(t * 1.1));

    float2 warp = float2(
        fbm(uv * 2.2 + float2(t, -t * 0.6)),
        fbm(uv * 2.2 + float2(-t * 0.5, t * 0.8))
    ) - 0.5;
    float2 wuv = uv + warp * (0.24 + beatLift * 0.12);

    float w0 = exp(-3.4 * dot(wuv - p0, wuv - p0));
    float w1 = exp(-3.4 * dot(wuv - p1, wuv - p1));
    float w2 = exp(-3.6 * dot(wuv - p2, wuv - p2));
    float w3 = exp(-3.6 * dot(wuv - p3, wuv - p3));
    float sum = max(w0 + w1 + w2 + w3, 0.001);

    float3 col = (u.color0.rgb * w0 + u.color1.rgb * w1 + u.color2.rgb * w2 + u.color3.rgb * w3) / sum;

    // Velvet obsidian vignette for editorial contrast & crisp typography
    float dist = length(uv - 0.5);
    float vignette = smoothstep(0.95, 0.18, dist);
    float3 obsidian = float3(0.032, 0.032, 0.044);
    col = mix(obsidian, col * (0.68 + beatLift * 0.45), vignette * 0.82);

    // Subtle specular silk sheen
    float sheen = smoothstep(0.62, 0.95, fbm(wuv * 3.8 + t * 0.7));
    col += (u.color0.rgb + float3(0.25)) * sheen * (0.05 + u.treble * 0.08);
    return col;
}

// Mode 1: Ink Ripple — audio-driven obsidian water ripples & luminous caustics
float3 renderInkRipple(float2 uv, constant StageUniforms& u) {
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    float t = u.time;

    float r = length(p);
    float wave1 = sin(r * 22.0 - t * 3.2) * exp(-r * 2.4) * (0.25 + u.bass * 1.15);

    float2 tp = (uv - u.touchPoint) * float2(aspect, 1.0);
    float tr = length(tp);
    float touchWave = sin(tr * 30.0 - t * 6.5) * exp(-tr * 4.2) * u.touchImpulse * 0.9;

    float n = fbm(p * 3.5 + float2(t * 0.14, -t * 0.10));
    float caustic = pow(max(0.0, 1.0 - abs(sin((p.x + n * 0.8 + wave1 * 0.2) * 8.0) * cos((p.y + n * 0.8 + touchWave * 0.2) * 8.0))), 3.5);

    float3 base = float3(0.025, 0.028, 0.038);
    float3 inkCol = mix(u.color0.rgb, u.color1.rgb, smoothstep(-0.4, 0.5, p.x + n * 0.4));
    float3 col = base + inkCol * (0.18 + max(0.0, wave1 + touchWave) * 0.55);
    col += mix(u.color2.rgb, float3(1.0, 0.92, 0.84), 0.45) * caustic * (0.14 + u.mid * 0.35 + u.treble * 0.25);
    return col;
}

// Mode 2: Stardust Pulse — deep velvet cosmos with vocal-reactive particles
float3 renderStardust(float2 uv, constant StageUniforms& u) {
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    float t = u.time * 0.35;

    float3 nebula = renderAuraMesh(uv, u) * 0.55;
    float3 stars = float3(0.0);

    for (int layer = 0; layer < 3; layer++) {
        float scale = 14.0 + float(layer) * 11.0;
        float2 drift = float2(t * (0.12 + float(layer) * 0.06), -t * (0.08 + float(layer) * 0.04));
        float2 gv = fract((p + drift) * scale) - 0.5;
        float2 id = floor((p + drift) * scale);
        float rnd = hash21(id + float(layer) * 37.0);
        if (rnd > 0.72) {
            float2 offset = (float2(hash21(id * 1.7), hash21(id * 2.9)) - 0.5) * 0.65;
            float d = length(gv - offset);
            float twinkle = 0.55 + 0.45 * sin(u.time * (2.0 + rnd * 4.0) + rnd * 31.4);
            float size = (0.018 + 0.025 * u.treble) * (1.0 + u.bass * 0.6);
            float glow = smoothstep(size * 3.5, 0.0, d) * twinkle;
            float3 starTint = mix(float3(1.0, 0.96, 0.90), mix(u.color0.rgb, u.color2.rgb, rnd), 0.5);
            stars += starTint * glow * (0.55 + u.mid * 0.55);
        }
    }

    // Center acoustic halo
    float halo = exp(-abs(length(p) - (0.28 + u.bass * 0.08)) * 16.0);
    float3 haloCol = mix(u.color0.rgb, u.color1.rgb, 0.5 + 0.5 * sin(u.time * 0.8));
    return nebula + stars + haloCol * halo * (0.16 + u.bass * 0.35);
}

fragment float4 duotoneStageFragment(VertexOut in [[stage_in]], constant StageUniforms& u [[buffer(0)]]) {
    float3 rgb;
    if (u.mode == 1) {
        rgb = renderInkRipple(in.uv, u);
    } else if (u.mode == 2) {
        rgb = renderStardust(in.uv, u);
    } else {
        rgb = renderAuraMesh(in.uv, u);
    }

    // Subtle filmic grain to eliminate OLED gradient banding
    float grain = (hash21(in.uv * u.resolution + fract(u.time)) - 0.5) * 0.012;
    rgb = clamp(rgb + grain, 0.0, 1.0);
    return float4(rgb, 1.0);
}
