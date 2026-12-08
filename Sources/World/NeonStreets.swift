import simd

final class NeonStreets: WorldGeometry {
    static let eyeHeight: Float = 1.7
    static let horizon: Float = 0.82
    static let focalLength: Float = 0.86

    private var geometry: [GPUShape]
    private let buildings: Int
    private let aircraft: [StreetAircraft]
    private var roadVehicle: StreetRoadVehicle
    private var elapsed: Float = 0
    let sceneParams: SIMD4<Float>
    var keepClockCornerClear = false
    let opaqueShapeCount: Int

    init(seed: UInt64) {
        var generator = StreetGeometryGenerator(seed: seed)
        let (staticGeometry, buildingCount) = generator.build()
        buildings = buildingCount
        aircraft = StreetAircraft.flights(seed: seed)
        roadVehicle = StreetRoadVehicle(seed: seed)
        opaqueShapeCount = buildings + aircraft.count * StreetAircraft.hullFaces + StreetRoadVehicle.hullFaces
        let reserved = GPUShape(a: .zero, b: .zero, c: .zero, d: .zero)
        geometry = staticGeometry
        geometry.insert(contentsOf: repeatElement(reserved, count: opaqueShapeCount - buildings), at: buildings)
        geometry.append(contentsOf: repeatElement(reserved, count: aircraft.count * StreetAircraft.navigationLights + StreetRoadVehicle.tailLights))
        sceneParams = SIMD4(Self.eyeHeight, Self.horizon, Self.focalLength, Float(seed % 4096) / 4096)
        placeTraffic()
    }

    func update(dt: Float, aspect: Float) {
        elapsed += dt
        placeTraffic()
    }

    private func placeTraffic() {
        let roadLightStart = geometry.count - StreetRoadVehicle.tailLights
        let lightStart = roadLightStart - aircraft.count * StreetAircraft.navigationLights
        for (index, vehicle) in aircraft.enumerated() {
            vehicle.write(at: elapsed, hull: buildings + index * StreetAircraft.hullFaces,
                          lights: lightStart + index * StreetAircraft.navigationLights, into: &geometry)
        }
        roadVehicle.write(at: elapsed, hull: opaqueShapeCount - StreetRoadVehicle.hullFaces,
                          lights: roadLightStart, into: &geometry)
    }
    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int { 0 }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        let count = min(max(capacity, 0), geometry.count)
        guard count > 0 else { return 0 }
        geometry.withUnsafeBufferPointer { source in
            p.update(from: source.baseAddress!, count: count)
        }
        return count
    }
}

private struct StreetGeometryGenerator {
    // Surface IDs are shared with streetFragment. Coordinates are in metres,
    // with +y pointing up and +z running towards the end of the street.
    private enum Surface: Float {
        case asphalt, paving, facade, metal, shutter, glazing, skyline
    }

    private enum Emission: Float {
        case strip, lettering, wash, clock
    }

    private typealias Point = SIMD3<Float>

    private struct Fixture {
        let color: SIMD3<Float>
        let seed: Float
        let strength: Float
        let profile: Float
    }

    private static let cyan = SIMD3<Float>(0.016, 0.76, 1)
    private static let magenta = SIMD3<Float>(1, 0.014, 0.23)
    private static let blue = SIMD3<Float>(0.07, 0.25, 1)
    private static let amber = SIMD3<Float>(1, 0.29, 0.035)
    private static let accents: [SIMD3<Float>] = [
        SIMD3(0.018, 0.79, 0.35), // jade
        SIMD3(1.0, 0.47, 0.035), // amber
        SIMD3(0.38, 0.13, 1.0),  // violet
        SIMD3(1.0, 0.065, 0.055), // vermilion
        SIMD3(0.10, 0.39, 1.0),  // cobalt
        SIMD3(1.0, 0.73, 0.43),  // warm white
    ]
    private var accentIndex: Int
    private var rng: SeededRandom
    private var lightRNG: SeededRandom
    private var shapes: [GPUShape] = []
    private var emissive: [GPUShape] = []

    init(seed: UInt64) {
        accentIndex = Int(seed % UInt64(Self.accents.count))
        rng = SeededRandom(seed: seed)
        lightRNG = SeededRandom(seed: seed ^ 0xD6E8_FEB8_6659_FD93)
    }

    mutating func build() -> ([GPUShape], Int) {
        shapes.reserveCapacity(1600)
        box(Point(-48, -0.22, 0.25), Point(48, 0, 205), .asphalt, 0.2)

        for sign: Float in [-1, 1] {
            sidewalk(sign)
            var z: Float = 3
            while z < 104 {
                let frontage = rng.range(7, 14)
                let inset = rng.range(5.85, 6.75)
                let height = rng.range(19, 38)
                building(sign, inset: inset, z: z, length: frontage, height: height)
                signs(sign, inset: inset, z: z, length: frontage)
                z += frontage + rng.range(0.35, 2.40)
            }
        }

        for (x, z): (Float, Float) in [(-4.45, 9.5), (4.45, 15.0), (-4.2, 24), (4.5, 39), (-4.2, 54)] {
            gateway(x: x, z: z, width: z < 20 ? 2.9 : 2.6)
        }

        bridge(z: 27, height: 8.7)
        bridge(z: 63, height: 8.1)
        for (z, height): (Float, Float) in [(12.5, 14), (26.5, 10.1), (29, 8.6), (64, 9.4)] {
            cable(z: z, height: height, sag: rng.range(0.45, 1.8))
        }

        for index in 0..<38 {
            let z = rng.range(96, 182)
            let x = rng.range(-51, 51)
            let width = rng.range(3.2, 10)
            let height = rng.range(18, 68) + (index.isMultiple(of: 7) ? 56 : 0)
            let seed = rng.unit()
            box(Point(x, 0, z), Point(x + width, height, z + width), .skyline, seed)
            if index.isMultiple(of: 5) {
                let light = fixture(index.isMultiple(of: 2) ? Self.cyan : Self.magenta, strength: 1.65)
                emit(Point(x + width * 0.28, height * 0.42, z - 0.03),
                     Point(x + width * 0.43, height * 0.42, z - 0.03),
                     Point(x + width * 0.28, height * 0.83, z - 0.03), .lettering, light)
            }
            if index.isMultiple(of: 3) {
                box(Point(x + width * 0.2, height, z + 1),
                    Point(x + width * 0.72, height + rng.range(7, 18), z + width - 0.4), .skyline, seed)
            }
        }
        return (shapes + emissive, shapes.count)
    }

    private mutating func sidewalk(_ side: Float) {
        block(side, inside: 3.05, outside: 8.4, y: 0.14, top: 0.17, z: 0.3, end: 113, .paving, 0.3)
        block(side, inside: 3.02, outside: 3.24, y: 0, top: 0.21, z: 0.3, end: 113, .metal, 0.4)
        for z in stride(from: Float(3), to: 85, by: 4.7) {
            block(side, inside: 3.36, outside: 4.15, y: 0.174, top: 0.183, z: z, end: z + 0.45, .shutter, 0.7)
        }
    }

    private mutating func building(_ side: Float, inset: Float, z: Float, length: Float, height: Float) {
        let seed = rng.unit()
        let end = z + length
        block(side, inside: inset, outside: inset + 8.7, y: 0.17, top: height * 0.74, z: z, end: end, .facade, seed)
        block(side, inside: inset + 0.8, outside: inset + 7.7, y: height * 0.73, top: height,
              z: z + 0.8, end: end - 0.65, .facade, seed + 0.11)
        block(side, inside: inset + 1.6, outside: inset + 6.4, y: height - 0.2, top: height + 1.1,
              z: z + 1.7, end: end - 1.4, .metal, seed)
        for y in stride(from: Float(4.05), to: height * 0.7, by: 4.1) {
            block(side, inside: inset - 0.32, outside: inset, y: y, top: y + 0.20,
                  z: z + 0.10, end: end - 0.1, .metal, seed)
        }
        for dz in stride(from: Float(0.6), to: length - 1.55, by: 2.1) {
            let door = z + dz
            block(side, inside: inset - 0.13, outside: inset, y: 0.22, top: 3.55,
                  z: door, end: door + 1.55, .metal, seed)
            let surface: Surface = rng.chance(0.35) ? .glazing : .shutter
            block(side, inside: inset - 0.17, outside: inset - 0.12, y: 0.32, top: 3.36,
                  z: door + 0.14, end: door + 1.41, surface, rng.unit())
        }
        block(side, inside: inset - 0.8, outside: inset, y: 3.72, top: 3.97,
              z: z + 0.16, end: end - 0.18, .metal, seed)
        pipe(side: side, inset: inset - 0.54, z: z + 0.20, end: end - 0.15, y: seed > 0.45 ? 5.65 : 3.95)
        block(side, inside: inset - 0.39, outside: inset, y: 2.7, top: height * 0.73,
              z: end - 0.73, end: end - 0.48, .metal, seed)
    }

    private mutating func fixture(_ color: SIMD3<Float>, strength: Float) -> Fixture {
        let roll = lightRNG.unit()
        // More than half of the signs are stable. Disturbances in the other
        // profiles use a private clock derived from each fixture's seed.
        let profile: Float
        switch roll {
        case ..<0.56: profile = 0
        case ..<0.72: profile = 1
        case ..<0.83: profile = 2
        case ..<0.94: profile = 3
        default: profile = 4
        }
        return Fixture(color: color, seed: lightRNG.unit(), strength: strength, profile: profile)
    }

    private mutating func accentColor() -> SIMD3<Float> {
        let color = Self.accents[accentIndex]
        accentIndex = (accentIndex + 1) % Self.accents.count
        return color
    }

    private mutating func signs(_ side: Float, inset: Float, z: Float, length: Float) {
        let highColor = side < 0 ? Self.magenta : Self.cyan
        let lowColor = z < 5 ? highColor : (side < 0 ? Self.cyan : Self.magenta)
        let front = z < 5
        let signDepth = z + (front ? 5.2 : 1.0)
        let h: Float = front ? (side < 0 ? 5.35 : 5.95) : lightRNG.range(3.2, 8.5)
        let height: Float = front ? (side < 0 ? 4.18 : 4.65) : lightRNG.range(1.7, 3.8)
        let width: Float = front ? 1.32 : lightRNG.range(0.65, 1.16)
        let x = side * (inset - (front ? 1.55 : 0.96))
        let preferHighColor = front || lightRNG.chance(0.7)
        let hangingColor = front ? highColor : (preferHighColor && z > 40 ? highColor : accentColor())
        let hanging = fixture(hangingColor,
                              strength: front ? 2.25 : lightRNG.range(0.85, 1.65))
        sign(Point(x - width / 2, h, signDepth),
             Point(width, 0, 0), Point(0, height, 0), toward: Point(0, 0, -0.024), light: hanging)
        let bracketEnd = x + side * 0.45
        box(Point(min(bracketEnd, side * inset), h + height * 0.75, signDepth + 0.03),
            Point(max(bracketEnd, side * inset), h + height * 0.75 + 0.10, signDepth + 0.18), .metal, 0.25)

        let wallDepth = z + (front ? 2.5 : 1.25)
        let wall = side * (inset - 0.72)
        let offset = Point(-side * 0.026, 0, 0)
        let preferLowColor = front || !lightRNG.chance(0.12)
        let wallColor = front || (preferLowColor && z > 26) ? lowColor : accentColor()
        let low = fixture(wallColor,
                          strength: front ? 2.05 : lightRNG.range(0.8, 1.65))
        let y: Float = front && side > 0 ? 4.65 : 3.92
        let signLength = min(length - 2, front ? 4.9 : 3.2)
        sign(Point(wall, y, wallDepth), Point(0, 0, signLength), Point(0, 1.30, 0),
             toward: offset, light: low)
        emit(Point(wall, y - 0.28, wallDepth + 0.17) + offset,
             Point(wall, y - 0.28, wallDepth + signLength - 0.20) + offset,
             Point(wall, y - 0.18, wallDepth + 0.17) + offset, .strip, low)

        // A broad independent quad approximates spill on the wall. It shares the
        // exact fixture profile, seed and linear colour with the sign it belongs to.
        if front {
            let doorway = fixture(side < 0 ? Self.amber : Self.cyan, strength: 1.45)
            let jamb = side * (inset - 0.85)
            let entrance = Point(jamb, 3.40, z + 1.0)
            emit(entrance, entrance + Point(0, 0, 1.1), entrance + Point(0, 0.055, 0), .strip, doorway)
        }
        let washX = side * (inset - 0.19)
        emit(Point(washX, y - 2.2, wallDepth - 0.7),
             Point(washX, y - 2.2, wallDepth + signLength + 1.1),
             Point(washX, y + 3.3, wallDepth - 0.7), .wash, low)
    }

    private mutating func sign(_ origin: Point, _ u: Point, _ v: Point, toward: Point,
                               light: Fixture, lettering: Emission = .lettering) {
        quad(origin, origin + u, origin + v, .shutter, 0.17)
        let face = origin + toward + u * 0.055 + v * 0.055
        emit(face, face + u * 0.89, face + v * 0.89, lettering, light)
    }

    private mutating func emit(_ a: Point, _ b: Point, _ c: Point, _ kind: Emission, _ light: Fixture) {
        emissive.append(GPUShape(a: SIMD4(a, kind.rawValue), b: SIMD4(b, light.seed),
                                 c: SIMD4(c, light.strength),
                                 d: SIMD4(light.profile, light.color.x, light.color.y, light.color.z)))
    }

    private mutating func gateway(x: Float, z: Float, width: Float) {
        let half = width / 2
        let radius: Float = 0.66
        let shoulder: Float = 3.35
        let leftCenter = x - half + radius
        let rightCenter = x + half - radius
        var outline = [SIMD2(x - half, 0.19)]
        for segment in 0...4 {
            let angle = Float.pi - Float(segment) * .pi / 8
            outline.append(SIMD2(leftCenter + cos(angle) * radius, shoulder + sin(angle) * radius))
        }
        for segment in 0...4 {
            let angle = Float.pi / 2 - Float(segment) * .pi / 8
            outline.append(SIMD2(rightCenter + cos(angle) * radius, shoulder + sin(angle) * radius))
        }
        outline.append(SIMD2(x + half, 0.19))
        let gate = fixture(z < 28 ? Self.cyan : Self.blue, strength: z < 20 ? 2.30 : 1.45)

        for index in 0..<(outline.count - 1) {
            let start = outline[index], end = outline[index + 1]
            let direction = simd_normalize(end - start)
            let normal = SIMD2(-direction.y, direction.x) * 0.17
            let a = start - direction * 0.04 - normal
            let b = end + direction * 0.04 - normal
            let c = a + normal * 2
            let depth = Point(0, 0, 0.65)
            let front = Point(a.x, a.y, z)
            let next = Point(b.x, b.y, z)
            let edge = Point(c.x, c.y, z)
            quad(front, next, edge, .metal, 0.22)
            quad(front + depth, next + depth, edge + depth, .metal, 0.20)
            quad(front, next, front + depth, .metal, 0.14)
            quad(edge, edge + next - front, edge + depth, .metal, 0.38)
            let glowStart = Point(start.x - direction.x * 0.055, start.y - direction.y * 0.055, z - 0.018)
            let glowEnd = Point(end.x + direction.x * 0.055, end.y + direction.y * 0.055, z - 0.018)
            let core = Point(normal.x * 0.30, normal.y * 0.30, 0)
            emit(glowStart - core, glowEnd - core, glowStart + core, .strip, gate)
        }
    }

    private mutating func bridge(z: Float, height: Float) {
        box(Point(-7.3, height - 0.75, z), Point(7.3, height, z + 1.9), .metal, 0.33)
        box(Point(-7.3, height + 0.78, z), Point(7.3, height + 0.86, z + 0.10), .metal, 0.78)
        let bridgeLight = fixture(z < 40 ? Self.magenta : Self.cyan, strength: z < 40 ? 1.80 : 1.05)
        if z < 40 {
            sign(Point(-2.2, height - 0.85, z - 0.10), Point(4.4, 0, 0), Point(0, 0.84, 0),
                 toward: Point(0, 0, -0.02), light: bridgeLight, lettering: .clock)
        } else {
            sign(Point(-2.2, height - 0.62, z - 0.10), Point(4.4, 0, 0), Point(0, 0.49, 0),
                 toward: Point(0, 0, -0.02), light: bridgeLight)
        }
        let rimLight = fixture(Self.cyan, strength: 1.05)
        for x in stride(from: Float(-7.2), to: 7.2, by: 1.05) {
            if abs(x) > 2.6 {
                emit(Point(x, height - 0.19, z - 0.09), Point(x + 0.63, height - 0.19, z - 0.09),
                     Point(x, height - 0.14, z - 0.09), .strip, rimLight)
            }
            box(Point(x, height, z), Point(x + 0.09, height + 0.85, z + 0.09), .metal, 0.55)
            box(Point(x, height - 0.8, z - 0.08), Point(x + 0.10, height - 0.16, z + 2.0), .metal, 0.65)
        }
    }

    private mutating func cable(z: Float, height: Float, sag: Float) {
        for segment in 0..<12 {
            let a = Float(segment) / 12 * 2 - 1
            let b = Float(segment + 1) / 12 * 2 - 1
            let start = Point(a * 7.5, height + sag * (a * a - 1), z)
            let end = Point(b * 7.5, height + sag * (b * b - 1), z)
            quad(start, end, start + Point(0, 0.055, 0), .metal, 0.09)
        }
    }

    private mutating func pipe(side: Float, inset: Float, z: Float, end: Float, y: Float) {
        for facet in 0..<6 {
            let a = Float(facet) * .pi / 3
            let b = Float(facet + 1) * .pi / 3
            let start = Point(side * inset + cos(a) * 0.29, y + sin(a) * 0.29, z)
            let adjacent = Point(side * inset + cos(b) * 0.29, y + sin(b) * 0.29, z)
            quad(start, Point(start.x, start.y, end), adjacent, .metal, Float(facet) / 6)
        }
    }

    private mutating func block(_ side: Float, inside: Float, outside: Float, y: Float, top: Float,
                                z: Float, end: Float, _ material: Surface, _ seed: Float) {
        let x = side * inside, other = side * outside
        box(Point(min(x, other), y, z), Point(max(x, other), top, end), material, seed)
    }

    private mutating func box(_ low: Point, _ high: Point, _ material: Surface, _ seed: Float) {
        let x = Point(high.x - low.x, 0, 0)
        let y = Point(0, high.y - low.y, 0)
        let z = Point(0, 0, high.z - low.z)
        quad(low, low + x, low + y, material, seed)
        quad(low + z, low + z + x, low + z + y, material, seed + 0.08)
        quad(low, low + z, low + y, material, seed + 0.17)
        quad(low + x, low + x + z, low + x + y, material, seed + 0.25)
        quad(low, low + x, low + z, material, seed + 0.33)
        quad(low + y, low + y + x, low + y + z, material, seed + 0.42)
    }

    private mutating func quad(_ origin: Point, _ u: Point, _ v: Point, _ material: Surface, _ seed: Float) {
        shapes.append(GPUShape(a: SIMD4(origin, material.rawValue), b: SIMD4(u, seed),
                               c: SIMD4(v, 0), d: SIMD4(8, 0, 0, 0)))
    }
}
