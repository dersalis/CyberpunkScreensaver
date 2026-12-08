import simd

// Layouts must match Atmosphere.metal
struct AtmosphereUniforms {
    var a: SIMD4<Float> // aspect, time, dt, fogInit
    var b: SIMD4<Float> // drawableW, drawableH, waterW, waterH
    var c: SIMD4<Float> // luminosity, street clock content fraction XY, refraction
    var d: SIMD4<Float> // fogTau, wetTau, fogStrength, seed
    var e: SIMD4<Float> // scene parameters; street: eye height, horizon, focal length, seed
    var f: SIMD4<Float> // parallax: street offset (uv), Neon Streets translation (m) or bokeh offset
    var k: SIMD4<Float> // parallax: glass offset (uv), glass zoom, street zoom
    var g: SIMD4<Float> // clock region (legacy), or street mirror pass flag and target size XY
    var h: SIMD4<Float> // neon clock brightness (flicker), clock enabled, heavy rain, drop squash (raked pane)
    var m: SIMD4<Float> // realm: kind (7 Neon Spire, 8 Ashfall, 10 Neon Streets), shape-layer weights: sharp, soft, haze
}

struct GPUDrop {
    var a: SIMD4<Float> // x, y, radius, stretch
    var b: SIMD4<Float> // vx, vy, -, -
}

struct GPUBokeh {
    var a: SIMD4<Float> // x, y, radius, intensity
    var b: SIMD4<Float> // r, g, b, seed
}
