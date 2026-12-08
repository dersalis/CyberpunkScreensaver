import simd

/// A few continuous flight paths high above the street, beyond the distant bridge.
struct StreetAircraft {
    static let hullFaces = 3
    static let navigationLights = 2

    private let phase: Float
    private let speed: Float
    private let altitude: Float
    private let depth: Float
    private let length: Float

    static func flights(seed: UInt64) -> [StreetAircraft] {
        var rng = SeededRandom(seed: seed ^ 0xCE38_F084_6FC1_A1B9)
        return (0..<3).map { index in
            StreetAircraft(phase: Float(index) * 2.86 + rng.range(-0.17, -0.13),
                           speed: rng.range(0.11, 0.19),
                           altitude: 46 + Float(index) * 7 + rng.range(-1, 1),
                           depth: 86 + Float(index) * 7 + rng.range(-2, 2),
                           length: rng.range(2.9, 4.1))
        }
    }

    func write(at elapsed: Float, hull: Int, lights: Int, into geometry: inout [GPUShape]) {
        let angle = elapsed * speed + phase
        let heading: Float = cos(angle) < 0 ? -1 : 1
        let center = SIMD3<Float>(sin(angle) * 54, altitude + 1.65 * sin(angle * 2), depth + 5.2 * cos(angle))
        let nose = center + SIMD3(heading * length * 0.55, -0.07, 0)
        let tail = center - SIMD3(heading * length * 0.49, -0.04, 0)
        let roof = center + SIMD3(-heading * length * 0.16, 0.34, 0.12)

        geometry[hull] = .streetFace(tail, nose, tail + SIMD3(0, -0.28, 0.27), material: 7, tint: 0.24)
        geometry[hull + 1] = .streetFace(tail, roof, tail + SIMD3(heading * length * 0.52, -0.08, 0),
                                  material: 7, tint: 0.47)
        geometry[hull + 2] = .streetFace(roof, nose, roof - SIMD3(heading * length * 0.13, 0.20, -0.24),
                                  material: 7, tint: 0.33)

        let front = nose + SIMD3(-heading * 0.33, -0.07, -0.25)
        let rear = tail + SIMD3(heading * 0.03, -0.05, -0.25)
        geometry[lights] = navigationLight(at: front, width: 0.58, height: 0.28,
                                          color: SIMD3(0.19, 0.69, 1.0), strength: 2.65)
        geometry[lights + 1] = navigationLight(at: rear, width: 0.38, height: 0.23,
                                              color: SIMD3(1.0, 0.14, 0.055), strength: 2.20)
    }

    private func navigationLight(at point: SIMD3<Float>, width: Float, height: Float,
                                 color: SIMD3<Float>, strength: Float) -> GPUShape {
        let base = point - SIMD3(width / 2, height / 2, 0)
        return .streetPositionLight(base, width: width, height: height, kind: 4,
                                    seed: phase, color: color, strength: strength)
    }
}
