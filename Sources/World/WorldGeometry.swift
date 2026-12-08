//
//  WorldGeometry.swift
//  Cyberpunk
//
//  What lies behind the glass. Every scene produces, each frame:
//   • bokeh lights  – out-of-focus point lights, drawn as aperture-shaped discs
//   • shapes        – neon tubes, glowing panels and reflection streaks; drawn into
//                     their own layer, then blurred at three radii and added to the scene
//  The background itself (sky, buildings, water…) is painted by the scene shader.
//

import Foundation
import simd

enum Realm: String, CaseIterable, Codable, Identifiable {
    // Keep the first slot's stored identifier so choosing it in a previous
    // build opens its replacement without resetting the rest of the preferences.
    case neonStreets = "rainyMetropolis"
    case neonSpire, ashfall
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        let stored = try value.decode(String.self)
        if stored == "orbitalDocks" {
            self = .neonStreets
        } else if let realm = Realm(rawValue: stored) {
            self = realm
        } else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unknown scene: \(stored)")
        }
    }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .neonStreets: return "Opustoszała ulica"
        case .neonSpire: return "Neon Spire"
        case .ashfall: return "Ashfall"
        }
    }
    var subtitle: String {
        let pl = Locale.current.language.languageCode?.identifier == "pl"
        switch self {
        case .neonStreets: return pl ? "Pusta ulica · odległy ruch" : "Empty street · distant traffic"
        case .neonSpire: return pl ? "Megamiasto neo-noir · bursztyn i petrol" : "Neo-noir megacity · amber & petrol"
        case .ashfall: return pl ? "Ruiny · żar i bursztyn" : "Industrial ruins · embers & amber"
        }
    }
    var symbol: String {
        switch self {
        case .neonStreets: return "road.lanes"
        case .neonSpire: return "building.2.fill"
        case .ashfall: return "flame.fill"
        }
    }
    var shaderParams: SIMD4<Float> {
        switch self {
        case .neonStreets: return SIMD4(10, 1, 0.24, 0.17)
        case .neonSpire: return SIMD4(7, 0.85, 0.50, 0.30)
        case .ashfall: return SIMD4(8, 0.70, 0.32, 0.42)
        }
    }
}

/// Layout must match `ShapeInstance` in Atmosphere.metal.
/// Kinds: 0 panel, 1 tube, 2 water streak, 3 facade, 4 glare, 5 solid, 6 searchlight.
/// Street faces use a separate pipeline with the same stride. Their a/b/c.xyz
/// carry three world-space corners, a.w is the material and b.w is its seed.
struct GPUShape {
    var a: SIMD4<Float> // p0.xy, p1.xy (glass units)
    var b: SIMD4<Float> // p2.xy, p3.xy
    var c: SIMD4<Float> // rgb, intensity
    var d: SIMD4<Float> // kind (0 panel, 1 tube, 2 water streak, 3 facade, 4 glare), width, pattern, reflection

    static func streetFace(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>,
                           material: Float, tint: Float, triangle: Bool = false) -> GPUShape {
        GPUShape(a: SIMD4(a, material), b: SIMD4(b, tint), c: SIMD4(c, 0), d: SIMD4(8, triangle ? 1 : 0, 0, 0))
    }

    static func streetPositionLight(_ origin: SIMD3<Float>, width: Float, height: Float, kind: Float,
                                    seed: Float, color: SIMD3<Float>, strength: Float) -> GPUShape {
        GPUShape(a: SIMD4(origin, kind), b: SIMD4(origin + SIMD3(width, 0, 0), seed),
                 c: SIMD4(origin + SIMD3(0, height, 0), strength), d: SIMD4(0, color.x, color.y, color.z))
    }

    static func tube(_ p0: SIMD2<Float>, _ p1: SIMD2<Float>, width: Float,
                     color: SIMD3<Float>, intensity: Float, reflection: Bool = false) -> GPUShape {
        GPUShape(a: SIMD4(p0.x, p0.y, p1.x, p1.y), b: .zero,
                 c: SIMD4(color.x, color.y, color.z, intensity),
                 d: SIMD4(1, width, 0, reflection ? 1 : 0))
    }

    /// Corners in order around the panel. `pattern` > 0: lettering rows; −1/−2: two halves of an LED screen.
    static func panel(_ p: [SIMD2<Float>], color: SIMD3<Float>, intensity: Float,
                      pattern: Float = 0, reflection: Bool = false, kind: Float = 0) -> GPUShape {
        GPUShape(a: SIMD4(p[0].x, p[0].y, p[1].x, p[1].y), b: SIMD4(p[2].x, p[2].y, p[3].x, p[3].y),
                 c: SIMD4(color.x, color.y, color.z, intensity),
                 d: SIMD4(kind, 0, pattern, reflection ? 1 : 0))
    }
}

protocol WorldGeometry: AnyObject {
    /// Passed to the scene shader as `U.e`.
    var sceneParams: SIMD4<Float> { get }
    var keepClockCornerClear: Bool { get set }
    func update(dt: Float, aspect: Float)
    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int
    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int
    /// The first this many shapes are opaque (drawn far to near), the rest additive.
    var opaqueShapeCount: Int { get }
}

extension WorldGeometry {
    var opaqueShapeCount: Int { 0 }
}

/// Collects one frame's lights and shapes, culling what is off screen
/// (and, with the neon clock on, keeping its corner free of street lights).
final class GeometryBatch {
    static let maxLights = 512
    static let maxShapes = 8192

    private(set) var lights: [GPUBokeh] = []
    private(set) var shapes: [GPUShape] = []
    var aspect: Float = 16.0 / 9.0
    var keepClockCornerClear = false

    init() {
        lights.reserveCapacity(Self.maxLights)
        shapes.reserveCapacity(Self.maxShapes)
    }

    func begin() {
        lights.removeAll(keepingCapacity: true)
        shapes.removeAll(keepingCapacity: true)
    }

    func light(_ x: Float, _ y: Float, _ r: Float, _ intensity: Float, _ color: SIMD3<Float>, _ seed: Float) {
        guard intensity > 0.004, r > 0.001, lights.count < Self.maxLights else { return }
        guard x > -r, x < aspect + r, y > -r, y < 1 + r else { return }
        if keepClockCornerClear && x > aspect - 0.62 && y < 0.33 { return }
        lights.append(GPUBokeh(a: SIMD4(x, y, r, intensity), b: SIMD4(color.x, color.y, color.z, seed)))
    }

    func shape(_ s: GPUShape) {
        guard shapes.count < Self.maxShapes, s.c.w > 0.002 else { return }
        shapes.append(s)
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        let n = min(capacity, lights.count)
        for i in 0..<n { p[i] = lights[i] }
        return n
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        let n = min(capacity, shapes.count)
        for i in 0..<n { p[i] = shapes[i] }
        return n
    }
}
