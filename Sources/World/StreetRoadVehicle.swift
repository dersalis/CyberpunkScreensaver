import Foundation
import simd

/// One ground vehicle at a time, travelling away from the camera in its own lane.
struct StreetRoadVehicle {
    static var hullFaces: Int { model.body.count }
    static var tailLights: Int { model.lights.count }
    private static let duration: Float = 22
    private static let model = StreetRoadVehicleModel()

    private var rng: SeededRandom
    private var departure: Float
    private var lane: Float = 1.35

    init(seed: UInt64) {
        var schedule = SeededRandom(seed: seed ^ 0x7D45_0D0E_DD15_97C4)
        departure = schedule.range(8, 14)
        rng = schedule
    }

    mutating func write(at elapsed: Float, hull: Int, lights: Int, into geometry: inout [GPUShape]) {
        while elapsed >= departure + Self.duration {
            departure += Self.duration + rng.range(43, 82)
            lane = rng.range(1.15, 1.48)
        }
        let driveTime = elapsed - departure
        // Ease the car into its lane as it enters the shot. Inactive geometry is
        // entirely behind the near plane, without any change to the batch size.
        let z: Float = driveTime < 0 ? -8 : 0.4 + driveTime * 7.5
        let merge = exp(-max(0, driveTime) * 0.77) * 0.56
        let origin = SIMD3(lane + merge, 0, z)
        let yaw = atan2(-0.77 * merge, 7.5)
        let sine = sin(yaw), cosine = cos(yaw)
        func transform(_ point: SIMD4<Float>) -> SIMD4<Float> {
            SIMD4(cosine * point.x + sine * point.z + origin.x, point.y,
                  cosine * point.z - sine * point.x + origin.z, point.w)
        }

        for (index, var face) in Self.model.body.enumerated() {
            face.a = transform(face.a)
            face.b = transform(face.b)
            face.c = transform(face.c)
            geometry[hull + index] = face
        }

        let distanceGain = max(0, min(1, (165 - z) / 42))
        for (index, var light) in Self.model.lights.enumerated() {
            light.a = transform(light.a)
            light.b = transform(light.b)
            light.c = transform(light.c)
            light.c.w *= distanceGain
            geometry[lights + index] = light
        }
    }
}

private struct StreetRoadVehicleModel {
    private typealias Point = SIMD3<Float>
    private(set) var body: [GPUShape] = []
    private(set) var lights: [GPUShape] = []

    init() {
        // The hull grows into wide rear shoulders, then tapers into a short
        // wedge. Each station defines real panel corners, including the bevels.
        let rear = hullRing(z: 0.04, width: 0.80, deck: 0.71, sill: 0.24)
        let shoulder = hullRing(z: 0.42, width: 1.01, deck: 0.84, sill: 0.25)
        let waist = hullRing(z: 1.55, width: 0.91, deck: 0.79, sill: 0.26)
        let frontFender = hullRing(z: 3.14, width: 0.94, deck: 0.67, sill: 0.25)
        let nose = hullRing(z: 4.12, width: 0.76, deck: 0.52, sill: 0.29)
        join(rear, shoulder, trim: 0.45)
        join(shoulder, waist, trim: 0.50)
        join(waist, frontFender, trim: 0.43)
        join(frontFender, nose, trim: 0.48)
        cap(rear, tint: 0.29)
        cap(nose, tint: 0.35)

        let rearGlass = roofRing(z: 0.60, width: 0.70, base: 0.81, top: 0.86)
        let rearRoof = roofRing(z: 1.56, width: 0.60, base: 0.79, top: 1.24)
        let frontRoof = roofRing(z: 2.45, width: 0.60, base: 0.73, top: 1.19)
        let windshield = roofRing(z: 3.25, width: 0.71, base: 0.65, top: 0.70)
        cabin(rearGlass, rearRoof, topMaterial: 5)
        cabin(rearRoof, frontRoof, topMaterial: 8)
        cabin(frontRoof, windshield, topMaterial: 5)

        for side: Float in [-1, 1] {
            for z: Float in [0.34, 3.02] {
                let x = side * (z < 1 ? 0.91 : 0.87)
                let tire = Point(x, 0.015, z)
                body.append(.streetFace(tire, tire + Point(0, 0, 0.72), tire + Point(0, 0.72, 0),
                                          material: 9, tint: 0.35))
                let tread = Point(min(x, x - side * 0.25), 0.045, z - 0.012)
                body.append(.streetFace(tread, tread + Point(0.25, 0, 0), tread + Point(0, 0.63, 0),
                                          material: 9, tint: 0.16))
            }
        }

        // Recessed rear grille, a segmented low light bar and small, angled
        // marker strips on the outer panels. The shapes use the normal HDR pass.
        let grille = Point(-0.56, 0.52, 0.007)
        body.append(.streetFace(grille, grille + Point(1.12, 0, 0), grille + Point(0, 0.13, 0),
                                  material: 10, tint: 0.58))
        for segment in 0..<4 {
            let origin = Point(-0.66 + Float(segment) * 0.34, 0.343, 0.002)
            lights.append(.streetPositionLight(origin, width: 0.28, height: 0.053, kind: 5, seed: 0,
                                               color: Point(1.0, 0.031, 0.058), strength: 3.2))
        }
        for side: Float in [-1, 1] {
            let start = Point(side * 0.68, 0.43, 0.003)
            let end = Point(side * 0.87, 0.51, 0.27)
            lights.append(GPUShape(a: SIMD4(start, 5), b: SIMD4(end, 0),
                                   c: SIMD4(start + Point(0, 0.058, 0), 2.65),
                                   d: SIMD4(0, 1.0, 0.052, 0.049)))
        }

        let ground = Point(-1.16, 0.007, -0.22)
        body.append(.streetFace(ground, ground + Point(2.32, 0, 0), ground + Point(0, 0, 4.70),
                                  material: 11, tint: 0))
    }

    private func hullRing(z: Float, width: Float, deck: Float, sill: Float) -> [Point] {
        let middle = sill + (deck - sill) * 0.61
        return [Point(-width * 0.70, sill, z), Point(-width, middle, z),
                Point(-width * 0.78, deck, z), Point(width * 0.78, deck, z),
                Point(width, middle, z), Point(width * 0.70, sill, z)]
    }

    private func roofRing(z: Float, width: Float, base: Float, top: Float) -> [Point] {
        [Point(-width, base, z), Point(-width * 0.77, top, z),
         Point(width * 0.77, top, z), Point(width, base, z)]
    }

    private mutating func join(_ a: [Point], _ b: [Point], trim: Float) {
        for edge in 0..<(a.count - 1) {
            let tint = edge == 2 ? trim + 0.23 : (edge == 1 || edge == 3 ? trim : trim - 0.23)
            panel(a[edge], a[edge + 1], b[edge], b[edge + 1], material: 8, tint: tint)
        }
    }

    private mutating func cabin(_ a: [Point], _ b: [Point], topMaterial: Float) {
        for edge in 0..<(a.count - 1) {
            panel(a[edge], a[edge + 1], b[edge], b[edge + 1],
                  material: edge == 1 ? topMaterial : 5, tint: edge == 1 ? 0.67 : 0.34)
        }
    }

    private mutating func cap(_ ring: [Point], tint: Float) {
        for index in 1..<(ring.count - 1) {
            body.append(.streetFace(ring[0], ring[index], ring[index + 1],
                                      material: 8, tint: tint, triangle: true))
        }
    }

    private mutating func panel(_ a: Point, _ b: Point, _ c: Point, _ d: Point, material: Float, tint: Float) {
        body.append(.streetFace(a, b, c, material: material, tint: tint, triangle: true))
        body.append(.streetFace(d, c, b, material: material, tint: tint, triangle: true))
    }
}
