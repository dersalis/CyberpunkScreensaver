import AppKit
import CoreText
import Foundation
import simd

@main
struct SimulationTests {
    static func require(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else {
            FileHandle.standardError.write(Data(("FAIL: " + message + "\n").utf8))
            exit(1)
        }
    }

    static func same(_ a: GPUShape, _ b: GPUShape) -> Bool {
        a.a == b.a && a.b == b.b && a.c == b.c && a.d == b.d
    }

    static func finite(_ v: SIMD4<Float>) -> Bool {
        v.x.isFinite && v.y.isFinite && v.z.isFinite && v.w.isFinite
    }

    static func main() {
        let capacity = GeometryBatch.maxShapes
        let a = UnsafeMutablePointer<GPUShape>.allocate(capacity: capacity)
        let b = UnsafeMutablePointer<GPUShape>.allocate(capacity: capacity)
        let lights = UnsafeMutablePointer<GPUBokeh>.allocate(capacity: GeometryBatch.maxLights)
        let drops = UnsafeMutablePointer<GPUDrop>.allocate(capacity: 4096)
        defer { a.deallocate(); b.deallocate(); lights.deallocate(); drops.deallocate() }

        for realm in Realm.allCases where realm != .neonStreets {
        for aspect in [Float(0.5625), 1, 1.6, 1.7778, 2.3333, 3.5556] {
            let world = ProceduralMetropolis(seed: 12345, realm: realm)
            let twin = ProceduralMetropolis(seed: 12345, realm: realm)
            world.update(dt: 1/60, aspect: aspect)
            twin.update(dt: 1/60, aspect: aspect)
            let n = world.writeShapes(into: a, capacity: capacity)
            let m = twin.writeShapes(into: b, capacity: capacity)
            require(n == m && n > 0 && n <= capacity, "deterministic shape count")
            require(world.opaqueShapeCount > 0 && world.opaqueShapeCount < n, "opaque prefix")
            for i in 0..<n {
                require(same(a[i], b[i]), "deterministic shape data")
                require(finite(a[i].a) && finite(a[i].b) && finite(a[i].c) && finite(a[i].d), "finite shape")
            }
            world.update(dt: 0.1, aspect: aspect)
            let k = world.writeShapes(into: a, capacity: capacity)
            require(k == n, "stable shape count")
            require((0..<k).contains(where: { !same(a[$0], b[$0]) }), "scene animates")
            require(world.writeShapes(into: a, capacity: 4) == 4, "shape capacity honoured")
            require(world.writeShapes(into: a, capacity: 0) == 0, "zero capacity")
            let count = world.writeLights(into: lights, capacity: GeometryBatch.maxLights)
            require(count >= 0 && count <= GeometryBatch.maxLights, "light capacity")
        }

        }
        let clockFont = NSFont.monospacedDigitSystemFont(ofSize: 64, weight: .semibold)
        for text in ["9:08", "22:47", "٢٢:٤٧"] {
            let timeLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: clockFont]))
            let columns = TimeSignal.digitColumns(text, line: timeLine, width: 400, shift: 20)
            let digitCount = text.filter { $0.wholeNumberValue != nil }.count
            require(Set(columns.filter { $0 > 0 }).count == digitCount, "independent columns for every digit")
            let colon = text.firstIndex(of: ":")!
            let left = CTLineGetOffsetForStringIndex(timeLine, colon.utf16Offset(in: text), nil)
            let right = CTLineGetOffsetForStringIndex(timeLine, text.index(after: colon).utf16Offset(in: text), nil)
            require(columns[Int((left + right) * 0.5) + 20] == 0, "clock separator stays steady")
        }

        require(Realm.allCases == [.neonStreets, .neonSpire, .ashfall], "three scenes in display order")
        require(Realm.allCases.first?.title == "Opustoszała ulica", "first scene display name")

        let street = NeonStreets(seed: 12345)
        let twinStreet = NeonStreets(seed: 12345)
        let streetCount = street.writeShapes(into: a, capacity: capacity)
        require(streetCount > 750 && streetCount < capacity, "street geometry budget")
        require(street.opaqueShapeCount < streetCount, "street has an opaque prefix and emissive suffix")
        require(street.sceneParams.x == 1.7 && street.sceneParams.y == 0.82, "fixed eye height and horizon")
        for aspect: Float in [0.5625, 1, 1.7778, 2.3333, 3.5556] {
            twinStreet.update(dt: 0, aspect: aspect)
            require(twinStreet.writeShapes(into: b, capacity: capacity) == streetCount, "stable street size")
            for i in 0..<streetCount {
                require(same(a[i], b[i]), "seeded street and traffic independent of aspect")
            }
        }
        street.update(dt: 0.1, aspect: 1.7778)
        twinStreet.update(dt: 0.1, aspect: 0.5625)
        _ = street.writeShapes(into: a, capacity: capacity)
        _ = twinStreet.writeShapes(into: b, capacity: capacity)
        require((0..<streetCount).allSatisfy { same(a[$0], b[$0]) }, "seeded traffic motion")
        twinStreet.update(dt: 0.1, aspect: 2.3333)
        _ = twinStreet.writeShapes(into: b, capacity: capacity)
        var movingFaces = 0
        for i in 0..<streetCount where !same(a[i], b[i]) {
            let isHull = i < street.opaqueShapeCount && a[i].a.w == 7
            let isLight = i >= street.opaqueShapeCount && a[i].a.w == 4
            require(isHull || isLight, "traffic does not move static architecture and signs")
            require(a[i].a.z > 75 && a[i].a.y > 30, "aircraft remain above and behind the street")
            movingFaces += 1
        }
        require(movingFaces == 3 * (StreetAircraft.hullFaces + StreetAircraft.navigationLights), "bounded distant traffic")
        let otherStreet = NeonStreets(seed: 54321)
        let otherCount = otherStreet.writeShapes(into: b, capacity: capacity)
        require((0..<min(otherCount, streetCount)).contains { !same(a[$0], b[$0]) }, "different seed produces different architecture")
        var materials: Set<Float> = []
        for i in 0..<street.opaqueShapeCount {
            require(finite(a[i].a) && finite(a[i].b) && finite(a[i].c) && finite(a[i].d), "finite street geometry")
            require(a[i].d.x == 8, "street geometry uses the street pipeline")
            let origin = SIMD3(a[i].a.x, a[i].a.y, a[i].a.z)
            let edge1 = SIMD3(a[i].b.x, a[i].b.y, a[i].b.z) - origin
            let edge2 = SIMD3(a[i].c.x, a[i].c.y, a[i].c.z) - origin
            require(simd_length(simd_cross(edge1, edge2)) > 0, "nondegenerate street face")
            materials.insert(a[i].a.w)
        }
        require(materials == Set((0...11).map { Float($0) }), "street surface types")
        let fixtures = Array(UnsafeBufferPointer(start: a + street.opaqueShapeCount,
                                                 count: streetCount - street.opaqueShapeCount))
        let lettered = fixtures.filter { $0.a.w == 1 }
        let washes = fixtures.filter { $0.a.w == 2 }
        let clockSigns = fixtures.filter { $0.a.w == 3 }
        require(clockSigns.count == 1 && clockSigns[0].a.z > 25 && clockSigns[0].a.z < 30,
                "chronograph is fitted to the near bridge")
        require(lettered.count >= 20 && Set(lettered.map { $0.b.w }).count == lettered.count,
                "every sign has its own seed")
        let colors = Set(lettered.map { SIMD3($0.d.y, $0.d.z, $0.d.w) })
        require(colors.count >= 7, "the city's sign palette contains multiple distinct accent colors")
        let profiles = Set(fixtures.map { $0.d.x })
        require(profiles == Set((0...4).map { Float($0) }), "all five fixture profiles represented")
        require(fixtures.allSatisfy { finite($0.a) && finite($0.b) && finite($0.c) && finite($0.d) }, "finite fixtures")
        require(!washes.isEmpty && washes.allSatisfy { wash in
            lettered.contains { $0.b.w == wash.b.w && $0.c.w == wash.c.w && $0.d == wash.d }
        }, "wall spill shares its source's seed, profile, strength and colour")
        require(street.writeShapes(into: a, capacity: 3) == 3, "street buffer bounds")
        require(street.writeShapes(into: a, capacity: 0) == 0, "street zero capacity")
        require(street.writeLights(into: lights, capacity: GeometryBatch.maxLights) == 0, "aircraft lights use occluded world geometry")

        let roadHull = street.opaqueShapeCount - StreetRoadVehicle.hullFaces
        let roadLights = streetCount - StreetRoadVehicle.tailLights
        require(a[roadHull].a.z < 0 && a[roadLights].a.z < 0, "street begins empty")
        let vehicleFaces = Array(UnsafeBufferPointer(start: a + roadHull, count: StreetRoadVehicle.hullFaces))
        require(vehicleFaces.contains { $0.d.y == 1 } && vehicleFaces.contains { $0.a.w == 10 }
                && vehicleFaces.contains { $0.a.w == 11 }, "fitted vehicle panels, grille and contact shadow")
        require(StreetRoadVehicle.tailLights == 6, "segmented light bar and corner markers")
        street.update(dt: 15, aspect: 1.7778)
        _ = street.writeShapes(into: a, capacity: capacity)
        let firstCarZ = a[roadHull].a.z
        require(firstCarZ > 0 && a[roadLights].a.z > 0, "car and tail lights enter the street")
        street.update(dt: 1, aspect: 1.7778)
        _ = street.writeShapes(into: a, capacity: capacity)
        require(a[roadHull].a.z > firstCarZ, "vehicle travels away from the camera")
        street.update(dt: 24, aspect: 1.7778)
        _ = street.writeShapes(into: a, capacity: capacity)
        require(a[roadHull].a.z < 0 && a[roadLights].a.z < 0, "street empties between passes")
        var returnSeen = false
        for _ in 0..<90 {
            street.update(dt: 1, aspect: 1.7778)
            _ = street.writeShapes(into: a, capacity: capacity)
            if a[roadHull].a.z > 0 { returnSeen = true; break }
        }
        require(returnSeen, "a later drive occurs after a quiet interval")

        let beam = NoirArtDirection.projector(origin: SIMD2(0.6, 0.7), end: SIMD2(0.8, 0.1),
                                               width: 0.06, color: NoirArtDirection.sodium, intensity: 0.075)
        require(beam.d.x == 6 && beam.c.w > 0, "projector kind and intensity")
        require(finite(beam.a) && finite(beam.b), "finite projector geometry")
        let noir = ProceduralMetropolis(seed: 77, realm: .neonSpire)
        noir.update(dt: 1/60, aspect: 1.7778)
        let noirCount = noir.writeShapes(into: a, capacity: capacity)
        require((noir.opaqueShapeCount..<noirCount).contains(where: { a[$0].d.x == 6 }),
                "searchlights are emitted after opaque geometry")
        let encoded = try! JSONEncoder().encode(ExperienceSettings())
        require((try! JSONDecoder().decode(ExperienceSettings.self, from: encoded)) == ExperienceSettings(), "settings round-trip")
        let defaults = ExperienceSettings()
        require(defaults.realm == .neonStreets && defaults.rainfall == 0.95
                && defaults.veil == 0.35 && defaults.luminosity == 0.90, "street defaults")
        let legacy = Data("""
            {"realm":"neonSpire","rainfall":0.6,"veil":0.55,"luminosity":0.7,
             "chronograph":true,"cameraDrift":false,"independentDisplays":true,"budget":"efficient"}
            """.utf8)
        let saved = try! JSONDecoder().decode(ExperienceSettings.self, from: legacy).normalized()
        require(saved.realm == .neonSpire && saved.rainfall == 0.6 && saved.veil == 0.55
                && saved.luminosity == 0.7 && saved.chronograph && !saved.cameraDrift
                && saved.independentDisplays && saved.budget == .efficient, "saved settings remain compatible")
        let previousFirst = Data("\"rainyMetropolis\"".utf8)
        require((try! JSONDecoder().decode(Realm.self, from: previousFirst)) == .neonStreets,
                "the previous first scene opens Neon Streets")
        let retired = Data(String(decoding: legacy, as: UTF8.self)
            .replacingOccurrences(of: "neonSpire", with: "orbitalDocks").utf8)
        let migrated = try! JSONDecoder().decode(ExperienceSettings.self, from: retired)
        var expectedMigration = saved
        expectedMigration.realm = .neonStreets
        require(migrated == expectedMigration, "retired scene falls back without resetting other preferences")
        require((try! JSONDecoder().decode(Realm.self, from: JSONEncoder().encode(migrated.realm))) == .neonStreets,
                "fallback persists as the active scene identifier")
        var dirty = ExperienceSettings()
        dirty.rainfall = 4
        dirty.veil = -1
        require(dirty.normalized().rainfall == 1 && dirty.normalized().veil == 0, "settings clamp")
        let sim = GlassParticles(seed: 123, detail: 0.6)
        sim.rainIntensity = 2
        for frame in 0..<1200 {
            sim.update(dt: 1/60, aspect: frame < 600 ? 1.6 : 1.7778)
            if frame % 60 == 0 {
                let n = sim.write(into: drops, capacity: 4096)
                require(n > 0 && n <= 1440, "simulation hard limit")
                for i in 0..<n {
                    require(finite(drops[i].a) && finite(drops[i].b) && drops[i].a.z >= 0, "finite drop")
                }
                require(sim.write(into: drops, capacity: 3) == 3, "drop buffer capacity")
            }
        }
        print("PASS: Legacy worlds, street determinism and materials, buffer bounds, settings compatibility and drop simulation")
    }
}
