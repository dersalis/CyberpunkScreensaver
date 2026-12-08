//
// Cyberpunk — procedural realms, neon infrastructure and airborne traffic.
// Based on the MIT-licensed Rain rendering primitives.
//
import Foundation
import simd

final class ProceduralMetropolis: WorldGeometry {
    private struct Craft {
        var phase: Float
        var altitude: Float
        var speed: Float
        var size: Float
        var direction: Float
        var tint: SIMD3<Float>
    }

    private let seed: UInt64
    private let realm: Realm
    private let emitter = GeometryBatch()
    private var facades: [GPUShape] = []
    private var accents: [GPUShape] = []
    private var craft: [Craft] = []
    private var aspect: Float = 0
    private var elapsed: Float = 0
    private var horizon: Float = 0.66
    private var center: Float = 0
    private var theme: Float = 0
    private(set) var opaqueShapeCount: Int = 0

    private struct Projector {
        var origin: SIMD2<Float>
        var phase: Float
        var reach: Float
        var color: SIMD3<Float>
    }

    private var projectors: [Projector] = []

    init(seed: UInt64, realm: Realm = .neonSpire) { self.seed = seed; self.realm = realm }

    var keepClockCornerClear: Bool {
        get { emitter.keepClockCornerClear }
        set { emitter.keepClockCornerClear = newValue }
    }

    var sceneParams: SIMD4<Float> {
        SIMD4(center, horizon, theme, Float(seed % 4096) / 4096)
    }

    private func quad(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> [SIMD2<Float>] {
        [SIMD2(x, y), SIMD2(x + w, y), SIMD2(x + w, y + h), SIMD2(x, y + h)]
    }

    private func facade(_ x: Float, _ y: Float, _ w: Float, _ h: Float,
                        depth: Float, rng: inout SeededRandom) {
        let q = quad(x, y, w, h)
        let rows = max(4, floor(h * 55))
        let columns = max(3, floor(w * 42))
        facades.append(GPUShape(a: SIMD4(q[0].x, q[0].y, q[1].x, q[1].y),
                                b: SIMD4(q[2].x, q[2].y, q[3].x, q[3].y),
                                c: SIMD4(rng.range(0, 100), rng.range(0.13, 0.38) * (realm == .ashfall ? 0.26 : 1),
                                         rng.range(0.02, 0.12), rng.range(0.22, 0.6) * (1 - 0.6 * depth)),
                                d: SIMD4(3 + 0.48 * depth, columns, rows, 0)))
    }

    private func tube(_ a: SIMD2<Float>, _ b: SIMD2<Float>, tint: SIMD3<Float>,
                      level: Float, width: Float = 0.004) {
        accents.append(.tube(a, b, width: width, color: tint, intensity: level))
    }

    private func rebuild() {
        var rng = SeededRandom(seed: seed)
        facades.removeAll(keepingCapacity: true)
        accents.removeAll(keepingCapacity: true)
        craft.removeAll(keepingCapacity: true)
        horizon = rng.range(0.60, 0.70)
        center = aspect * rng.range(0.43, 0.57)
        theme = rng.unit()
        let palette = NoirArtDirection.palette(for: realm)
        projectors.removeAll(keepingCapacity: true)
        // Three depth bands, back to front. The distant layers disappear in coloured haze.
        for band in 0..<3 {
            let z = Float(band)
            let base = horizon + z * 0.18
            var x: Float = -0.10
            while x < aspect + 0.10 {
                let w = rng.range(0.035, 0.085) * (1 + z * 0.9)
                let height = rng.range(0.10, 0.32) * (1 + z * 0.35) * (realm == .ashfall ? 0.62 : 1)
                facade(x, base - height, w, height, depth: 0.84 - z * 0.27, rng: &rng)
                x += w * rng.range(0.86, 1.15)
            }
        }
        // A deep, compressed skyline with monumental stepped industrial masses.
        // Layers are generated far-to-near so silhouettes occlude distant architecture.
        if realm == .neonSpire {
            for index in 0..<4 {
                let x = aspect * (0.13 + Float(index) * 0.23) - aspect * 0.09
                let baseWidth = min(0.38, aspect * 0.21)
                let baseY = horizon + 0.18
                let towerHeight = rng.range(0.28, 0.49)
                for tier in 0..<4 {
                    let level = Float(tier)
                    let w = baseWidth * (1 - 0.17 * level)
                    let y = baseY - towerHeight * (0.57 + 0.13 * level)
                    facade(x + (baseWidth - w) * 0.5, y, w,
                           baseY - y, depth: 0.39, rng: &rng)
                }
                let crown = baseY - towerHeight * 0.96
                let mast = x + baseWidth * 0.5
                tube(SIMD2(mast, crown), SIMD2(mast, crown - 0.06),
                     tint: NoirArtDirection.coldWhite, level: 0.23, width: 0.002)
            }
        }
        // Monumental foreground towers framing an open central air corridor.
        for i in 0..<(realm == .ashfall ? 4 : 6) {
            let perSide = realm == .ashfall ? 2 : 3
            let side: Float = i < perSide ? -1 : 1
            let rank = Float(i % perSide)
            let w = min(aspect * 0.18, rng.range(0.14, 0.27))
            let x = center + side * aspect * (0.23 + rank * 0.105) - w * 0.5
            let top = rng.range(0.02, 0.33) - rank * 0.025 + (realm == .ashfall ? 0.29 : 0)
            let color = palette[(i + Int(theme * 3)) % palette.count]
            let bottom: Float = 1.12
            facade(x, top, w, bottom - top, depth: 0.08, rng: &rng)
            if realm == .ashfall {
                let brokenWidth = w * rng.range(0.25, 0.54)
                facade(x + w * 0.15, top - 0.055, brokenWidth, 0.06, depth: 0.08, rng: &rng)
                tube(SIMD2(x + w * 0.12, top - 0.025), SIMD2(x + w * 0.68, top + 0.018),
                     tint: color, level: 0.25, width: 0.003)
                continue
            }
            // Roof crown, recessed vertical fins, illuminated segmented billboard.
            tube(SIMD2(x + 0.008, top + 0.008), SIMD2(x + w - 0.008, top + 0.008),
                 tint: color, level: 0.7, width: 0.005)
            let edge = side < 0 ? x + w - 0.012 : x + 0.012
            tube(SIMD2(edge, top + 0.045), SIMD2(edge, min(0.92, top + 0.42)),
                 tint: color, level: 0.45)
            let signX = x + w * 0.16
            let signY = top + 0.09
            let signH: Float = realm == .neonSpire ? 0.11 : 0.065
            accents.append(.panel(quad(signX, signY, w * 0.68, signH),
                                  color: color, intensity: 0.95, pattern: -1))
            for line in 0..<4 {
                let y = signY + 0.012 + Float(line) * (signH * 0.21)
                // Geometric signal bands rather than existing brands, text or film characters.
                let end = signX + w * (0.45 + 0.10 * Float(line % 2))
                tube(SIMD2(signX + w * 0.06, y), SIMD2(end, y),
                     tint: NoirArtDirection.coldWhite, level: 0.65, width: 0.002)
            }
            if realm == .neonSpire && i % 2 == 0 {
                projectors.append(Projector(origin: SIMD2(x + w * 0.50, top + 0.012),
                                            phase: rng.range(0, 6.28), reach: rng.range(0.28, 0.62),
                                            color: i.isMultiple(of: 4) ? NoirArtDirection.sodium : NoirArtDirection.coldWhite))
            }
        }
        // Elevated neon transit links in the lower third.
        for i in 0..<(realm == .ashfall ? 1 : 3) {
            let y = horizon + 0.15 + Float(i) * 0.07
            let tint = palette[i % palette.count]
            tube(SIMD2(-0.1, y + 0.025), SIMD2(aspect + 0.1, y - 0.025),
                 tint: tint, level: 0.45, width: 0.006)
        }
        for i in 0..<(realm == .ashfall ? 4 : 12) {
            craft.append(Craft(phase: rng.unit(), altitude: rng.range(0.25, 0.79),
                               speed: rng.range(0.012, 0.05), size: rng.range(0.012, 0.048),
                               direction: i.isMultiple(of: 2) ? 1 : -1,
                               tint: palette[i % palette.count]))
        }
    }

    func update(dt: Float, aspect newAspect: Float) {
        guard newAspect.isFinite, newAspect > 0 else { return }
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            emitter.aspect = aspect
            rebuild()
        }
        elapsed += dt
        emitter.begin()
        for f in facades { emitter.shape(f) }
        opaqueShapeCount = emitter.shapes.count
        for (i, a) in accents.enumerated() {
            var s = a
            s.c.w *= 0.87 + 0.13 * sin(elapsed * 0.8 + Float(i) * 1.7)
            emitter.shape(s)
        }
        // Slow searchlights sweep the rain-laden air without strobing.
        for light in projectors {
            let angle = sin(elapsed * 0.085 + light.phase)
            let end = light.origin + SIMD2(angle * light.reach * 0.85, -light.reach)
            emitter.shape(NoirArtDirection.projector(origin: light.origin, end: end,
                                                       width: 0.06, color: light.color, intensity: 0.075))
        }
        // Air traffic is deliberately slow, with paired navigation lights and restrained trails.
        for (i, vehicle) in craft.enumerated() {
            let p = (vehicle.phase + elapsed * vehicle.speed).truncatingRemainder(dividingBy: 1)
            let u = vehicle.direction > 0 ? p : 1 - p
            let x = u * (aspect + 0.30) - 0.15
            let y = vehicle.altitude + sin(elapsed * 0.19 + Float(i)) * 0.012
            if keepClockCornerClear && x > aspect - 0.65 && y < 0.35 { continue }
            let w = vehicle.size
            let pos = SIMD2(x, y)
            let nose = pos + SIMD2(vehicle.direction * w, 0)
            let tail = pos - SIMD2(vehicle.direction * w * 0.8, 0)
            emitter.shape(.tube(tail, nose, width: 0.003, color: vehicle.tint, intensity: 0.85))
            emitter.shape(.tube(tail, tail - SIMD2(vehicle.direction * w * 2.8, 0),
                                width: 0.0015, color: vehicle.tint, intensity: 0.11))
            emitter.light(nose.x, nose.y, 0.016, 0.72, NoirArtDirection.coldWhite, Float(i) * 0.06)
            emitter.light(tail.x, tail.y, 0.013, 0.75, vehicle.tint, Float(i) * 0.13)
        }
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        emitter.writeLights(into: p, capacity: capacity)
    }
    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        emitter.writeShapes(into: p, capacity: capacity)
    }
}
