#include <metal_stdlib>
using namespace metal;

struct ParticleUniforms {
    float time;
    float bass;
    float mid;
    float treble;
    float2 resolution;
    float2 orbitAngles;    // x = yaw, y = pitch (radians)
    float2 touchNDC;       // fingertip in -1...1 NDC
    float touchActive;     // 0...1 repulsion strength
    int formation;         // 0 = Cover Relief, 1 = 3D Planet, 2 = Vinyl Vortex, 3 = Star River
    float density;         // particle size / brightness factor
    float bloom;           // glow intensity
    float speed;           // animation speed
    float hasTexture;      // 1.0 if album texture bound, 0.0 procedural fallback
    float2 stageCenterNDC; // Dynamic center for iPhone Duo outer / split-left / tabletop-top
    float stageScale;      // Dynamic scale for iPhone Duo postures
    float _pad0;
    float4 accentColor;
    float4 secondaryColor;
};

struct BgVertexOut {
    float4 position [[position]];
    float2 uv;
};

struct ParticleVertexOut {
    float4 position [[position]];
    float pointSize [[point_size]];
    float4 color;
};

// MARK: - 1. Deep Obsidian Space Backdrop (MineRadio #05070A minimalism)

float mrHash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vertex BgVertexOut duotoneFullscreenVertex(uint vertexID [[vertex_id]]) {
    float2 pos[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    BgVertexOut out;
    out.position = float4(pos[vertexID], 0.0, 1.0);
    out.uv = pos[vertexID] * 0.5 + 0.5;
    return out;
}

fragment float4 duotoneStageFragment(BgVertexOut in [[stage_in]], constant ParticleUniforms& u [[buffer(0)]]) {
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 p = (in.uv - 0.5) * float2(aspect, 1.0);
    float r = length(p);

    // Authentic MineRadio deep pitch-black architectural obsidian (#030608 -> #080B10)
    float3 deepInk = float3(0.014, 0.018, 0.026);
    float3 subtleCenter = mix(float3(0.025, 0.042, 0.056), u.accentColor.rgb * 0.14, 0.45);
    float3 col = mix(subtleCenter, deepInk, smoothstep(0.0, 0.88, r));

    // Ultra-subtle distant deep-space micro stars (sparse, calm, never noisy)
    float t = u.time * 0.04 * u.speed;
    float2 starUV = (p + float2(t, -t * 0.6)) * 22.0;
    float2 cell = floor(starUV);
    float2 local = fract(starUV) - 0.5;
    float rnd = mrHash21(cell);
    if (rnd > 0.945) {
        float2 off = (float2(mrHash21(cell * 1.7), mrHash21(cell * 2.3)) - 0.5) * 0.55;
        float d = length(local - off);
        float twinkle = 0.45 + 0.55 * sin(u.time * (1.2 + rnd * 2.8) + rnd * 40.0);
        float star = smoothstep(0.11, 0.0, d) * twinkle * 0.42;
        float3 starCol = mix(float3(0.56, 0.91, 1.0), float3(0.96, 0.84, 0.56), fract(rnd * 17.3));
        col += starCol * star;
    }

    // Subtle acoustic breathing floor glow (very restrained, MineRadio #00F5D4 cyan hint)
    float ringGlow = exp(-abs(r - (0.36 + u.bass * 0.04)) * 24.0) * (0.04 + u.bass * 0.06) * u.bloom;
    col += mix(float3(0.0, 0.96, 0.83), u.accentColor.rgb, 0.55) * ringGlow;

    return float4(clamp(col, 0.0, 1.0), 1.0);
}

// MARK: - 2. MineRadio 14,400-Point 3D Cover-to-Particles GPU Engine

float3 mrRotateY(float3 v, float a) {
    float c = cos(a), s = sin(a);
    return float3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c);
}

float3 mrRotateX(float3 v, float a) {
    float c = cos(a), s = sin(a);
    return float3(v.x, v.y * c - v.z * s, v.y * s + v.z * c);
}

vertex ParticleVertexOut mineRadioParticleVertex(
    uint vertexID [[vertex_id]],
    constant ParticleUniforms& u [[buffer(0)]],
    texture2d<float, access::sample> coverTex [[texture(0)]]
) {
    constexpr uint GRID = 120; // 120 x 120 = 14,400 real-time 3D album cover particles
    uint gx = vertexID % GRID;
    uint gy = vertexID / GRID;

    float2 uv = float2(float(gx) / float(GRID - 1), float(gy) / float(GRID - 1));
    float2 centered = (uv - 0.5) * 2.0; // -1...1
    float seed = mrHash21(float2(float(gx), float(gy)) * 0.37);

    constexpr sampler texSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    float3 rgb;
    if (u.hasTexture > 0.5) {
        // Flip Y for UIKit top-left texture origin -> Metal bottom-left clip space
        float2 sampleUV = float2(uv.x, 1.0 - uv.y);
        rgb = coverTex.sample(texSampler, sampleUV).rgb;
    } else {
        // Procedural holographic vinyl/waveform emblem when no track cover is loaded
        float cr = length(centered);
        float ring = smoothstep(0.88, 0.80, cr) * smoothstep(0.24, 0.30, cr);
        float grooves = 0.55 + 0.45 * sin(cr * 46.0);
        float wave = exp(-abs(centered.y - 0.25 * sin(centered.x * 5.0 + u.time)) * 9.0);
        float3 cyan = float3(0.0, 0.96, 0.83);
        float3 champ = float3(0.96, 0.82, 0.54);
        rgb = mix(cyan, champ, uv.x) * ring * grooves * 0.72 + float3(0.95) * wave * 0.75;
    }

    float lum = dot(rgb, float3(0.299, 0.587, 0.114));
    float t = u.time * u.speed;
    float3 pos = float3(0.0);
    float alpha = 1.0;

    if (u.formation == 0) {
        // Formation 0: MineRadio Signature 3D Cover Particle Relief
        float waveZ = sin(centered.x * 4.5 + t * 1.4) * cos(centered.y * 4.5 - t * 1.1) * (0.045 + u.bass * 0.085);
        float depthZ = (lum - 0.35) * 0.52 + waveZ + (seed - 0.5) * 0.025;
        // Organic breathing scatter at outer edges
        float edgeScatter = smoothstep(0.72, 1.32, length(centered)) * (0.04 + u.mid * 0.06);
        float2 drift = float2(sin(t * 1.2 + seed * 18.0), cos(t * 1.1 + seed * 14.0)) * edgeScatter;
        pos = float3(centered.x * 0.76 + drift.x, centered.y * 0.76 + drift.y, depthZ);
        // Hide near-pure-black background dust slightly to keep silhouette razor sharp
        alpha = smoothstep(0.03, 0.16, lum + 0.06);
    } else if (u.formation == 1) {
        // Formation 1: 3D Holographic Cover Planet + Equatorial Audio Ring
        if (seed > 0.86) {
            float angle = uv.x * 6.2831853 + t * 0.45;
            float ringR = 0.92 + (uv.y - 0.5) * 0.24 + u.bass * 0.08;
            pos = float3(cos(angle) * ringR, (seed - 0.93) * 0.35, sin(angle) * ringR);
            rgb = mix(rgb, float3(0.56, 0.91, 1.0), 0.45);
        } else {
            float phi = (uv.y - 0.5) * 3.1415926;
            float theta = uv.x * 6.2831853 + t * 0.28;
            float rad = 0.66 + lum * 0.14 + u.bass * 0.07 * sin(phi * 6.0 + t * 2.0);
            pos = float3(cos(phi) * cos(theta) * rad, sin(phi) * rad, cos(phi) * sin(theta) * rad);
        }
    } else if (u.formation == 2) {
        // Formation 2: 3D Spinning Particle Vinyl Vortex
        float cr = length(centered);
        float ang = atan2(centered.y, centered.x) - t * 0.55 - cr * 0.45;
        float discMask = smoothstep(1.04, 0.96, cr) * smoothstep(0.12, 0.18, cr);
        float grooveLift = sin(cr * 42.0 - t * 3.0) * 0.025 * (0.4 + u.bass);
        pos = float3(cos(ang) * cr * 0.82, sin(ang) * cr * 0.82, (lum - 0.3) * 0.22 + grooveLift);
        alpha = discMask * smoothstep(0.02, 0.14, lum + 0.08);
    } else {
        // Formation 3: MineRadio Sweeping 3D Star River
        float flowX = fract(uv.x + t * 0.055) * 2.4 - 1.2;
        float ribbon = sin(flowX * 2.8 + t * 0.7) * 0.34;
        float spread = (uv.y - 0.5) * (0.68 + u.bass * 0.25);
        float depth = cos(flowX * 2.2 - t * 0.6) * 0.45 + (seed - 0.5) * 0.28;
        pos = float3(flowX, ribbon + spread, depth);
        alpha = 0.85;
    }

    // Fingertip 3D repulsion ripple (just like MineRadio mouseWorld interaction!)
    if (u.touchActive > 0.01) {
        float2 delta = pos.xy - u.touchNDC * 0.85;
        float dist = length(delta);
        float force = exp(-dist * 5.2) * u.touchActive * 0.26;
        float2 pushDir = dist > 0.001 ? (delta / dist) : float2(0.0, 1.0);
        pos.xy += pushDir * force;
        pos.z += force * 1.35;
    }

    // Subtle cinematic breathing camera + user drag 3D orbit rotation
    float yaw = u.orbitAngles.x + sin(t * 0.45) * 0.14;
    float pitch = u.orbitAngles.y + cos(t * 0.38) * 0.09;
    pos = mrRotateY(pos, yaw);
    pos = mrRotateX(pos, pitch);

    // Perspective projection scaled for portrait/landscape + iPhone Duo 3-posture stage centering
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float camZ = 2.45 - u.bass * 0.08;
    float zDist = max(0.65, camZ - pos.z);
    float fovScale = 1.85 * u.stageScale;
    float2 proj;
    if (aspect < 1.0) {
        proj = float2(pos.x * fovScale / zDist, pos.y * fovScale * aspect / zDist);
    } else {
        proj = float2(pos.x * fovScale / (zDist * aspect), pos.y * fovScale / zDist);
    }
    proj += u.stageCenterNDC;

    // Color brilliance boost for luminous OLED particles
    float3 boosted = pow(max(rgb, 0.001), float3(0.88)) * (0.95 + 0.38 * u.bloom + u.treble * 0.18);

    ParticleVertexOut out;
    out.position = float4(proj, clamp((zDist - 0.65) / 4.0, 0.0, 1.0), 1.0);
    float scaleRef = min(u.resolution.x, u.resolution.y) / 1170.0;
    out.pointSize = clamp((4.2 + lum * 4.4 + u.bass * 1.4) * u.density * max(scaleRef, 0.72) * (2.2 / zDist), 2.2, 16.0);
    out.color = float4(clamp(boosted, 0.0, 1.35), clamp(alpha * (0.76 + lum * 0.24), 0.0, 1.0));
    return out;
}

fragment float4 mineRadioParticleFragment(
    ParticleVertexOut in [[stage_in]],
    float2 pointCoord [[point_coord]]
) {
    float2 c = pointCoord - 0.5;
    float r = length(c) * 2.0;
    if (r > 1.0) discard_fragment();

    // Crisp luminous core + soft optical bloom halo
    float core = smoothstep(0.62, 0.0, r);
    float halo = pow(max(0.0, 1.0 - r), 2.2) * 0.55;
    float intensity = core + halo;
    return float4(in.color.rgb * intensity, in.color.a * intensity);
}
