//
//  Atmosphere.metal
//  Cyberpunk
//
//  Rain on a fogged window at night.
//  Glass space: x = 0…aspect, y = 0…1 (top → bottom). uv = 0…1, y down.
//

#include <metal_stdlib>
using namespace metal;

// Must match MetalAtmosphere.swift
struct Uniforms {
    float4 a; // aspect, time, dt, fogInit
    float4 b; // drawableW, drawableH, waterW, waterH
    float4 c; // luminosity, street clock content fraction XY, refraction
    float4 d; // fogTau, wetTau, fogStrength, seed
    float4 e; // scene parameters; street: eye height, horizon, focal length, seed
    float4 f; // parallax: street offset (uv), Neon Streets translation (m) or bokeh offset
    float4 k; // parallax: glass offset (uv), glass zoom, street zoom
    float4 g; // clock region (legacy), or street mirror pass flag and target size XY
    float4 h; // neon clock brightness (flicker), clock enabled, heavy rain, drop squash (raked pane)
    float4 m; // realm: 7 Neon Spire, 8 Ashfall, 10 Neon Streets, shape-layer weights: sharp, soft, haze
};
struct DropInstance  { float4 a; float4 b; }; // a: x, y, radius, stretch
struct BokehInstance { float4 a; float4 b; }; // a: x, y, radius, intensity | b: rgb, seed
struct ShapeInstance { float4 a; float4 b; float4 c; float4 d; }; // p0p1 | p2p3 | rgb, intensity | kind, width, pattern, reflection

constant float2 kQuad[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };

// ───────────────────────── noise ─────────────────────────

float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float3 hash32(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + float2(1.0, 0.0));
    float c = hash12(i + float2(0.0, 1.0));
    float d = hash12(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(float2 p, int octaves) {
    float v = 0.0, amp = 0.5;
    for (int i = 0; i < octaves; i++) {
        v += amp * vnoise(p);
        p = p * 2.03 + float2(17.1, 9.7);
        amp *= 0.5;
    }
    return v;
}

float3 aces(float3 x) {
    return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14));
}

float2 glassToClip(float2 g, float aspect) {
    return float2(g.x / aspect * 2.0 - 1.0, 1.0 - g.y * 2.0);
}

// ───────────────────────── fullscreen ─────────────────────────

struct FSOut {
    float4 position [[position]];
    float2 uv;
};

vertex FSOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    FSOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

// ───────────────────────── 1. scene ─────────────────────────

float3 neonClock(float2 gs, constant Uniforms& U,
                 texture2d<float> c0, texture2d<float> c1, texture2d<float> c2, texture2d<float> c3,
                 sampler s) {
    if (U.h.y < 0.5) return float3(0.0);
    float2 cuv = (gs - U.g.xy) / U.g.zw;
    if (any(cuv < 0.0) || any(cuv > 1.0)) return float3(0.0);
    float2 core = c0.sample(s, cuv).rg;
    float2 glow1 = c1.sample(s, cuv).rg;
    float glow2 = c2.sample(s, cuv).r;
    float haze = c3.sample(s, cuv).r;
    const float3 tube = float3(0.15, 0.78, 1.0);     // cyan
    const float3 hot = float3(1.0, 0.95, 0.92);
    float3 lit = core.x * (tube * 1.9 + hot * 1.1 * core.x)
               + glow1.x * tube * 2.2
               + glow2 * tube * 1.6
               + haze * tube * 1.2;
    float3 off = core.y * (tube * 0.06 + 0.018) + glow1.y * tube * 0.02;
    return lit * U.h.x + off;
}


// Neo-noir industrial atmosphere: sodium haze, petrol blue shadows and slow cloud banks.
float3 realmBackground(float2 g, float t, float4 P, float realm) {
    float hz = P.y;
    float y = g.y;
    float cloud = fbm(float2(g.x * 2.4 + P.w * 19.0 + t * 0.006, y * 5.0 + 1.7), 4);
    float3 cold = mix(float3(0.008, 0.030, 0.042), float3(0.016, 0.045, 0.047), P.z);
    float3 warm = mix(float3(0.11, 0.042, 0.009), float3(0.15, 0.061, 0.014), P.z);
    if (realm > 7.5 && realm < 8.5) {
        cold = float3(0.09, 0.028, 0.006);
        warm = float3(0.22, 0.064, 0.009);
    }
    float haze = exp(-abs(y - hz) * 3.8);
    float corridor = exp(-abs(g.x - P.x) * 2.2);
    return float3(0.002, 0.003, 0.009)
         + cold * haze * (0.25 + 0.8 * cloud)
         + warm * haze * corridor * (0.6 + 0.4 * cloud);
}

fragment float4 sceneFragment(FSOut in [[stage_in]],
                              constant Uniforms& U [[buffer(0)]],
                              texture2d<float> clock0 [[texture(1)]],
                              texture2d<float> clock1 [[texture(2)]],
                              texture2d<float> clock2 [[texture(3)]],
                              texture2d<float> clock3 [[texture(4)]],
                              texture2d<float> shapesSharp [[texture(5)]],
                              texture2d<float> shapesSoft [[texture(6)]],
                              texture2d<float> shapesHaze [[texture(7)]],
                              sampler s [[sampler(0)]]) {
    float aspect = U.a.x;
    float2 uv = (in.uv - 0.5) / U.k.w + 0.5 + U.f.xy;
    float2 g = float2(uv.x * aspect, uv.y);
    bool street = U.m.x > 9.5;
    float3 col;
    if (street) {
        float2 center = float2(g.x - aspect * 0.5, g.y - U.e.y);
        float sky = exp(-abs(center.x) * 2.4 - abs(center.y) * 0.9);
        float cloud = fbm(center * 3.2 + float2(U.e.w * 21.0, U.a.y * 0.004), 4);
        col = float3(0.004, 0.009, 0.019) + float3(0.030, 0.059, 0.11) * sky * (0.32 + cloud);
    } else {
        col = realmBackground(g, U.a.y, U.e, U.m.x);
    }
    float4 sharp = shapesSharp.sample(s, in.uv);
    float3 soft = shapesSoft.sample(s, in.uv).rgb * U.m.z + shapesHaze.sample(s, in.uv).rgb * U.m.w;
    if (street) {
        col = col * (1.0 - saturate(sharp.a)) + sharp.rgb + soft;
    } else {
        col = mix(col, float3(0.002, 0.003, 0.005), saturate(sharp.a));
        col += (sharp.rgb * U.m.y + soft) * mix(0.15, 1.65, U.c.x);
    }
    // Warm low-altitude city glow is visible in the gaps and gently veils silhouettes.
    float industrialHaze = exp(-abs(g.y - U.e.y) * 7.0) *
                           (0.45 + 0.55 * vnoise(float2(g.x * 3.0 + U.e.w * 31.0, U.a.y * 0.025)));
    float3 hazeTint = U.m.x > 9.5 ? float3(0.012, 0.016, 0.018)
                    : float3(0.035, 0.015, 0.005);
    col += hazeTint * industrialHaze;
    float2 gs = float2(in.uv.x * aspect, in.uv.y) - U.f.zw;
    if (!street) col += neonClock(gs, U, clock0, clock1, clock2, clock3, s);
    return float4(col, 1.0);
}

// ───────────────────────── bokeh ─────────────────────────

struct BokehVOut {
    float4 position [[position]];
    float2 local;
    float3 color;
    float intensity;
    float2 catDir;
    float seed;
};

vertex BokehVOut bokehVertex(uint vid [[vertex_id]],
                             uint iid [[instance_id]],
                             const device BokehInstance* inst [[buffer(0)]],
                             constant Uniforms& U [[buffer(1)]]) {
    BokehInstance b = inst[iid];
    float aspect = U.a.x;
    float2 corner = kQuad[vid] * 1.15;
    float2 g = b.a.xy + U.f.zw + corner * b.a.z;   // parallax: lights
    BokehVOut o;
    o.position = float4(glassToClip(g, aspect), 0.0, 1.0);
    o.local = corner;
    o.color = b.b.rgb;
    o.intensity = b.a.w * mix(0.15, 1.65, U.c.x);
    o.seed = b.b.w;
    o.catDir = (b.a.xy - float2(aspect * 0.5, 0.5)) / float2(aspect * 0.5, 0.5);
    return o;
}

// Distance to a rounded polygonal aperture (1.0 = edge).
float apertureDist(float2 p, float blades, float rot, float roundness) {
    float r = length(p);
    float seg = 2.0 * M_PI_F / blades;
    float a = atan2(p.y, p.x) + rot + 64.0 * M_PI_F;
    float local = fmod(a, seg) - 0.5 * seg;
    float poly = r * cos(0.5 * seg) / cos(local);
    return mix(poly, r, roundness);
}

fragment float4 bokehFragment(BokehVOut in [[stage_in]]) {
    float2 p = in.local;
    float cat = length(in.catDir);
    float2 cdir = cat > 1e-3 ? in.catDir / cat : float2(0.0);
    float catAmt = smoothstep(0.35, 1.3, cat) * 0.55;     // mechanical vignetting → cat's-eye
    float rot = in.seed * 6.2831;
    const float3 chroma = float3(1.012, 1.0, 0.986);      // lateral chromatic fringe

    float3 col = float3(0.0);
    for (int c = 0; c < 3; c++) {
        float2 q = p * chroma[c];
        float d1 = apertureDist(q, 7.0, rot, 0.65);
        float d2 = length(q + cdir * catAmt);
        float d = max(d1, d2);
        float body = 1.0 - smoothstep(0.965, 1.035, d);
        float rim = smoothstep(0.55, 0.97, d) * 0.55;               // brighter outline (spherical aberration)
        float rings = 1.0 + 0.035 * sin(d * 38.0 + in.seed * 20.0); // "onion rings" of aspheric optics
        float dust = 0.93 + 0.07 * vnoise(q * 9.0 + in.seed * 50.0);
        col[c] = body * (0.72 + rim) * rings * dust;
    }
    return float4(col * in.color * in.intensity, 1.0);
}

// ───────────────────────── neon shapes & streaks ─────────────────────────

struct ShapeVOut {
    float4 position [[position]];
    float2 g;
    float2 uv;
    float2 p0;
    float2 p1;
    float4 color;
    float4 info;
};

vertex ShapeVOut shapeVertex(uint vid [[vertex_id]],
                             uint iid [[instance_id]],
                             const device ShapeInstance* inst [[buffer(0)]],
                             constant Uniforms& U [[buffer(1)]]) {
    ShapeInstance sh = inst[iid];
    float aspect = U.a.x;
    // Drift together with the light field.
    float2 off = U.f.zw;
    float2 pos, uv;
    if (sh.d.x > 0.5 && sh.d.x < 1.5) {        // tube: a capsule around p0→p1
        float2 p0 = sh.a.xy, p1 = sh.a.zw;
        float2 dir = p1 - p0;
        float len = length(dir);
        dir = len > 1e-6 ? dir / len : float2(1.0, 0.0);
        float2 nrm = float2(-dir.y, dir.x);
        float h = sh.d.y;                      // = 2 × half width: room for the soft edge
        float2 corner = kQuad[vid];
        float2 base = corner.x < 0.0 ? p0 - dir * h : p1 + dir * h;
        pos = base + nrm * corner.y * h;
        uv = corner;
    } else {                                   // panel / streak: corners p0 p1 p2 p3, strip order 0 1 3 2
        float2 P[4] = { sh.a.xy, sh.a.zw, sh.b.zw, sh.b.xy };
        pos = P[vid];
        uv = float2((vid == 1 || vid == 3) ? 1.0 : 0.0, vid >= 2 ? 1.0 : 0.0);
    }
    ShapeVOut o;
    o.g = pos + off;
    o.position = float4(glassToClip(o.g, aspect), 0.0, 1.0);
    o.uv = uv;
    o.p0 = sh.a.xy + off;
    o.p1 = sh.a.zw + off;
    o.color = sh.c;
    o.info = sh.d;
    return o;
}

float3 crownColor(float i) {   // must match TowersWorld.crownColors
    if (i < 1.5) return float3(1.0, 0.85, 0.55);
    if (i < 2.5) return float3(0.6, 0.8, 1.0);
    if (i < 3.5) return float3(1.0, 1.0, 1.0);
    if (i < 4.5) return float3(0.3, 0.6, 1.0);
    return float3(1.0, 0.3, 0.5);
}

// A skyscraper facade: a grid of windows, some lit (warm homes, cool offices,
// whole lit office floors), switching on and off over minutes; a lit crown on top.
// color = (seed, share of lit windows, share of lit office floors, brightness),
// info  = (3 + haze/2, columns, floors, crown colour index or 0).
float4 facadeColor(ShapeVOut in, float t, float realm) {
    float haze = (in.info.x - 3.0) * 2.0;
    float cols = in.info.y, floors = in.info.z, crown = in.info.w;
    float seed = in.color.x, pLit = in.color.y, office = in.color.z, bright = in.color.w;
    float2 c = float2(in.uv.x * cols, (1.0 - in.uv.y) * floors);
    float2 i = floor(c), fr = fract(c);
    float win = smoothstep(0.12, 0.2, fr.x) * (1.0 - smoothstep(0.8, 0.88, fr.x))
              * smoothstep(0.18, 0.28, fr.y) * (1.0 - smoothstep(0.75, 0.85, fr.y));
    bool litFloor = hash12(float2(i.y * 1.7 + seed, seed * 3.1)) < office;
    float period = 60.0 + 180.0 * hash12(i + seed * 0.37);              // each window has its own evening
    float epoch = floor((t + period * hash12(i * 1.9 + seed)) / period);
    float hw = hash12(float2(i.x * 3.1 + seed * 7.0 + epoch * 13.7, i.y * 1.3 + seed));
    float lit = litFloor ? step(hw, 0.92) : step(hw, pLit);
    float tint = hash12(float2(i.x + seed * 2.0, i.y * 2.3));
    float3 col = tint < 0.50 ? float3(1.0, 0.58, 0.21)
            : tint < 0.78 ? float3(0.17, 0.65, 0.66)
            : tint < 0.94 ? float3(0.75, 0.86, 0.90) : float3(0.95, 0.13, 0.12);
    if (realm > 7.5 && realm < 8.5) col = mix(float3(1.0, 0.23, 0.05), float3(0.95, 0.67, 0.22), tint);
    float level = 0.55 + 0.45 * hash12(float2(i.x * 0.7 + 3.0, i.y * 0.9 + seed * 5.0));
    float3 e = win * lit * level * col * bright * 1.35;
    if (crown > 0.5 && c.y > floors - 3.2) e += crownColor(crown) * bright * 0.9;
    // near-black glass catching a trace of the city glow, and a little blue distance haze
    float3 distantAir = realm > 7.5 && realm < 8.5 ? float3(0.052, 0.018, 0.005)
                         : float3(0.028, 0.015, 0.006);
    e += float3(0.004, 0.005, 0.009) * (1.0 - in.uv.y) * 0.25 * (1.0 - haze)
       + distantAir * haze * 0.55;
    return float4(e, 1.0);
}

// A street instance uses three world-space corners. Homogeneous projection
// provides perspective-correct coordinates for both depth testing and surface detail.
constant float streetReflectionTop = 0.75;

struct StreetVOut {
    float4 position [[position]];
    float3 world;
    float2 surface;
    float2 uv;
    float2 extent [[flat]];
    float4 neon [[flat]];
    float intensity [[flat]];
    float2 materialSeed [[flat]];
    float facing [[flat]];
};

vertex StreetVOut streetVertex(uint vid [[vertex_id]],
                               uint iid [[instance_id]],
                               const device ShapeInstance* inst [[buffer(0)]],
                               constant Uniforms& U [[buffer(1)]]) {
    const ShapeInstance s = inst[iid];
    float3 u = s.b.xyz - s.a.xyz;
    float3 v = s.c.xyz - s.a.xyz;
    // A duplicated final vertex turns this strip into one triangle for fitted car panels.
    uint corner = (s.d.x == 8.0 && s.d.y > 0.5) ? min(vid, 2u) : vid;
    float2 uv = float2(float(corner & 1), float(corner >> 1));
    float3 world = s.a.xyz + u * uv.x + v * uv.y;
    float3 normal = normalize(cross(u, v));
    float w = world.z;
    float scale = 2.0 * U.e.z;
    StreetVOut out;
    out.position = float4(scale * (world.x + U.f.z) / U.a.x - 2.0 * U.f.x * w,
                          scale * (world.y - U.e.x + U.f.w) + w * (1.0 - 2.0 * U.e.y + 2.0 * U.f.y),
                          w - 0.26, w);
    if (U.g.x > 0.5) {
        // Mirror across y = 0, then remap the bottom quarter of the viewport.
        out.position.y = (out.position.y - 2.0 * scale * world.y + streetReflectionTop * w)
                       / (1.0 - streetReflectionTop);
    }
    out.world = world;
    out.extent = float2(length(u), length(v));
    out.uv = uv;
    out.surface = uv * out.extent;
    out.neon = s.d;
    out.intensity = s.c.w;
    out.materialSeed = float2(s.a.w, s.b.w);
    out.facing = 0.57 + 0.25 * abs(normal.y) + 0.18 * abs(normal.z);
    return out;
}

float panelSeam(float2 tiles, float thickness) {
    float2 dist = 0.5 - abs(fract(tiles) - 0.5);
    float2 aa = fwidth(tiles);
    float2 line = 1.0 - smoothstep(thickness, thickness + max(aa, 0.005), dist);
    return max(line.x, line.y) * (1.0 - smoothstep(0.22, 0.75, max(aa.x, aa.y)));
}

float streetWindowLight(float2 cell, float seed, float time) {
    // Separate identity, timing and occupancy streams for every window on each face.
    float2 key = cell + seed * float2(127.9, 53.7);
    float interval = mix(12.0, 44.0, hash12(key + 5.2));
    float cycle = time / interval + hash12(key + 19.8);
    float epoch = floor(cycle);
    float event = hash12(key + float2(epoch * 7.3, epoch * 2.9) + 77.0);
    float onset = mix(0.17, 0.79, event);
    float duration = mix(0.65, 1.45, event);
    float transition = smoothstep(0.0, duration, (fract(cycle) - onset) * interval);
    float2 epochStep = float2(5.3, 11.7);
    float before = step(0.33, hash12(key + (epoch - 1.0) * epochStep));
    float after = step(0.33, hash12(key + epoch * epochStep));
    return mix(before, after, transition);
}

// Water fills irregular depressions in world space. A drop in each seeded
// patch sends a short ring across the puddle; distant rings are filtered out.
float3 streetWetSurface(float3 base, StreetVOut in, float material, constant Uniforms& U,
                        texture2d<float> sharp, texture2d<float> soft, sampler s) {
    float wet = smoothstep(0.03, 0.86, U.h.z);
    if (wet <= 0.0) return base;

    float3 p = in.world;
    float2 surface = p.xz;
    float2 screen = in.position.xy / U.g.yz;
    float2 reflected = float2(screen.x, (screen.y - streetReflectionTop) / (1.0 - streetReflectionTop));
    bool paving = material > 0.5 && material < 1.5;
    float gutter = smoothstep(2.42, 3.03, abs(p.x)) * (1.0 - smoothstep(3.35, 4.12, abs(p.x)));
    float2 pools = surface * float2(1.32, 0.55) + U.e.w * 19.0;
    float contour = vnoise(pools) * 0.72 + vnoise(pools * 3.6 + 4.1) * 0.28;
    float puddle = smoothstep(0.57, 0.66, contour + wet * 0.13 + gutter * 0.14);
    if (paving) puddle *= 0.42;

    float2 rippleGrid = surface * 1.24;
    float2 rippleCell = floor(rippleGrid);
    float stamp = hash12(rippleCell + 6.7);
    float impact = (U.a.y * (0.82 + stamp * 0.73)) + stamp * 13.0;
    float life = fract(impact);
    float2 center = float2(hash12(rippleCell + floor(impact) * 3.9),
                           hash12(rippleCell - floor(impact) * 5.2 + 17.0));
    float2 delta = fract(rippleGrid) - (0.5 + (center - 0.5) * 0.30);
    float radius = length(delta);
    float band = radius - life * 0.31;
    float ring = exp(-abs(band) * 42.0) * smoothstep(0.02, 0.14, life) *
                 (1.0 - smoothstep(0.54, 0.98, life));
    float resolved = 1.0 - smoothstep(0.035, 0.23, max(fwidth(rippleGrid.x), fwidth(rippleGrid.y)));
    float2 ripple = delta / max(0.035, radius) * sin(band * 119.0) * ring * resolved * puddle;
    float2 grain = float2(vnoise(surface * 16.0 + 2.1), vnoise(surface * 12.5 + 81.0)) - 0.5;

    float2 screenScale = float2(1.0 / U.a.x, 1.0 / (1.0 - streetReflectionTop));
    reflected += (ripple * float2(0.0025, 0.0040) + grain * mix(0.018, 0.003, puddle)) * screenScale;
    // Raised paving uses the road's reflection with a small height correction.
    if (paving) reflected.y += (2.0 * U.e.z * p.y / max(p.z, 1.0)) * screenScale.y;
    float3 mirror = sharp.sample(s, reflected).rgb;
    float3 blurred = soft.sample(s, reflected).rgb;
    float3 streak = soft.sample(s, reflected - float2(0.0, 0.073 + 0.09 * grain.y)).rgb;

    float waist = max(U.e.x - p.y, 0.03);
    float incidence = saturate(waist / length(float3(p.x, waist, p.z)));
    float fresnel = 0.02 + 0.98 * pow(1.0 - incidence, 5.0);
    float reflectivity = mix(0.14, 0.54, puddle) * (0.49 + 0.70 * fresnel) * wet;
    reflectivity *= paving ? 0.57 : 1.0;
    float3 reflectedLight = mix(blurred * 0.65 + streak * 0.48, mirror, puddle * 0.88);
    float3 reflectedAir = float3(0.006, 0.012, 0.021) * (0.65 + 0.35 * fresnel);
    float glint = min(0.18, dot(reflectedLight, float3(0.21, 0.72, 0.07)) * 0.26) * ring * puddle * resolved;
    base *= mix(1.0, 0.67 - 0.15 * puddle, wet);
    return base + reflectivity * (reflectedLight + reflectedAir) + glint * wet * 0.42;
}

fragment float4 streetFragment(StreetVOut in [[stage_in]], constant Uniforms& U [[buffer(0)]],
                               texture2d<float> sharpReflection [[texture(0)]],
                               texture2d<float> softReflection [[texture(1)]], sampler s [[sampler(0)]]) {
    float3 p = in.world;
    float2 local = in.surface;
    float material = in.materialSeed.x;
    bool surface = material < 1.5 || material > 10.5;
    if (U.g.x > 0.5 && surface) discard_fragment();
    float seed = in.materialSeed.y;
    float grime = vnoise(local * float2(0.93, 0.34) + seed * 12.0);
    float detail = vnoise(local * 8.5 + seed);
    float3 blueSteel = float3(0.010, 0.021, 0.034);
    float3 base = blueSteel * (0.66 + grime * 0.56 + detail * 0.22) * in.facing;

    if (material < 0.5 || material > 10.5) {
        float lane = (1.0 - smoothstep(0.032, 0.067, abs(p.x))) *
                     smoothstep(0.18, 0.27, fract(p.z * 0.26)) *
                     (1.0 - smoothstep(0.58, 0.69, fract(p.z * 0.26)));
        float patches = vnoise(p.xz * float2(1.1, 0.7));
        float aggregate = vnoise(p.xz * 61.0) * (1.0 - smoothstep(0.2, 0.9, length(fwidth(p.xz)) * 61.0));
        base = float3(0.010, 0.016, 0.023) * (0.67 + 0.74 * patches + 0.18 * aggregate)
             + lane * float3(0.033, 0.037, 0.034) * smoothstep(0.35, 0.78, detail);
    } else if (material < 1.5) {
        float2 grid = p.xz / float2(0.62, 1.04);
        base *= 1.2 - panelSeam(grid, 0.026) * 0.63;
        base *= 0.75 + 0.37 * hash12(floor(grid));
    } else if (material > 9.5) {
        float slats = panelSeam(in.uv * float2(15.0, 2.0), 0.032);
        base = mix(float3(0.004, 0.008, 0.012), float3(0.046, 0.061, 0.073), slats);
    } else if (material > 8.5) {
        float2 wheel = in.uv * 2.0 - 1.0;
        float radius = length(wheel);
        if (radius > 1.0) discard_fragment();
        float hub = 1.0 - smoothstep(0.23, 0.32, radius);
        base = mix(float3(0.003, 0.006, 0.010), base * 0.85, hub);
    } else if (material > 7.5) {
        float streak = 0.80 + 0.20 * vnoise(p.xz * float2(19.0, 3.4));
        base = float3(0.022, 0.040, 0.056) * (0.28 + seed * 1.70) * in.facing * streak;
    } else if (material > 6.5) {
        // Aircraft use the same depth and air as the towers surrounding them.
        base = float3(0.016, 0.026, 0.043) * (0.50 + seed) * in.facing;
    } else if (material < 2.5 || material > 5.5) {
        bool skyline = material > 5.5;
        float2 tiles = local / float2(skyline ? 1.65 : mix(0.81, 1.36, fract(seed)), skyline ? 3.25 : 2.72);
        float2 cell = floor(tiles);
        float2 center = abs(fract(tiles) - 0.5);
        float2 aa = max(fwidth(tiles), 0.01);
        float2 opening = 1.0 - smoothstep(float2(0.30, 0.23) - aa, float2(0.30, 0.23) + aa, center);
        float window = opening.x * opening.y *
                       (1.0 - smoothstep(0.27, 0.75, max(aa.x, aa.y))) * step(4.1, p.y);
        float level = hash12(cell + seed * 94.0);
        float mullion = smoothstep(0.013, 0.052, center.x);
        float active = streetWindowLight(cell, seed, U.a.y);
        base *= 1.0 - 0.55 * panelSeam(tiles, 0.025) - 0.45 * window;
        float3 lamp = level > 0.975 ? float3(0.25, 0.11, 0.039) : float3(0.052, 0.088, 0.118);
        float emission = smoothstep(skyline ? 0.73 : 0.86, 0.99, level) * active;
        base += window * mullion * emission * lamp * (skyline ? 1.60 : 0.92);
    } else if (material < 3.5) {
        float rings = panelSeam(local / float2(1.2, 0.7), 0.015);
        base *= 0.63 + 0.82 * seed - 0.32 * rings;
    } else if (material < 4.5) {
        base *= 0.54 + 0.75 * panelSeam(float2(local.x / 0.8, local.y / 0.18), 0.028);
    } else {
        base *= 0.47 + 0.47 * (1.0 - panelSeam(local / float2(0.37, 0.84), 0.031));
        float shade = smoothstep(0.15, 0.75, grime) * smoothstep(0.15, 0.95, p.y);
        base += shade * float3(0.008, 0.025, 0.037);
    }

    if (surface && abs(p.y) < 0.25) {
        base = streetWetSurface(base, in, material, U, sharpReflection, softReflection, s);
    }
    if (material > 10.5) {
        float2 shadow = (in.uv * 2.0 - 1.0) * float2(1.12, 1.05);
        float contact = 1.0 - smoothstep(0.35, 1.0, length(shadow));
        base *= 1.0 - 0.77 * contact;
    }
    float nearFog = 0.003 + 0.006 * exp(-p.y * 0.24);
    float haze = 1.0 - exp(-p.z * nearFog - max(p.z - 23.0, 0.0) * 0.007);
    float3 air = float3(0.025, 0.051, 0.082);
    // Cold industrial ambient light, with warmer steel on the opposite sidewalk.
    float pool = exp(-abs(p.z - 13.0) * 0.10) * exp(-abs(p.y - 2.7) * 0.14);
    float3 wash = p.x < 0.0 ? float3(0.007, 0.024, 0.040) : float3(0.024, 0.009, 0.023);
    base += pool * wash * (0.36 + 0.52 * grime) * in.facing;
    return float4(mix(base, air, haze * 0.85), 1.0);
}

// A fixture's schedule depends only on elapsed time and its fixed seed.
float streetNeonLevel(float t, float seed, float profile) {
    if (profile < 0.5) return 1.0;
    if (profile > 2.5 && profile < 3.5) {
        return 0.84 + 0.14 * sin(t * mix(0.15, 0.38, seed) + seed * 43.0);
    }
    float period = mix(12.0, 32.0, seed);
    float timeline = (t + seed * 108.0) / period;
    float event = floor(timeline);
    float onset = mix(0.12, 0.65, hash12(float2(seed * 251.0, event)));
    float elapsed = (fract(timeline) - onset) * period;
    float length = profile > 3.5 ? mix(0.55, 1.12, seed) : mix(0.23, 0.58, seed);
    float dip = smoothstep(0.0, 0.14, elapsed) * (1.0 - smoothstep(length, length + 0.29, elapsed));
    float severity = profile > 3.5 ? 1.0 : (profile > 1.5 ? 0.33 : 0.53);
    return 1.0 - severity * dip;
}

float glyphLine(float2 p, float2 a, float2 b) {
    float2 ab = b - a;
    return distance(p, a + ab * saturate(dot(p - a, ab) / dot(ab, ab)));
}

float streetClockLevel(float t, float seed, float digit) {
    if (digit < 0.5) return 1.0;
    float digitSeed = hash12(float2(seed * 193.0, digit * 7.3));
    return mix(0.54, 1.0, streetNeonLevel(t, digitSeed, 4.0));
}

// The lettering is assembled from split radicals, bars and hooks. It is an
// invented stroke alphabet. Each tile has a separate selector and fault seed.
float streetGlyph(float2 p, float seed, float aa) {
    float pattern = hash12(float2(seed, 7.4));
    float distanceToStroke = glyphLine(p, float2(0.17, 0.27), float2(0.78, 0.27));
    if (pattern < 0.24) {
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.28, 0.19), float2(0.28, 0.77)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.48, 0.48), float2(0.81, 0.48)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.58, 0.27), float2(0.58, 0.75)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.58, 0.75), float2(0.78, 0.75)));
    } else if (pattern < 0.50) {
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.70, 0.27), float2(0.70, 0.80)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.23, 0.47), float2(0.50, 0.47)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.23, 0.47), float2(0.23, 0.74)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.23, 0.74), float2(0.55, 0.74)));
    } else if (pattern < 0.76) {
        distanceToStroke = glyphLine(p, float2(0.53, 0.17), float2(0.53, 0.83));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.23, 0.44), float2(0.76, 0.44)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.53, 0.45), float2(0.23, 0.76)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.53, 0.45), float2(0.84, 0.76)));
    } else {
        distanceToStroke = glyphLine(p, float2(0.21, 0.26), float2(0.73, 0.26));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.73, 0.26), float2(0.68, 0.72)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.68, 0.72), float2(0.48, 0.78)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.36, 0.15), float2(0.36, 0.58)));
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.19, 0.52), float2(0.46, 0.52)));
    }
    if (hash12(float2(seed, 4.1)) > 0.3) {
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.42, 0.40), float2(0.42, 0.64)));
    }
    if (hash12(float2(seed, 2.9)) > 0.45) {
        distanceToStroke = min(distanceToStroke, glyphLine(p, float2(0.31, 0.42), float2(0.53, 0.62)));
    }
    return 1.0 - smoothstep(0.024, 0.038 + aa, distanceToStroke);
}

fragment float4 streetNeonFragment(StreetVOut in [[stage_in]], constant Uniforms& U [[buffer(0)]],
                                   texture2d<float> clockCore [[texture(0)]],
                                   texture2d<float> clockGlow [[texture(1)]],
                                   texture2d<float> digitColumns [[texture(2)]], sampler s [[sampler(0)]]) {
    const float kind = in.materialSeed.x;
    const float seed = in.materialSeed.y;
    const float profile = in.neon.x;
    float level = streetNeonLevel(U.a.y, seed, profile);
    bool showClock = kind > 2.5 && kind < 3.5 && U.h.y > 0.5 && U.c.y > 0.0;
    float strength = in.intensity * (showClock ? 1.0 : level) * U.c.x
                   * exp(-in.world.z * 0.010);
    float3 color = in.neon.yzw;
    float2 uv = float2(in.uv.x, 1.0 - in.uv.y);
    if (kind > 3.5) {
        float2 delta = uv * 2.0 - 1.0;
        float core = kind > 4.5
                   ? 1.0 - smoothstep(0.35, 1.0, max(abs(delta.x), abs(delta.y)))
                   : 1.0 - smoothstep(0.12, 1.0, dot(delta, delta));
        return float4(color * core * strength, 0.0);
    }
    if (showClock) {
        float2 maskUV = (uv - 0.5) * U.c.yz * float2(1.09, 1.29) + 0.5;
        float2 mask = clockCore.sample(s, maskUV).rg;
        float outerGlow = clockGlow.sample(s, maskUV).r;
        float margin = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
        float bezel = smoothstep(0.015, 0.028, margin) * (1.0 - smoothstep(0.030, 0.053, margin));
        // A brief voltage dip is more apparent in the halo than in the digits.
        // Keep the tube core lit enough to read through rain and glass.
        constexpr sampler nearest(coord::normalized, address::clamp_to_edge, filter::nearest);
        float digit = round(digitColumns.sample(nearest, float2(maskUV.x, 0.5)).r * 255.0);
        float lamp = streetClockLevel(U.a.y, seed, digit);
        float core = smoothstep(0.20, 0.79, mask.x);
        float halo = max(0.0, outerGlow - core * 0.34);
        const float3 hotPink = float3(1.0, 0.59, 0.71);
        const float3 neonPink = float3(1.0, 0.035, 0.22);
        float3 digits = hotPink * (1.45 * core * lamp);
        float3 glow = neonPink * (0.63 * halo * lamp * lamp + 0.17 * bezel + 0.08 * mask.y);
        return float4((digits + glow) * strength, 0.0);
    }
    if (kind > 1.5 && kind < 2.5) {
        float2 offset = uv * 2.0 - 1.0;
        float falloff = exp(-dot(offset, offset) * 3.4) *
                        (1.0 - smoothstep(0.62, 1.0, max(abs(offset.x), abs(offset.y))));
        return float4(color * falloff * strength * 0.075, 0.0);
    }
    if (kind < 0.5) {
        float across = abs(uv.y - 0.5) * 2.0;
        float core = 1.0 - smoothstep(0.24, 0.96, across);
        return float4((color * 0.54 + sqrt(color) * core * 0.56) * core * strength, 0.0);
    }
    bool vertical = in.extent.y > in.extent.x * 1.4;
    float count = clamp(round((vertical ? in.extent.y / in.extent.x : in.extent.x / in.extent.y) * 1.12), 2.0, 7.0);
    float2 grid = (uv - 0.06) / 0.88 * (vertical ? float2(1.0, count) : float2(count, 1.0));
    float aa = clamp(max(fwidth(grid.x), fwidth(grid.y)) * 0.38, 0.007, 0.095);
    float tile = vertical ? floor(grid.y) : floor(grid.x);
    float tileSeed = hash12(float2(tile, seed * 997.0));
    float glyph = streetGlyph(fract(grid), tileSeed * 189.0 + seed * 77.0, aa);
    float margin = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
    glyph *= smoothstep(0.065, 0.10, margin);
    if (profile > 1.5 && profile < 2.5) {
        // Only the damaged part of a sign dims, with soft edges between events.
        float section = floor((vertical ? uv.x : uv.y) * 3.0);
        float localSeed = hash12(float2(tileSeed * 297.0, section));
        glyph *= mix(0.23, 1.0, streetNeonLevel(U.a.y, localSeed, 4.0));
    }
    float border = smoothstep(0.011, 0.02, margin) * (1.0 - smoothstep(0.027, 0.045 + aa, margin));
    float stripe = 0.055 * (0.50 + 0.50 * sin((uv.y + seed) * 103.0));
    if (vertical && seed > 0.23 && tile >= count - 2.0) {
        float3 accent = color.g > color.r ? float3(0.56, 0.92, 1.0) : float3(1.0, 0.44, 0.22);
        color = mix(color, accent, 0.52);
    }
    float3 tint = mix(color, sqrt(color), glyph * 0.46);
    return float4(tint * strength * (0.96 * glyph + 0.65 * border + stripe), 0.0);
}

fragment float4 shapeFragment(ShapeVOut in [[stage_in]], constant Uniforms& U [[buffer(0)]]) {
    float kind = in.info.x;
    float pattern = in.info.z;
    float t = U.a.y;
    if (kind > 2.5 && kind < 3.5) return facadeColor(in, t, U.m.x);
    if (kind > 5.5 && kind < 6.5) {
        // Original light-volume approximation: soft tapered searchlight proxy.
        float across = abs(in.uv.x * 2.0 - 1.0);
        float edge = exp(-across * across * 4.5) * (1.0 - smoothstep(0.70, 1.0, across));
        float longitudinal = smoothstep(0.0, 0.75, in.uv.y);
        float haze = 0.76 + 0.24 * vnoise(in.g * 6.0 + float2(t * 0.025, 0.0));
        return float4(in.color.rgb * in.color.a * edge * longitudinal * haze, 0.0);
    }
    if (kind > 4.5) {                          // solid geometry
        return float4(in.color.rgb * in.color.a, 1.0);
    }
    // Emissive geometry adds light without hiding opaque facades.
    float coverage = 0.0;
    if (kind > 3.5) {                          // soft glare: landing lights in the rain
        float2 d = (in.uv - 0.5) * 2.0;
        return float4(in.color.rgb * in.color.a * exp(-dot(d, d) * 3.0), coverage);
    }
    float m = 1.0;
    if (kind > 0.5 && kind < 1.5) {
        float2 pa = in.g - in.p0, ba = in.p1 - in.p0;
        float hh = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-10), 0.0, 1.0);
        float d = length(pa - ba * hh);
        float hw = in.info.y * 0.5;
        m = 1.0 - smoothstep(hw * 0.5, hw * 1.9, d);
    } else if (kind > 1.5) {                   // water streak: fades away, shimmers
        m = exp(-in.uv.y * 1.8) * smoothstep(0.5, 0.8, vnoise(float2(in.g.x * 40.0, in.g.y * 320.0 + t * 1.5)));
    } else if (pattern > 0.0) {                // lettering
        m = 0.45 + 0.55 * smoothstep(0.35, 0.6, vnoise(float2(in.g.x * 500.0, in.g.y * pattern)));
    } else if (pattern < -0.5) {               // LED screen: two complementary colour fields + scanlines
        float split = smoothstep(0.3, 0.7, vnoise(float2(in.g.x * 8.0, in.g.y * 10.0 + t * 0.2)));
        m = (pattern > -1.5 ? split : 1.0 - split) * (0.7 + 0.3 * sin(in.g.y * 1400.0));
    }
    if (in.info.w > 0.5) {                     // reflection in the wet road
        m *= 0.4 + 0.6 * smoothstep(0.4, 0.7, vnoise(float2(in.g.x * 60.0, in.g.y * 6.0)));
    }
    if (U.h.y > 0.5) {                         // keep the neon clock's corner calm
        float aspect = U.a.x;
        float corner = smoothstep(aspect - 0.75, aspect - 0.45, in.g.x) * (1.0 - smoothstep(0.26, 0.42, in.g.y));
        m *= 1.0 - 0.75 * corner;
    }
    return float4(in.color.rgb * in.color.a * m, coverage);
}

// ───────────────────────── 3. water height field ─────────────────────────

struct DropVOut {
    float4 position [[position]];
    float2 local;
    float r;
    float stretch;
};

vertex DropVOut dropVertex(uint vid [[vertex_id]],
                           uint iid [[instance_id]],
                           const device DropInstance* inst [[buffer(0)]],
                           constant Uniforms& U [[buffer(1)]]) {
    DropInstance d = inst[iid];
    float aspect = U.a.x;
    float r = max(d.a.z, 1e-5);
    float st = d.a.w;
    float2 c = kQuad[vid];
    const float ext = 1.65;
    float2 local = float2(c.x * ext * 1.1,
                          c.y < 0.0 ? c.y * ext * st * 1.15 : c.y * ext * (1.0 + (st - 1.0) * 0.3));
    float2 g = d.a.xy + local * r * float2(1.0, U.h.w);   // glass plane
    DropVOut o;
    o.position = float4(glassToClip(g, aspect), 0.0, 1.0);
    o.local = local;
    o.r = r;
    o.stretch = st;
    return o;
}

// Metaball kernel: surface of a lone drop sits exactly at value 1.0.
fragment float4 dropFragment(DropVOut in [[stage_in]]) {
    float2 p = in.local;
    float st = in.stretch;
    float py = p.y < 0.0 ? p.y / st : p.y / (1.0 + (st - 1.0) * 0.3); // tail above, round front below
    float taper = 1.0 + max(-py, 0.0) * (st - 1.0) * 0.6;
    float px = p.x * taper;
    float d2 = (px * px + py * py) / (1.6 * 1.6);
    if (d2 >= 1.0) discard_fragment();
    float k = 1.0 - d2;
    float b = k * k * k / 0.2267;
    return float4(b, b * in.r, 0.0, 0.0);
}

// ───────────────────────── 4. condensation memory ─────────────────────────

fragment float4 fogFragment(FSOut in [[stage_in]],
                            constant Uniforms& U [[buffer(0)]],
                            texture2d<float> prevFog [[texture(0)]],
                            texture2d<float> water [[texture(1)]],
                            sampler s [[sampler(0)]]) {
    float2 uv = in.uv;
    float aspect = U.a.x;
    float2 g = float2(uv.x * aspect, uv.y);
    float dt = U.a.z;

    // condensation is uneven: patches, and heavier towards the bottom of the pane
    float maxFog = mix(0.55, 1.0, smoothstep(0.25, 0.75, fbm(g * 1.3 + 7.3, 4)));
    maxFog *= mix(0.85, 1.0, uv.y);

    float2 prev = prevFog.sample(s, uv).rg;
    float fog = prev.r;
    float wet = prev.g;
    if (U.a.w > 0.5) {
        fog = maxFog * (0.85 + 0.15 * vnoise(g * 20.0));
        wet = 0.0;
    }

    float w = water.sample(s, uv).r;

    // re-fogging: exponential approach, slower where the glass is still wet
    float rate = mix(0.6, 1.4, fbm(g * 2.7 + 3.1, 3)) * (1.0 - wet * 0.85);
    fog += (maxFog - fog) * (1.0 - exp(-dt * rate / U.d.x));

    // water (and the halo around it) wipes condensation away
    fog *= 1.0 - smoothstep(0.3, 0.95, w);
    wet = max(wet * exp(-dt / U.d.y), smoothstep(0.5, 1.0, w));

    return float4(saturate(fog), saturate(wet), 0.0, 1.0);
}

// ───────────────────────── 5. composite ─────────────────────────

// Falling rain between the window and the river: thin streaks, only visible
// where there is light behind them.
float rainCurtain(float2 g, float t, float heavy) {
    // Each streak is a drop smeared by the exposure: ~2–3 % of the screen height,
    // falling at roughly half a screen per second. The far layer is slower,
    // shorter and fainter, which gives the curtain some depth.
    // Heavy rain: far more streaks, a little faster.
    // Every column gets its own independent rhythm, speed and phase, and every
    // single drop its own offset, length and chance to be missing — so streaks
    // never line up into horizontal rows.
    const float speeds[2]  = { 0.55, 0.36 };     // screen heights per second
    const float lengths[2] = { 0.028, 0.017 };   // screen heights
    const float columns[2] = { 300.0, 460.0 };   // streak columns across the screen height
    const float gains[2]   = { 1.0, 0.55 };
    float threshold = mix(0.72, 0.12, heavy);    // share of columns that carry rain: ~28 % light, ~88 % heavy
    float total = 0.0;
    for (int L = 0; L < 2; L++) {
        float fl = float(L);
        float2 p = float2(g.x + g.y * mix(0.05, 0.08, heavy), g.y);
        float column = floor(p.x * columns[L]);
        float lx = fract(p.x * columns[L]) - 0.5;
        float3 ch = hash32(float2(column, 11.0 + fl * 3.0));       // presence, rhythm, speed
        float phase = hash12(float2(column * 1.37 + 5.3, 7.1 + fl));
        float rep = (2.5 + 2.0 * ch.y) * mix(1.0, 1.6, heavy);    // drops per screen height
        float speed = speeds[L] * (0.8 + 0.4 * ch.z) * mix(1.0, 1.15, heavy);
        float w = (p.y - t * speed) * rep + phase * 17.0;
        float k = floor(w);                                        // which drop of this column
        float3 dh = hash32(float2(column * 0.731 + k * 1.913, 3.7 + fl));
        float start = dh.x * 0.55;                                 // drop's own place in its cycle
        float len = lengths[L] * rep * (0.7 + 0.6 * dh.y);         // and its own length
        float v = fract(w) - start;
        float streak = smoothstep(0.0, len * 0.3, v) * (1.0 - smoothstep(len * 0.55, len, v));
        float present = step(mix(0.3, 0.12, heavy), dh.z);         // some drops are simply missing
        float line = 1.0 - smoothstep(0.08, 0.35, abs(lx));
        total += streak * present * line * step(threshold, ch.x) * (0.4 + 0.6 * ch.x) * gains[L];
    }
    return total;
}

struct Bead { float2 n; float mask; };

// Tiny droplets: condensation beads on the fog, or residue left in fresh trails.
Bead microDrop(float2 g, float scale, float seed, float aspect, float wetMode,
               texture2d<float> fogT, sampler s) {
    float2 p = g * scale;
    float2 id = floor(p);
    float2 f = fract(p) - 0.5;
    float3 h = hash32(id + seed);
    float rad = mix(0.12, 0.34, h.z * h.z);
    float2 c = (h.xy - 0.5) * (1.0 - 2.0 * rad);
    float2 cg = (id + 0.5 + c) / scale;
    float2 fw = fogT.sample(s, float2(cg.x / aspect, cg.y), level(0.0)).rg;
    float presence = wetMode > 0.5 ? fw.g * (1.0 - fw.r) : smoothstep(0.25, 0.8, fw.r);
    float exists = step(hash12(id * 1.37 + seed + 3.3), presence * 0.8);
    float2 d = (f - c) / rad;
    float l = length(d);
    float aa = fwidth(l) + 1e-4;
    Bead b;
    b.mask = (1.0 - smoothstep(1.0 - aa, 1.0 + aa, l)) * exists;
    b.n = d * 0.85;
    return b;
}

float3 shadeBead(float3 base, Bead b, float2 uv, float2 toUV, float strength,
                 texture2d<float> scene, sampler s) {
    if (b.mask <= 0.0) return base;
    float nz = sqrt(saturate(1.0 - dot(b.n, b.n)));
    float edge = 1.0 - nz;
    float3 col = scene.sample(s, uv - b.n * toUV * 0.02, level(0.0)).rgb;
    col *= 1.0 - smoothstep(0.25, 0.85, edge) * 0.85;
    return mix(base, col * 1.05, b.mask * strength);
}

// Airborne embers in the industrial realm: deterministic moving flecks, no textures.
float emberField(float2 g, float t) {
    float2 p = (g + float2(-t * 0.035, t * 0.055)) * 68.0;
    float2 cell = floor(p);
    float3 h = hash32(cell);
    float2 q = fract(p) - (0.25 + 0.5 * h.xy);
    float glow = exp(-dot(q,q) * 90.0);
    return glow * step(0.89, h.z) * (0.6 + 0.4 * sin(t * 2.0 + h.x * 17.0));
}

// The pane's own static noise, baked once per drawable size instead of every pixel of every
// frame: r = smudges on the glass (5-octave fbm), gb = the wet film's ripple. Pane uv space.
fragment float4 paneFragment(FSOut in [[stage_in]], constant Uniforms& U [[buffer(0)]]) {
    float2 g = float2(in.uv.x * U.a.x, in.uv.y);
    return float4(fbm(g * 4.0 + 11.0, 5), vnoise(g * 55.0), vnoise(g * 55.0 + 5.2), 1.0);
}

fragment float4 compositeFragment(FSOut in [[stage_in]],
                                  constant Uniforms& U [[buffer(0)]],
                                  texture2d<float> scene [[texture(0)]],
                                  texture2d<float> blurT [[texture(1)]],
                                  texture2d<float> water [[texture(2)]],
                                  texture2d<float> fogT  [[texture(3)]],
                                  texture2d<float> paneT [[texture(4)]],
                                  sampler s [[sampler(0)]]) {
    float2 uv = in.uv;                                   // screen: the scene behind the glass
    float2 uvG = (uv - 0.5) / U.k.z + 0.5 + U.k.xy;      // parallax: the pane, nearest layer
    float aspect = U.a.x;
    float t = U.a.y;
    float2 g = float2(uvG.x * aspect, uvG.y);
    float2 toUV = float2(1.0 / aspect, 1.0);
    float2 wt = 1.0 / U.b.zw;

    // ── water surface from the metaball field
    float2 w0 = water.sample(s, uvG).rg;
    float hL = water.sample(s, uvG - float2(wt.x, 0.0)).r;
    float hR = water.sample(s, uvG + float2(wt.x, 0.0)).r;
    float hU = water.sample(s, uvG - float2(0.0, wt.y)).r;
    float hD = water.sample(s, uvG + float2(0.0, wt.y)).r;
    float2 grad = float2((hR - hL) / (2.0 * wt.x * aspect), (hD - hU) / (2.0 * wt.y));
    float h = w0.r;
    float rLocal = w0.g / max(w0.r, 1e-4);
    float aa = max(fwidth(h), 1e-3) * 0.8;
    float dropMask = smoothstep(1.0 - aa, 1.0 + aa, h);
    float3 n = normalize(float3(-grad * rLocal * 0.5, 1.0));

    // ── glass: clear / wet film / condensation
    float2 fw = fogT.sample(s, uvG).rg;
    float wet = fw.g;
    float4 pane = paneT.sample(s, uvG);                  // static noise of the pane (see paneFragment)
    float smudge = pane.r;
    // Preserve the lower range while gradually increasing condensation above 35%.
    float condensationScale = (U.m.x > 9.5 ? 0.66 : 1.0) * (1.0 + 0.20 * smoothstep(0.35, 1.0, U.d.z));
    float fog = saturate(fw.r * U.d.z * (0.78 + 0.35 * smudge) * condensationScale);

    float2 film = (pane.gb - 0.5) * 0.005 * wet * toUV;
    float3 clearCol = scene.sample(s, uv + film).rgb * (1.0 - 0.15 * wet);

    float3 blurCol = blurT.sample(s, uv).rgb;
    float lum = dot(blurCol, float3(0.2126, 0.7152, 0.0722));
    // rain falling outside, between the window and the lights (every scene)
    // Streaks are lit by what is behind them; bright neon is compressed so the
    // light rain stays light in front of Tokyo's signs too.
    float3 rainLight = blurCol / (1.0 + lum * 1.5);
    clearCol += rainCurtain(float2(uv.x * aspect, uv.y), t, U.h.z) * rainLight * mix(1.1, 2.6, U.h.z) * U.h.z * (U.m.x > 9.5 ? 0.35 : 1.0);
    if (U.m.x > 7.5 && U.m.x < 8.5) clearCol += emberField(float2(uv.x * aspect, uv.y), t) * float3(0.8, 0.22, 0.03);
    float3 fogTint = U.m.x > 7.5 && U.m.x < 8.5 ? float3(0.019, 0.009, 0.004) : float3(0.006, 0.010, 0.012);
    float3 fogCol = blurCol * 0.8 + lum * 0.12 + fogTint; // milky scatter
    float3 glass = mix(clearCol, fogCol, fog);

    Bead b1 = microDrop(g,  90.0,  0.0, aspect, 0.0, fogT, s);
    Bead b2 = microDrop(g, 160.0, 13.7, aspect, 0.0, fogT, s);
    Bead b3 = microDrop(g, 210.0, 41.3, aspect, 1.0, fogT, s);
    glass = shadeBead(glass, b1, uv, toUV, 0.9 * U.d.z, scene, s);
    glass = shadeBead(glass, b2, uv, toUV, 0.7 * U.d.z, scene, s);
    glass = shadeBead(glass, b3, uv, toUV, 0.8, scene, s);

    // ── drops: each is a tiny inverted lens showing the sharp street
    float2 refr = uv - n.xy * toUV * (U.c.w + rLocal * 2.0);
    float3 dropCol = scene.sample(s, refr).rgb * 1.08;
    float edge = 1.0 - n.z;
    dropCol *= 1.0 - smoothstep(0.18, 0.7, edge) * 0.88;            // dark rim (total internal reflection)
    float3 L = normalize(float3(-0.35, -0.75, 0.55));
    float spec = pow(saturate(dot(n, L)), 140.0);
    dropCol += spec * (0.03 + lum * 0.8);
    float lower = saturate(n.y * 1.5) * smoothstep(0.12, 0.45, edge) * (1.0 - smoothstep(0.5, 0.8, edge));
    dropCol += lower * blurCol * 0.7;                                // back-light gathered at the lower edge

    float3 col = mix(glass, dropCol, dropMask);


    // ── camera
    col = aces(col * 1.08);
    // Subtle cool shadows and warm highlights, without crushing the dark scene.
    float gradeLuma = dot(col, float3(0.2126, 0.7152, 0.0722));
    if (U.m.x < 7.5 || U.m.x > 8.5) {
        col *= mix(float3(0.87, 1.02, 1.06), float3(1.08, 1.0, 0.94),
                   smoothstep(0.08, 0.55, gradeLuma));
    }
    float2 vc = (uv - 0.5) * float2(aspect, 1.0) / max(aspect, 1.0);
    col *= 1.0 - smoothstep(0.25, 0.85, length(vc)) * 0.45;
    float grain = hash12(in.position.xy + fract(t * 7.13) * 1000.0) - 0.5;
    col = max(col + grain * 0.004, 0.0);
    return float4(col, 1.0);
}
