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
    int formation;         // 0=CoverParticles, 1=SonicTopography, 2=3DPlanet, 3=VinylVortex, 4=StarRiver, 5=InkRipple
    float density;
    float bloom;
    float speed;
    float hasTexture;
    float2 stageCenterNDC; // Dynamic center inside active iPhone Duo pane
    float stageScale;      // Dynamic scale for active iPhone Duo pane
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

float mrHash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float mrHash11(float n) {
    return fract(sin(n * 127.1 + 311.7) * 43758.5453123);
}

float mrNoise2D(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = mrHash21(i);
    float b = mrHash21(i + float2(1.0, 0.0));
    float c = mrHash21(i + float2(0.0, 1.0));
    float d = mrHash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float mrFbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    float2x2 rot = float2x2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * mrNoise2D(p);
        p = rot * p * 2.02;
        a *= 0.5;
    }
    return v;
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

// MARK: - Rich Atmospheric Backdrop (Star River + Meteors + Ink Ripple + Holographic Acoustic Ring)

fragment float4 duotoneStageFragment(BgVertexOut in [[stage_in]], constant ParticleUniforms& u [[buffer(0)]]) {
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 ndc = in.uv * 2.0 - 1.0;
    // Aspect-invariant normalized coordinates relative to min(width, height) so halo is ALWAYS a balanced circle!
    float2 aspectScale = (aspect < 1.0) ? float2(1.0, 1.0 / max(aspect, 0.01)) : float2(aspect, 1.0);
    float2 rel = (ndc - u.stageCenterNDC) * aspectScale / max(u.stageScale, 0.45);
    float r = length(rel);
    float t = u.time * u.speed;
    float3 deepInk = float3(0.014, 0.018, 0.028);
    // Soft edge fade into deepInk so embedded Metal stage blends seamlessly into surrounding obsidian chrome
    float edgeFadeY = smoothstep(1.0, 0.80, abs(ndc.y));
    float edgeFadeX = smoothstep(1.0, 0.90, abs(ndc.x));
    float edgeFade = edgeFadeY * edgeFadeX;

    // Mode 5: YinDuo-inspired Luminous Ink Ripple & Water Caustics
    if (u.formation == 5) {
        float wave = sin(r * 16.0 - t * 3.2) * exp(-r * 1.4) * (0.28 + u.bass * 1.1);
        float2 tp = (ndc - u.touchNDC) * aspectScale;
        float tw = sin(length(tp) * 24.0 - t * 6.5) * exp(-length(tp) * 2.8) * u.touchActive * 1.2;
        float n = mrFbm(rel * 2.4 + float2(t * 0.14, -t * 0.10));
        float caustic = pow(max(0.0, 1.0 - abs(sin((rel.x + n + wave * 0.25) * 6.0) * cos((rel.y + n + tw * 0.25) * 6.0))), 3.4);
        float3 cyan = float3(0.0, 0.85, 0.88);
        float3 champ = float3(0.96, 0.82, 0.54);
        float3 col = deepInk + mix(cyan, u.accentColor.rgb, 0.45) * (0.14 + max(0.0, wave + tw) * 0.48) * u.bloom * edgeFade;
        col += mix(cyan, champ, 0.45) * caustic * (0.18 + u.mid * 0.36 + u.treble * 0.28) * u.bloom * edgeFade;
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    // Deep MineRadio Pitch-Black Architectural Canvas (#030608 -> #070C14)
    float3 horizonTint = (u.formation == 1)
        ? float3(0.02, 0.06, 0.14) // Sonic Topography electric night blue horizon
        : mix(float3(0.022, 0.044, 0.058), u.accentColor.rgb * 0.18, 0.45);
    float3 col = mix(horizonTint, deepInk, smoothstep(0.0, 1.15, r));

    // MineRadio 5-Lane Flowing Star River Ribbon behind the stage (`03-lyrics-star-river.js`)
    float riverY = 0.06 + 0.15 * sin(ndc.x * 2.2 + t * 0.35) + 0.07 * cos(ndc.x * 3.8 - t * 0.22);
    float riverDist = abs((ndc.y - u.stageCenterNDC.y) - riverY);
    float riverGlow = exp(-riverDist * 4.8) * (0.11 + u.mid * 0.14) * u.bloom * edgeFade;
    float3 riverColor = mix(float3(0.0, 0.92, 0.82), float3(0.96, 0.82, 0.54), 0.5 + 0.5 * sin(ndc.x * 1.8 + t * 0.4));
    col += riverColor * riverGlow * (0.55 + 0.45 * mrFbm(float2(ndc.x * 2.5 + t * 0.12, ndc.y * 3.0)));

    // Distant cosmic dust stars (crisp circular micro-dots)
    float2 starUV = (ndc * aspectScale + float2(t * 0.025, -t * 0.015)) * 14.0;
    float2 cell = floor(starUV);
    float2 local = fract(starUV) - 0.5;
    float rnd = mrHash21(cell);
    if (rnd > 0.91) {
        float2 off = (float2(mrHash21(cell * 1.7), mrHash21(cell * 2.3)) - 0.5) * 0.48;
        float d = length(local - off);
        float twinkle = 0.45 + 0.55 * sin(t * (1.5 + rnd * 3.2) + rnd * 40.0);
        float star = smoothstep(0.11, 0.0, d) * smoothstep(0.49, 0.18, length(local)) * twinkle * 0.58 * edgeFade;
        float3 starCol = mix(float3(0.56, 0.91, 1.0), float3(0.96, 0.84, 0.56), fract(rnd * 17.3));
        col += starCol * star * u.bloom;
    }

    // Sonic Topography Mode (1): Shooting Meteors across the upper night sky!
    if (u.formation == 1) {
        for (int m = 0; m < 3; m++) {
            float fm = float(m);
            float mt = fract(t * (0.16 + fm * 0.05) + fm * 0.37);
            float2 mStart = float2(-0.85 + fm * 0.52, 0.78 - fm * 0.12);
            float2 mDir = normalize(float2(0.85, -0.45));
            float2 mHead = mStart + mDir * (mt * 2.1);
            float2 toP = ndc - mHead;
            float along = dot(toP, -mDir);
            float perp = abs(dot(toP, float2(-mDir.y, mDir.x)));
            if (along > 0.0 && along < 0.36) {
                float streak = exp(-perp * 130.0) * (1.0 - along / 0.36) * sin(mt * 3.14159) * edgeFade;
                col += float3(0.45, 0.92, 1.0) * streak * 0.95 * u.bloom;
            }
        }
    }

    // 64-Segment Holographic Circular Audio Spectrum Halo around stage center (always stays inside stage!)
    float angle = atan2(rel.y, rel.x);
    float seg = floor((angle + 3.1415926) / 6.2831853 * 64.0);
    float segPulse = 0.022 + 0.048 * (u.bass * 0.6 + u.mid * 0.4) * (0.5 + 0.5 * sin(seg * 0.75 + t * 4.5));
    float ringR = 0.76 + segPulse;
    float segMask = smoothstep(0.08, 0.25, fract((angle + 3.1415926) / 6.2831853 * 64.0));
    float haloRing = exp(-abs(r - ringR) * 34.0) * segMask * (0.13 + u.bass * 0.24) * u.bloom * edgeFade;
    float3 ringCol = mix(float3(0.0, 0.96, 0.83), float3(0.96, 0.82, 0.54), 0.5 + 0.5 * cos(angle + t * 0.5));
    col += ringCol * haloRing;

    return float4(clamp(col, 0.0, 1.0), 1.0);
}

// MARK: - 14,400-Point 3D GPU Engine (MineRadio Cover Particles + Sonic Topography + Planet + Vinyl + Star River)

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
    constexpr uint GRID = 120; // 120 x 120 = 14,400 real-time 3D GPU particles
    uint gx = vertexID % GRID;
    uint gy = vertexID / GRID;

    float2 uv = float2(float(gx) / float(GRID - 1), float(gy) / float(GRID - 1));
    float2 centered = (uv - 0.5) * 2.0; // -1...1
    float seed = mrHash21(float2(float(gx), float(gy)) * 0.37);

    constexpr sampler texSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    float3 rgb;
    if (u.hasTexture > 0.5) {
        rgb = coverTex.sample(texSampler, float2(uv.x, 1.0 - uv.y)).rgb;
    } else {
        float cr = length(centered);
        float ring = smoothstep(0.88, 0.80, cr) * smoothstep(0.24, 0.30, cr);
        float grooves = 0.55 + 0.45 * sin(cr * 46.0);
        float wave = exp(-abs(centered.y - 0.25 * sin(centered.x * 5.0 + u.time)) * 9.0);
        rgb = mix(float3(0.0, 0.96, 0.83), float3(0.96, 0.82, 0.54), uv.x) * ring * grooves * 0.75 + float3(0.95) * wave * 0.78;
    }

    float lum = dot(rgb, float3(0.299, 0.587, 0.114));
    float t = u.time * u.speed;
    float3 pos = float3(0.0);
    float alpha = 1.0;

    if (u.formation == 0) {
        // Formation 0: MineRadio 3D Album Cover Particle Relief
        float waveZ = sin(centered.x * 4.2 + t * 1.4) * cos(centered.y * 4.2 - t * 1.1) * (0.04 + u.bass * 0.08);
        float depthZ = (lum - 0.35) * 0.48 + waveZ + (seed - 0.5) * 0.022;
        float edgeScatter = smoothstep(0.75, 1.32, length(centered)) * (0.035 + u.mid * 0.055);
        float2 drift = float2(sin(t * 1.2 + seed * 18.0), cos(t * 1.1 + seed * 14.0)) * edgeScatter;
        pos = float3(centered.x * 0.72 + drift.x, centered.y * 0.72 + drift.y, depthZ);
        alpha = smoothstep(0.03, 0.16, lum + 0.06);
    } else if (u.formation == 1) {
        // Formation 1: MineRadio Sonic Topography (ported from yin-yizhen/sonic-topography!)
        // 3D audio-reactive topographic landscape with cool electric blue valleys -> cyan ridges -> warm magma peaks
        float2 terrainXZ = float2(centered.x * 1.45, centered.y * 1.45);
        float radial = length(terrainXZ);
        float ripple = sin(radial * 7.5 - t * 2.8) * exp(-radial * 0.9) * (0.22 + u.bass * 0.42);
        float mountain = mrFbm(terrainXZ * 2.1 + float2(t * 0.18, -t * 0.14)) * (0.55 + u.mid * 0.48)
                       + sin(terrainXZ.x * 4.5 + t) * cos(terrainXZ.y * 4.0 - t * 0.8) * (0.08 + u.treble * 0.12);
        float h = (mountain + ripple - 0.32) * 0.82;

        // Floating luminous hover-cubes above peaks (1.5% of points)
        if (seed > 0.985) {
            float hoverY = h + 0.25 + 0.16 * sin(t * 1.8 + seed * 50.0);
            pos = float3(terrainXZ.x, hoverY, terrainXZ.y);
            rgb = float3(0.45, 0.95, 1.0);
            alpha = 0.95;
        } else {
            pos = float3(terrainXZ.x, h - 0.18, terrainXZ.y);
            float3 coolBlue = float3(0.0, 0.40, 1.0);     // #0066FF
            float3 arcticCyan = float3(0.20, 0.90, 1.0);  // #33E6FF
            float3 warmPeak = float3(1.0, 0.24, 0.10);    // #FF3C19
            float hNorm = clamp((h + 0.22) * 1.45, 0.0, 1.0);
            float3 topoCol = (hNorm < 0.55)
                ? mix(coolBlue, arcticCyan, hNorm / 0.55)
                : mix(arcticCyan, warmPeak, (hNorm - 0.55) / 0.45);
            rgb = mix(topoCol, rgb, 0.22); // Subtle tint from current album artwork
            alpha = smoothstep(1.95, 0.45, radial);
        }
        // Tilt camera down over the 3D terrain
        pos = mrRotateX(pos, 0.58);
    } else if (u.formation == 2) {
        // Formation 2: 3D Holographic Planet + Equatorial Saturn Ring
        if (seed > 0.84) {
            float angle = uv.x * 6.2831853 + t * 0.48;
            float ringR = 0.90 + (uv.y - 0.5) * 0.24 + u.bass * 0.08;
            pos = float3(cos(angle) * ringR, (seed - 0.92) * 0.30, sin(angle) * ringR);
            rgb = mix(rgb, float3(0.56, 0.91, 1.0), 0.50);
        } else {
            float phi = (uv.y - 0.5) * 3.1415926;
            float theta = uv.x * 6.2831853 + t * 0.28;
            float rad = 0.64 + lum * 0.14 + u.bass * 0.07 * sin(phi * 6.0 + t * 2.0);
            pos = float3(cos(phi) * cos(theta) * rad, sin(phi) * rad, cos(phi) * sin(theta) * rad);
        }
    } else if (u.formation == 3) {
        // Formation 3: 3D Spinning Particle Vinyl Vortex
        float cr = length(centered);
        float ang = atan2(centered.y, centered.x) - t * 0.55 - cr * 0.45;
        float discMask = smoothstep(1.02, 0.95, cr) * smoothstep(0.12, 0.18, cr);
        float grooveLift = sin(cr * 42.0 - t * 3.0) * 0.025 * (0.4 + u.bass);
        pos = float3(cos(ang) * cr * 0.78, sin(ang) * cr * 0.78, (lum - 0.3) * 0.22 + grooveLift);
        alpha = discMask * smoothstep(0.02, 0.14, lum + 0.08);
    } else if (u.formation == 4) {
        // Formation 4: MineRadio Sweeping 3D Star River
        float flowX = fract(uv.x + t * 0.055) * 2.4 - 1.2;
        float ribbon = sin(flowX * 2.8 + t * 0.7) * 0.34;
        float spread = (uv.y - 0.5) * (0.64 + u.bass * 0.24);
        float depth = cos(flowX * 2.2 - t * 0.6) * 0.45 + (seed - 0.5) * 0.28;
        pos = float3(flowX, ribbon + spread, depth);
        alpha = 0.88;
    } else {
        // Formation 5 (Ink Ripple): Subtle floating caustic pollen specks
        float ang = seed * 6.2831853 + t * 0.25;
        float rad = (0.15 + uv.x * 0.85);
        pos = float3(cos(ang) * rad, sin(ang) * rad, (uv.y - 0.5) * 0.4);
        alpha = seed > 0.85 ? 0.65 : 0.0;
    }

    // Fingertip 3D repulsion ripple
    if (u.touchActive > 0.01) {
        float2 delta = pos.xy - (u.touchNDC - u.stageCenterNDC) * 0.9;
        float dist = length(delta);
        float force = exp(-dist * 5.0) * u.touchActive * 0.25;
        float2 pushDir = dist > 0.001 ? (delta / dist) : float2(0.0, 1.0);
        pos.xy += pushDir * force;
        pos.z += force * 1.3;
    }

    float yaw = u.orbitAngles.x + sin(t * 0.42) * (u.formation == 1 ? 0.24 : 0.14);
    float pitch = u.orbitAngles.y + cos(t * 0.36) * 0.08;
    pos = mrRotateY(pos, yaw);
    pos = mrRotateX(pos, pitch);

    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float camZ = (u.formation == 1 ? 2.65 : 2.52) - u.bass * 0.07;
    float zDist = max(0.65, camZ - pos.z);
    float fovScale = (u.formation == 1 ? 1.72 : 1.62) * u.stageScale;
    float2 proj;
    if (aspect < 1.0) {
        proj = float2(pos.x * fovScale / zDist, pos.y * fovScale * aspect / zDist);
    } else {
        proj = float2(pos.x * fovScale / (zDist * aspect), pos.y * fovScale / zDist);
    }
    proj += u.stageCenterNDC;

    float3 boosted = pow(max(rgb, 0.001), float3(0.88)) * (0.98 + 0.36 * u.bloom + u.treble * 0.18);

    ParticleVertexOut out;
    out.position = float4(proj, clamp((zDist - 0.65) / 4.0, 0.0, 1.0), 1.0);
    float scaleRef = min(u.resolution.x, u.resolution.y) / 1170.0;
    float basePt = (u.formation == 1 ? 3.8 : 4.1) + lum * 4.2 + u.bass * 1.4;
    out.pointSize = clamp(basePt * u.density * max(scaleRef, 0.72) * (2.15 / zDist), 2.0, 15.0);
    out.color = float4(clamp(boosted, 0.0, 1.35), clamp(alpha * (0.78 + lum * 0.22), 0.0, 1.0));
    return out;
}

fragment float4 mineRadioParticleFragment(
    ParticleVertexOut in [[stage_in]],
    float2 pointCoord [[point_coord]]
) {
    float2 c = pointCoord - 0.5;
    float r = length(c) * 2.0;
    if (r > 1.0) discard_fragment();

    float core = smoothstep(0.62, 0.0, r);
    float halo = pow(max(0.0, 1.0 - r), 2.2) * 0.52;
    float intensity = core + halo;
    return float4(in.color.rgb * intensity, in.color.a * intensity);
}
