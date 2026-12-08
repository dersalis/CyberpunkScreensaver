import Foundation
import simd

/// Original cinematic palette. All colours and geometry are procedural; no film assets.
enum NoirArtDirection {
    static let sodium = SIMD3<Float>(1.0, 0.49, 0.13)
    static let petrol = SIMD3<Float>(0.12, 0.66, 0.67)
    static let coldWhite = SIMD3<Float>(0.65, 0.84, 0.92)
    static let crimson = SIMD3<Float>(0.92, 0.12, 0.11)
    static let paleAmber = SIMD3<Float>(1.0, 0.76, 0.41)

    static func palette(for realm: Realm) -> [SIMD3<Float>] {
        switch realm {
        case .neonStreets, .neonSpire: return [petrol, sodium, coldWhite, crimson, paleAmber]
        case .ashfall: return [sodium, SIMD3(0.82, 0.40, 0.12), SIMD3(0.45, 0.19, 0.08)]
        }
    }

    /// A tapered volume proxy. Kind 6 is an additive projector, never an opaque object.
    static func projector(origin: SIMD2<Float>, end: SIMD2<Float>, width: Float,
                          color: SIMD3<Float>, intensity: Float) -> GPUShape {
        let delta = end - origin
        let magnitude = max(simd_length(delta), 0.0001)
        let unit = delta / magnitude
        let perpendicular = SIMD2(-unit.y, unit.x)
        let tip = perpendicular * width
        let base = perpendicular * 0.003
        return .panel([end - tip, end + tip, origin + base, origin - base],
                      color: color, intensity: intensity, kind: 6)
    }
}
