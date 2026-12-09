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
    int mode; // 0 = Aura Mesh, 1 = Ink Ripple, 2 = Stardust, 3 = Harmonic Wave, 4 = MineRadio 3D Particle Galaxy
    float density;
    float bloom;
    float speed;
    float padding;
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

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float hash11(float n) {
    return fract(sin(n * 127.1 + 311.7) * 43758.5453123);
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
        p = rot * p * 2.03;
        a *= 0.5;
    }
    return v;
}

// Mode 0: Cinematic Aura Glass
float3 renderAuraMesh(float2 uv, constant StageUniforms& u) {
    float t = u.time * 0.22 * u.speed;
    float beat = u.bass * 0.35 + u.mid * 0.22;

    float2 p0 = float2(0.22 + 0.22 * sin(t * 1.15), 0.24 + 0.18 * cos(t * 0.85));
    float2 p1 = float2(0.80 + 0.16 * cos(t * 0.78), 0.30 + 0.20 * sin(t * 1.12));
    float2 p2 = float2(0.26 + 0.20 * cos(t * 1.25), 0.78 + 0.14 * sin(t * 0.72));
    float2 p3 = float2(0.76 + 0.18 * sin(t * 0.92), 0.76 + 0.16 * cos(t * 1.05));

    float2 warp = float2(
        fbm(uv * 2.6 + float2(t * 0.9, -t * 0.5)),
        fbm(uv * 2.6 + float2(-t * 0.45, t * 0.75))
    ) - 0.5;
    float2 wuv = uv + warp * (0.30 + beat * 0.14);

    float3 obsidian = float3(0.020, 0.020, 0.034);
    float o0 = exp(-4.8 * dot(wuv - p0, wuv - p0));
    float o1 = exp(-5.2 * dot(wuv - p1, wuv - p1));
    float o2 = exp(-5.6 * dot(wuv - p2, wuv - p2));
    float o3 = exp(-6.0 * dot(wuv - p3, wuv - p3));

    float3 col = obsidian;
    col += u.color0.rgb * o0 * (0.78 + beat * 0.42) * u.bloom;
    col += u.color1.rgb * o1 * (0.68 + u.mid * 0.35) * u.bloom;
    col += u.color2.rgb * o2 * (0.58 + u.treble * 0.28) * u.bloom;
    col += u.color3.rgb * o3 * 0.46 * u.bloom;

    float ribbonY = 0.56 + 0.16 * sin(uv.x * 3.8 + t * 1.4) + warp.y * 0.22;
    float ribbon = exp(-abs(uv.y - ribbonY) * 10.5);
    float3 champagne = float3(0.98, 0.88, 0.76);
    col += mix(u.color0.rgb, champagne, 0.45) * ribbon * (0.14 + u.treble * 0.22) * u.bloom;

    float vig = smoothstep(1.05, 0.16, length(uv - 0.5));
    return mix(obsidian, col, 0.45 + 0.55 * vig);
}

// Mode 1: Ink Ripple — YinDuo-inspired luminous water caustics
float3 renderInkRipple(float2 uv, constant StageUniforms& u) {
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    float t = u.time * u.speed;

    float r = length(p);
    float wave1 = sin(r * 24.0 - t * 3.4) * exp(-r * 2.2) * (0.28 + u.bass * 1.25);

    float2 tp = (uv - u.touchPoint) * float2(aspect, 1.0);
    float tr = length(tp);
    float touchWave = sin(tr * 32.0 - t * 7.0) * exp(-tr * 3.8) * u.touchImpulse * 1.1;

    float n = fbm(p * 3.8 + float2(t * 0.18, -t * 0.12));
    float caustic = pow(max(0.0, 1.0 - abs(sin((p.x + n * 0.85 + wave1 * 0.22) * 8.5) * cos((p.y + n * 0.85 + touchWave * 0.22) * 8.5))), 3.2);

    float3 base = float3(0.018, 0.022, 0.034);
    float3 inkCol = mix(u.color0.rgb, u.color1.rgb, smoothstep(-0.45, 0.45, p.x + n * 0.45));
    float3 col = base + inkCol * (0.22 + max(0.0, wave1 + touchWave) * 0.65) * u.bloom;
    col += mix(u.color2.rgb, float3(1.0, 0.93, 0.82), 0.52) * caustic * (0.18 + u.mid * 0.42 + u.treble * 0.30) * u.bloom;
    return col;
}

// Mode 2: Stardust Pulse
float3 renderStardust(float2 uv, constant StageUniforms& u) {
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    float t = u.time * 0.38 * u.speed;

    float3 nebula = renderAuraMesh(uv, u) * 0.58;
    float3 stars = float3(0.0);

    for (int layer = 0; layer < 3; layer++) {
        float scale = (11.0 + float(layer) * 9.0) * clamp(u.density, 0.5, 1.6);
        float2 drift = float2(t * (0.10 + float(layer) * 0.05), -t * (0.12 + float(layer) * 0.04));
        float2 gv = fract((p + drift) * scale) - 0.5;
        float2 id = floor((p + drift) * scale);
        float rnd = hash21(id + float(layer) * 37.0);
        if (rnd > 0.66) {
            float2 offset = (float2(hash21(id * 1.7), hash21(id * 2.9)) - 0.5) * 0.65;
            float d = length(gv - offset);
            float twinkle = 0.5 + 0.5 * sin(u.time * (2.2 + rnd * 4.2) + rnd * 31.4);
            float size = (0.020 + 0.028 * u.treble) * (1.0 + u.bass * 0.65);
            float glow = smoothstep(size * 3.8, 0.0, d) * twinkle;
            float3 starTint = mix(float3(1.0, 0.96, 0.88), mix(u.color0.rgb, u.color2.rgb, rnd), 0.48);
            stars += starTint * glow * (0.65 + u.mid * 0.60) * u.bloom;
        }
    }

    float halo = exp(-abs(length(p) - (0.30 + u.bass * 0.09)) * 15.0);
    float3 haloCol = mix(u.color0.rgb, u.color1.rgb, 0.5 + 0.5 * sin(u.time * 0.9));
    return nebula + stars + haloCol * halo * (0.20 + u.bass * 0.42) * u.bloom;
}

// Mode 3: Harmonic Silk Wave
float3 renderHarmonicWave(float2 uv, constant StageUniforms& u) {
    float3 base = renderAuraMesh(uv, u) * 0.52;
    float3 waves = float3(0.0);
    float t = u.time * u.speed;

    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float freq = 2.4 + fi * 0.95;
        float speed = 0.9 + fi * 0.28;
        float amp = (0.055 + 0.045 * u.bass + 0.025 * u.mid) * (1.0 - fi * 0.10);
        float centerY = 0.44 + (fi - 2.0) * 0.055;
        float y = centerY + sin(uv.x * freq + t * speed + fi * 1.3) * amp
                          + cos(uv.x * (freq * 1.8) - t * (speed * 0.7)) * (amp * 0.45);
        float dist = abs(uv.y - y);
        float core = exp(-dist * 52.0);
        float aura = exp(-dist * 11.0) * 0.28;
        float3 tint = (i % 2 == 0)
            ? mix(u.color0.rgb, float3(1.0, 0.90, 0.78), 0.35)
            : mix(u.color1.rgb, u.color2.rgb, 0.4);
        waves += tint * (core * 0.75 + aura) * (0.55 + u.mid * 0.55) * u.bloom;
    }
    return base + waves;
}

// Mode 4: MineRadio-Inspired 3D Perspective Particle Galaxy & Audio-Reactive Vortex
float3 renderParticleGalaxy(float2 uv, constant StageUniforms& u) {
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 p = (uv - 0.5) * float2(aspect, 1.0);
    float t = u.time * 0.42 * u.speed;

    // Deep dark cosmic velvet base + subtle spiral nebula arms
    float3 deepSpace = float3(0.014, 0.016, 0.028);
    float r = length(p);
    float theta = atan2(p.y, p.x);

    // Touch gravity swirl offset
    float2 tp = (uv - u.touchPoint) * float2(aspect, 1.0);
    float swirl = exp(-length(tp) * 4.5) * u.touchImpulse * 1.2;

    float armAngle = theta * 2.0 - r * 5.2 + t * 0.8 + swirl;
    float centerSoft = smoothstep(0.0, 0.18, r);
    float nebulaMask = mix(0.65, 0.5 + 0.5 * sin(armAngle), centerSoft) * exp(-r * 2.0);
    float fbmCloud = fbm(p * 3.2 + float2(t * 0.25, -t * 0.18));
    float3 nebulaColor = mix(u.color0.rgb, u.color2.rgb, smoothstep(0.0, 0.65, r));
    float3 col = deepSpace + nebulaColor * nebulaMask * fbmCloud * (0.50 + u.bass * 0.42) * u.bloom;

    // 4-depth-layer 3D perspective flying star/particle field (MineRadio signature galaxy depth!)
    float3 particles = float3(0.0);
    float3 champagne = float3(1.0, 0.92, 0.80);

    for (int layer = 0; layer < 4; layer++) {
        float fl = float(layer);
        // Z-depth cycling smoothly toward camera
        float z = fract(fl * 0.25 + t * 0.14);
        float scale = mix(18.0, 3.2, z) * clamp(u.density, 0.45, 1.75);
        float fade = smoothstep(0.0, 0.22, z) * smoothstep(1.0, 0.68, z);

        // Rotate each depth plane slightly for organic 3D vortex feel
        float rotA = t * (0.18 + fl * 0.05) + swirl * 0.35;
        float ca = cos(rotA), sa = sin(rotA);
        float2 rp = float2(p.x * ca - p.y * sa, p.x * sa + p.y * ca);

        float2 cell = floor(rp * scale);
        float2 local = fract(rp * scale) - 0.5;
        float rnd = hash21(cell + fl * 91.3);

        if (rnd > (0.72 - 0.14 * clamp(u.density, 0.5, 1.5))) {
            float2 jitter = (float2(hash21(cell * 1.31 + fl), hash21(cell * 2.17 - fl)) - 0.5) * 0.44;
            float d = length(local - jitter);
            // Smooth circular cell boundary window prevents any square tile seam around bright bokeh stars
            float cellMask = smoothstep(0.49, 0.18, length(local));
            float pulse = 0.55 + 0.45 * sin(u.time * (2.5 + rnd * 5.0) + rnd * 24.0);
            float coreSize = (0.036 + 0.042 * u.bass) * (0.65 + 0.55 * z);
            float dotCore = exp(-d / max(coreSize * 0.32, 0.008));
            float dotHalo = exp(-d / max(coreSize * 1.25, 0.018)) * 0.36;

            float3 pTint = mix(
                mix(u.color0.rgb, u.color1.rgb, hash11(rnd * 13.7)),
                champagne,
                0.38 + 0.35 * u.treble
            );
            particles += pTint * (dotCore + dotHalo) * cellMask * fade * pulse * (0.80 + u.mid * 0.55) * u.bloom;
        }
    }

    // Orbiting audio-reactive particle ring around the stage center
    float ringR = 0.34 + 0.065 * u.bass + 0.025 * sin(theta * 6.0 + t * 3.0);
    float ringGlow = exp(-abs(r - ringR) * 26.0) * (0.28 + u.bass * 0.55) * u.bloom;
    float3 ringCol = mix(u.color0.rgb, champagne, 0.42 + 0.25 * sin(theta + t));

    col += particles + ringCol * ringGlow;

    // Subtle dark OLED edges
    float vig = smoothstep(1.15, 0.18, r);
    return mix(deepSpace, col, 0.38 + 0.62 * vig);
}

fragment float4 duotoneStageFragment(VertexOut in [[stage_in]], constant StageUniforms& u [[buffer(0)]]) {
    float3 rgb;
    if (u.mode == 1) {
        rgb = renderInkRipple(in.uv, u);
    } else if (u.mode == 2) {
        rgb = renderStardust(in.uv, u);
    } else if (u.mode == 3) {
        rgb = renderHarmonicWave(in.uv, u);
    } else if (u.mode == 4) {
        rgb = renderParticleGalaxy(in.uv, u);
    } else {
        rgb = renderAuraMesh(in.uv, u);
    }

    float grain = (hash21(in.uv * u.resolution + fract(u.time)) - 0.5) * 0.011;
    rgb = clamp(rgb + grain, 0.0, 1.0);
    return float4(rgb, 1.0);
}
