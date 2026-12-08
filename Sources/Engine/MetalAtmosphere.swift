//
//  MetalAtmosphere.swift
//  Cyberpunk
//
//  Frame pipeline:
//   0. shapes    – emissive geometry and atmosphere structures (½ res),
//                  blurred at three radii (½, ¼, ⅛ res, MPS)
//   1. scene     – procedural realm + bokeh (½ res, HDR)
//   2. blur      – heavy gaussian of the scene, seen through condensation  (⅙ res, MPS)
//   3. water     – drops splatted as metaballs: R = height, G = height·radius (½ res)
//   4. fog       – persistent condensation map: R = fog, G = wetness       (½ res, ping-pong)
//   5. composite – refraction, fog, micro-beads, tonemap                   (full res)
//

import Foundation
import Metal
import MetalPerformanceShaders
import QuartzCore
import simd

private enum RendererError: Error { case missingFunction(String) }

final class MetalAtmosphere {

    private static let maxDrops = 4096
    private static let maxLights = GeometryBatch.maxLights
    private static let maxShapes = GeometryBatch.maxShapes
    private static let framesInFlight = 3

    private let layer: CAMetalLayer
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let scenePipeline: MTLRenderPipelineState
    private let bokehPipeline: MTLRenderPipelineState
    private let shapePipeline: MTLRenderPipelineState
    private let facadePipeline: MTLRenderPipelineState
    private let streetDepthState: MTLDepthStencilState?
    private let streetLightDepthState: MTLDepthStencilState?
    private let dropPipeline: MTLRenderPipelineState
    private let fogPipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    private let panePipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let scaler: MPSImageBilinearScale
    private let dropBuffers: [MTLBuffer]
    private let bokehBuffers: [MTLBuffer]
    private let shapeBuffers: [MTLBuffer]
    private let simulation: GlassParticles
    private let world: WorldGeometry
    private let scene: Realm
    private let seed: Float
    private let inFlight = DispatchSemaphore(value: MetalAtmosphere.framesInFlight)

    private struct StreetReflections {
        let sharp: MTLTexture
        let soft: MTLTexture
        let depth: MTLTexture
    }

    private var streetReflections: StreetReflections?
    private var sceneTex: MTLTexture?
    private var smallTex: MTLTexture?
    private var blurTex: MTLTexture?
    private var waterTex: MTLTexture?
    private var fogTex: [MTLTexture] = []
    /// The pane's static noise (smudges, wet-film ripple), baked once per size: see `paneFragment`.
    private var paneTex: MTLTexture?
    private var needsPaneBake = true
    private var fogIndex = 0
    private var gaussian: MPSImageGaussianBlur?
    // shape layer and its three blurs
    private var shapesTex: MTLTexture?
    private var streetDepthTexture: MTLTexture?
    private var shapesSharp: MTLTexture?
    private var shapesQuarter: MTLTexture?
    private var shapesSoft: MTLTexture?
    private var shapesEighth: MTLTexture?
    private var shapesHaze: MTLTexture?
    private var blurSharp: MPSImageGaussianBlur?
    private var blurSoft: MPSImageGaussianBlur?
    private var blurHaze: MPSImageGaussianBlur?
    private var textureSize = (width: 0, height: 0)
    private var retryTextureAllocationAfter: CFTimeInterval = 0
    private(set) var textureAllocationFailed = false
    private var bufferIndex = 0
    private var time: Float = 0
    private var needsFogInit = true
    private var drift: Float = 1
    private var lastDt: Float = 0
    private let cameraPhase: SIMD4<Float>
    private let clock: TimeSignal
    private let blank: MTLTexture

    /// How long the GPU takes per frame (seconds, smoothed); ScreenExperience sizes the drawable by it.
    var gpuFrameTime: Double { gpuTiming.value }
    private let gpuTiming = FrameTelemetry()

    private var chronograph = false
    private var cameraDrift = true
    private var precipitation: Float = 0.60
    private var veil: Float = 0.55
    private var luminosity: Float = 0.70

    func apply(_ settings: ExperienceSettings, reduceMotion: Bool) {
        chronograph = settings.chronograph
        cameraDrift = settings.cameraDrift && !reduceMotion
        if time == 0 { drift = cameraDrift ? 1 : 0 }
        precipitation = Float(settings.rainfall)
        veil = Float(settings.veil)
        luminosity = Float(settings.luminosity)
        simulation.rainIntensity = precipitation * 2.2
    }

    // Parallax: a slow, gentle camera drift. Nearer layers move further.
    private static let streetShift: Float = 0.006   // far street (uv)
    private static let bokehShift: Float = 0.016    // out-of-focus lights
    private static let glassShift: Float = 0.030    // the pane with its drops (nearest)

    /// `worldSeed`: shared by all displays of one activation, so they show the same scene.
    init?(layer: CAMetalLayer, bundle: Bundle, isPreview: Bool, scene: Realm, worldSeed: UInt64? = nil) {
        guard let device = layer.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }
        layer.device = device

        guard let library = Self.shaderLibrary(device: device, bundle: bundle) else { return nil }

        let street = scene == .neonStreets
        let depthFormat: MTLPixelFormat = street ? .depth32Float : .invalid
        let sceneP, bokehP, shapeP, facadeP, drop, fog, composite, paneP: MTLRenderPipelineState
        do {
            sceneP = try Self.pipeline(device, library, "fullscreenVertex", "sceneFragment", .rgba16Float, additive: false)
            bokehP = try Self.pipeline(device, library, "bokehVertex", "bokehFragment", .rgba16Float, additive: true)
            if street {
                shapeP = try Self.pipeline(device, library, "streetVertex", "streetNeonFragment",
                                           .rgba16Float, additive: true, depth: depthFormat)
                facadeP = try Self.pipeline(device, library, "streetVertex", "streetFragment",
                                            .rgba16Float, additive: false, depth: depthFormat)
            } else {
                shapeP = try Self.pipeline(device, library, "shapeVertex", "shapeFragment", .rgba16Float, additive: true)
                facadeP = try Self.pipeline(device, library, "shapeVertex", "shapeFragment", .rgba16Float, additive: false)
            }
            drop = try Self.pipeline(device, library, "dropVertex", "dropFragment", .rg16Float, additive: true)
            fog = try Self.pipeline(device, library, "fullscreenVertex", "fogFragment", .rg16Float, additive: false)
            composite = try Self.pipeline(device, library, "fullscreenVertex", "compositeFragment", layer.pixelFormat, additive: false)
            paneP = try Self.pipeline(device, library, "fullscreenVertex", "paneFragment", .rgba16Float, additive: false)
        } catch {
            NSLog("Cyberpunk: pipeline error: \(error)")
            return nil
        }

        let sd = MTLSamplerDescriptor()
        sd.minFilter = .linear
        sd.magFilter = .linear
        sd.mipFilter = .linear
        sd.sAddressMode = .clampToEdge
        sd.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: sd) else { return nil }

        var dbs: [MTLBuffer] = []
        var bbs: [MTLBuffer] = []
        var sbs: [MTLBuffer] = []
        for _ in 0..<Self.framesInFlight {
            guard let db = device.makeBuffer(length: MemoryLayout<GPUDrop>.stride * Self.maxDrops, options: .storageModeShared),
                  let bb = device.makeBuffer(length: MemoryLayout<GPUBokeh>.stride * Self.maxLights, options: .storageModeShared),
                  let sb = device.makeBuffer(length: MemoryLayout<GPUShape>.stride * Self.maxShapes, options: .storageModeShared)
            else { return nil }
            dbs.append(db)
            bbs.append(bb)
            sbs.append(sb)
        }

        let seed64 = worldSeed ?? (UInt64(Date().timeIntervalSinceReferenceDate * 1000) | 1)
        guard let blankTexture = Self.placeholderTexture(device: device) else { return nil }

        self.layer = layer
        self.device = device
        self.queue = queue
        self.scenePipeline = sceneP
        self.bokehPipeline = bokehP
        self.shapePipeline = shapeP
        self.facadePipeline = facadeP
        if street {
            let depth = MTLDepthStencilDescriptor()
            depth.depthCompareFunction = .lessEqual
            depth.isDepthWriteEnabled = true
            guard let state = device.makeDepthStencilState(descriptor: depth) else { return nil }
            self.streetDepthState = state
            depth.isDepthWriteEnabled = false
            guard let lightState = device.makeDepthStencilState(descriptor: depth) else { return nil }
            self.streetLightDepthState = lightState
        } else {
            self.streetDepthState = nil
            self.streetLightDepthState = nil
        }
        self.dropPipeline = drop
        self.fogPipeline = fog
        self.compositePipeline = composite
        self.panePipeline = paneP
        self.sampler = sampler
        self.blank = blankTexture
        self.clock = TimeSignal(device: device, seed: seed64 &* 0x2545_F491_4F6C_DD1D,
                                fontWeight: street ? .semibold : .thin, separatesDigits: street)
        self.scaler = MPSImageBilinearScale(device: device)
        self.dropBuffers = dbs
        self.bokehBuffers = bbs
        self.shapeBuffers = sbs
        // drops are each display's own; identical drops on two screens would look fake
        self.simulation = GlassParticles(seed: UInt64.random(in: 1...UInt64.max),
                                         detail: isPreview ? 0.6 : (EnergyPolicy.isWeakGPU(device) ? 0.75 : 1.0))
        self.scene = scene
        let citySeed = seed64 &* 2_654_435_761
        if street {
            self.world = NeonStreets(seed: citySeed)
        } else {
            self.world = ProceduralMetropolis(seed: citySeed, realm: scene)
        }
        self.seed = Float(seed64 % 1000) / 1000.0
        var phaseRNG = SeededRandom(seed: seed64 &* 0x9E37_79B9)
        self.cameraPhase = SIMD4(phaseRNG.range(0, 6.283), phaseRNG.range(0, 6.283),
                                 phaseRNG.range(0, 6.283), phaseRNG.range(0, 6.283))
    }

    // Command buffers retain their resources and their completion handlers retain the semaphore.
    // No synchronous GPU drain is needed when the view changes scenes or closes.

    // MARK: - Frame

    func render(dt: Float) {
        let size = layer.drawableSize
        let width = Int(size.width), height = Int(size.height)
        guard width > 8, height > 8 else { return }
        guard ensureTextures(width: width, height: height) else { return }
        guard let sceneTex, let smallTex, let blurTex, let waterTex, let gaussian, fogTex.count == 2 else { return }

        // Do not wait for an in-flight buffer if the GPU is busy. nextDrawable itself
        // may still wait for the compositor; this is not a fully nonblocking render loop.
        guard inFlight.wait(timeout: .now()) == .success else { return }

        time += dt
        lastDt = dt
        let aspect = Float(width) / Float(height)
        simulation.update(dt: dt, aspect: aspect)
        world.keepClockCornerClear = chronograph && scene != .neonStreets
        world.update(dt: dt, aspect: aspect)

        let dropBuffer = dropBuffers[bufferIndex]
        let bokehBuffer = bokehBuffers[bufferIndex]
        let shapeBuffer = shapeBuffers[bufferIndex]
        let dropCount = simulation.write(
            into: dropBuffer.contents().bindMemory(to: GPUDrop.self, capacity: Self.maxDrops),
            capacity: Self.maxDrops)
        let lightCount = world.writeLights(
            into: bokehBuffer.contents().bindMemory(to: GPUBokeh.self, capacity: Self.maxLights),
            capacity: Self.maxLights)
        let shapeCount = world.writeShapes(
            into: shapeBuffer.contents().bindMemory(to: GPUShape.self, capacity: Self.maxShapes),
            capacity: Self.maxShapes)
        let opaqueCount = world.opaqueShapeCount

        var u = AtmosphereUniforms(
            a: SIMD4(aspect, time, dt, needsFogInit ? 1 : 0),
            b: SIMD4(Float(width), Float(height), Float(waterTex.width), Float(waterTex.height)),
            c: SIMD4(luminosity, 0, 0, 0.11),
            d: SIMD4(16.0, 7.0, veil, seed),
            e: world.sceneParams,
            f: .zero,
            k: .zero,
            g: .zero,
            h: .zero,
            m: scene.shaderParams)
        let cam = cameraPosition()
        let street = -cam * Self.streetShift
        let lights = -cam * Self.bokehShift
        var pane = -cam * Self.glassShift
        if scene == .neonStreets {
            // Lens pan is measured in screen heights. A small translation in metres
            // adds depth-dependent motion without changing the layout of the street.
            u.f = SIMD4(street.x / aspect, street.y, -street.x * 18, street.y * 7)
            pane *= SIMD2(0.26 / aspect, 0.26)
        } else {
            u.f = SIMD4(street.x, street.y, lights.x * aspect, lights.y)
        }
        // Each layer is zoomed just enough that its edges never come into view
        u.k = SIMD4(pane.x, pane.y, 1 + 2.2 * Self.glassShift, 1 + 2.2 * Self.streetShift)
        let uSize = MemoryLayout<AtmosphereUniforms>.stride

        guard let drawable = layer.nextDrawable(), let cb = queue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        let semaphore = inFlight
        let timing = gpuTiming
        cb.addCompletedHandler { done in
            let t = done.gpuEndTime - done.gpuStartTime
            if t > 0 && t < 1 { timing.add(t) }
            semaphore.signal()
        }

        // 0. Neon clock (re-rasterised only when the displayed time changes)
        var clockTextures: [MTLTexture] = []
        if chronograph {
            let sign = clock.update(dt: dt, aspect: aspect, commandBuffer: cb)
            u.g = sign.region
            u.h = SIMD4(sign.level, 1, 0, 0)
            if scene == .neonStreets {
                let fraction = clock.contentFraction
                u.c.y = fraction.x
                u.c.z = fraction.y
            }
            clockTextures = clock.textures
        }

        u.h.z = precipitation
        u.h.w = 1

        // 0b. Draw the mirrored street, then the regular geometry and its glow.
        var shapeLayers: [MTLTexture] = [blank, blank, blank]
        if shapeCount > 0, let shapesTex, let shapesSharp, let shapesQuarter, let shapesSoft,
           let shapesEighth, let shapesHaze, let blurSharp, let blurSoft, let blurHaze {
            let opaque = min(opaqueCount, shapeCount)
            var reflected: StreetReflections?
            if scene == .neonStreets {
                u.g = SIMD4(0, Float(shapesTex.width), Float(shapesTex.height), 0)
                if precipitation > 0.03, let textures = streetReflections {
                    var mirror = u
                    mirror.g.x = 1
                    if encodeShapes(cb, target: textures.sharp, depth: textures.depth, uniforms: &mirror,
                                    buffer: shapeBuffer, opaque: opaque, total: shapeCount,
                                    clockTextures: clockTextures) {
                        blurSharp.encode(commandBuffer: cb, sourceTexture: textures.sharp, destinationTexture: textures.soft)
                        reflected = textures
                    }
                }
            }
            _ = encodeShapes(cb, target: shapesTex, depth: streetDepthTexture, uniforms: &u,
                             buffer: shapeBuffer, opaque: opaque, total: shapeCount,
                             clockTextures: clockTextures, reflections: reflected)
            if scene != .neonStreets {
                blurSharp.encode(commandBuffer: cb, sourceTexture: shapesTex, destinationTexture: shapesSharp)
            }
            scaler.encode(commandBuffer: cb, sourceTexture: shapesTex, destinationTexture: shapesQuarter)
            blurSoft.encode(commandBuffer: cb, sourceTexture: shapesQuarter, destinationTexture: shapesSoft)
            scaler.encode(commandBuffer: cb, sourceTexture: shapesQuarter, destinationTexture: shapesEighth)
            blurHaze.encode(commandBuffer: cb, sourceTexture: shapesEighth, destinationTexture: shapesHaze)
            shapeLayers = [scene == .neonStreets ? shapesTex : shapesSharp, shapesSoft, shapesHaze]
        }

        // 1. Scene behind the glass
        if let enc = beginPass(cb, sceneTex, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)) {
            enc.setRenderPipelineState(scenePipeline)
            enc.setFragmentBytes(&u, length: uSize, index: 0)
            for i in 0..<4 {
                enc.setFragmentTexture(i < clockTextures.count ? clockTextures[i] : blank, index: 1 + i)
            }
            for i in 0..<3 { enc.setFragmentTexture(shapeLayers[i], index: 5 + i) }
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if lightCount > 0 {
                enc.setRenderPipelineState(bokehPipeline)
                enc.setVertexBuffer(bokehBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&u, length: uSize, index: 1)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: lightCount)
            }
            enc.endEncoding()
        }

        // 2. Heavy blur for the condensation layer
        scaler.encode(commandBuffer: cb, sourceTexture: sceneTex, destinationTexture: smallTex)
        gaussian.encode(commandBuffer: cb, sourceTexture: smallTex, destinationTexture: blurTex)

        // 3. Water height field
        if let enc = beginPass(cb, waterTex, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)) {
            if dropCount > 0 {
                enc.setRenderPipelineState(dropPipeline)
                enc.setVertexBuffer(dropBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&u, length: uSize, index: 1)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: dropCount)
            }
            enc.endEncoding()
        }

        // 4. Condensation / wetness memory
        let fogSrc = fogTex[fogIndex]
        let fogDst = fogTex[1 - fogIndex]
        guard let fogEncoder = beginPass(cb, fogDst, clear: nil) else {
            cb.commit()
            bufferIndex = (bufferIndex + 1) % Self.framesInFlight
            return
        }
        do {
            let enc = fogEncoder
            enc.setRenderPipelineState(fogPipeline)
            enc.setFragmentBytes(&u, length: uSize, index: 0)
            enc.setFragmentTexture(fogSrc, index: 0)
            enc.setFragmentTexture(waterTex, index: 1)
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
            fogIndex = 1 - fogIndex
            needsFogInit = false
        }

        // 4b. The pane's static noise, once per drawable size
        if needsPaneBake, let paneTex, let enc = beginPass(cb, paneTex, clear: nil) {
            enc.setRenderPipelineState(panePipeline)
            enc.setFragmentBytes(&u, length: uSize, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
            needsPaneBake = false
        }

        // 5. Composite to screen
        if let enc = beginPass(cb, drawable.texture, clear: nil) {
            enc.setRenderPipelineState(compositePipeline)
            enc.setFragmentBytes(&u, length: uSize, index: 0)
            enc.setFragmentTexture(sceneTex, index: 0)
            enc.setFragmentTexture(blurTex, index: 1)
            enc.setFragmentTexture(waterTex, index: 2)
            enc.setFragmentTexture(fogDst, index: 3)
            enc.setFragmentTexture(paneTex ?? blank, index: 4)
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        cb.present(drawable)
        cb.commit()
        bufferIndex = (bufferIndex + 1) % Self.framesInFlight
    }

    /// Smooth, never-repeating drift in −1…1, like a camera held by a calm hand.
    private func cameraPosition() -> SIMD2<Float> {
        // easing the drift in and out, so switching the option never makes the picture jump
        drift += ((cameraDrift ? 1 : 0) - drift) * min(1, lastDt * 1.5)
        let t = time
        let p = cameraPhase
        let x = 0.6 * sin(t * 0.31 + p.x) + 0.4 * sin(t * 0.19 + p.y)
        let y = 0.55 * sin(t * 0.23 + p.z) + 0.3 * sin(t * 0.13 + p.w)
        return SIMD2(x, y * 0.7) * drift
    }

    // MARK: - Resources

    @discardableResult
    private func encodeShapes(_ cb: MTLCommandBuffer, target: MTLTexture, depth: MTLTexture?,
                              uniforms: inout AtmosphereUniforms, buffer: MTLBuffer,
                              opaque: Int, total: Int, clockTextures: [MTLTexture],
                              reflections: StreetReflections? = nil) -> Bool {
        guard let enc = beginPass(cb, target, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0),
                                  depth: depth) else { return false }
        let size = MemoryLayout<AtmosphereUniforms>.stride
        enc.setVertexBuffer(buffer, offset: 0, index: 0)
        enc.setVertexBytes(&uniforms, length: size, index: 1)
        enc.setFragmentBytes(&uniforms, length: size, index: 0)
        if opaque > 0 {
            enc.setRenderPipelineState(facadePipeline)
            if let streetDepthState {
                enc.setDepthStencilState(streetDepthState)
                enc.setFragmentTexture(reflections?.sharp ?? blank, index: 0)
                enc.setFragmentTexture(reflections?.soft ?? blank, index: 1)
                enc.setFragmentSamplerState(sampler, index: 0)
            }
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: opaque)
        }
        if total > opaque {
            enc.setDepthStencilState(streetLightDepthState)
            enc.setRenderPipelineState(shapePipeline)
            if scene == .neonStreets {
                enc.setFragmentTexture(clockTextures.first ?? blank, index: 0)
                enc.setFragmentTexture(clockTextures.count > 2 ? clockTextures[2] : blank, index: 1)
                enc.setFragmentTexture(clockTextures.isEmpty ? blank : (clock.digitMap ?? blank), index: 2)
                enc.setFragmentSamplerState(sampler, index: 0)
            }
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                               instanceCount: total - opaque, baseInstance: opaque)
        }
        enc.endEncoding()
        return true
    }

    private func beginPass(_ cb: MTLCommandBuffer, _ texture: MTLTexture, clear: MTLClearColor?,
                           depth: MTLTexture? = nil) -> MTLRenderCommandEncoder? {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = texture
        if let clear {
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].clearColor = clear
        } else {
            rp.colorAttachments[0].loadAction = .dontCare
        }
        rp.colorAttachments[0].storeAction = .store
        if let depth {
            rp.depthAttachment.texture = depth
            rp.depthAttachment.loadAction = .clear
            rp.depthAttachment.clearDepth = 1
            rp.depthAttachment.storeAction = .dontCare
        }
        return cb.makeRenderCommandEncoder(descriptor: rp)
    }

    /// Allocate the full new texture set before publishing any of it. Failed allocations
    /// retain the old set and are retried with a short backoff; the view can lower resolution.
    private func ensureTextures(width: Int, height: Int) -> Bool {
        if width == textureSize.width && height == textureSize.height {
            textureAllocationFailed = false
            return true
        }
        let now = CACurrentMediaTime()
        guard now >= retryTextureAllocationAfter else { return false }
        let hw = max(1, width / 2), hh = max(1, height / 2)
        let sw = max(1, width / 6), sh = max(1, height / 6)
        let qw = max(1, width / 4), qh = max(1, height / 4)
        let ew = max(1, width / 8), eh = max(1, height / 8)
        let rt: MTLTextureUsage = [.renderTarget, .shaderRead]
        let rw: MTLTextureUsage = [.shaderRead, .shaderWrite]
        func failed() -> Bool {
            textureAllocationFailed = true
            retryTextureAllocationAfter = now + 0.5
            NSLog("Cyberpunk: texture allocation failed at %dx%d", width, height)
            return false
        }
        guard let newScene = makeTexture(.rgba16Float, hw, hh, rt),
              let newSmall = makeTexture(.rgba16Float, sw, sh, rw),
              let newBlur = makeTexture(.rgba16Float, sw, sh, rw),
              let newWater = makeTexture(.rg16Float, hw, hh, rt),
              let newPane = makeTexture(.rgba16Float, hw, hh, rt),
              let fogA = makeTexture(.rg16Float, hw, hh, rt),
              let fogB = makeTexture(.rg16Float, hw, hh, rt)
        else { return failed() }

        guard let a = makeTexture(.rgba16Float, hw, hh, rt),
              let b = scene == .neonStreets ? a : makeTexture(.rgba16Float, hw, hh, rw),
              let c = makeTexture(.rgba16Float, qw, qh, rw),
              let d = makeTexture(.rgba16Float, qw, qh, rw),
              let e = makeTexture(.rgba16Float, ew, eh, rw),
              let f = makeTexture(.rgba16Float, ew, eh, rw)
        else { return failed() }
        var depth: MTLTexture?
        var reflections: StreetReflections?
        if streetDepthState != nil {
            // The mirror covers only the bottom quarter, at the same pixel scale
            // as the street layer, so its targets need one quarter of its height.
            let rh = max(1, hh / 4)
            guard let streetDepth = makeTexture(.depth32Float, hw, hh, .renderTarget),
                  let sharp = makeTexture(.rgba16Float, hw, rh, rt),
                  let soft = makeTexture(.rgba16Float, hw, rh, rw),
                  let reflectedDepth = makeTexture(.depth32Float, hw, rh, .renderTarget) else { return failed() }
            depth = streetDepth
            reflections = StreetReflections(sharp: sharp, soft: soft, depth: reflectedDepth)
        }
        let shapeSet = [a, b, c, d, e, f]
        func blur(_ sigma: Float) -> MPSImageGaussianBlur {
            let b = MPSImageGaussianBlur(device: device, sigma: max(0.8, sigma))
            b.edgeMode = .clamp
            return b
        }
        sceneTex = newScene
        smallTex = newSmall
        blurTex = newBlur
        waterTex = newWater
        paneTex = newPane
        fogTex = [fogA, fogB]
        gaussian = blur(max(2, Float(sh) * 0.03))
        shapesTex = shapeSet[0]
        streetDepthTexture = depth
        streetReflections = reflections
        shapesSharp = shapeSet[1]
        shapesQuarter = shapeSet[2]
        shapesSoft = shapeSet[3]
        shapesEighth = shapeSet[4]
        shapesHaze = shapeSet[5]
        blurSharp = blur(Float(hh) * 0.0035)
        blurSoft = blur(Float(qh) * 0.012)
        blurHaze = blur(Float(eh) * 0.06)
        fogIndex = 0
        needsFogInit = true
        needsPaneBake = true
        textureSize = (width, height)
        textureAllocationFailed = false
        retryTextureAllocationAfter = 0
        gpuTiming.reset()
        return true
    }

    private func makeTexture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, _ usage: MTLTextureUsage) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
        d.usage = usage
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    /// Shaders compiled from source, per GPU, kept for the life of the process: a renderer is
    /// made for every run and every scene change, and compiling them each time would stall it.
    private static var compiledLibraries: [UInt64: MTLLibrary] = [:]

    /// The precompiled default.metallib (Xcode builds) or, without one (build.sh: the Command
    /// Line Tools have no Metal compiler), the shipped Atmosphere.metal compiled at runtime, once.
    private static func shaderLibrary(device: MTLDevice, bundle: Bundle) -> MTLLibrary? {
        if let library = try? device.makeDefaultLibrary(bundle: bundle) { return library }
        if let library = compiledLibraries[device.registryID] { return library }
        guard let url = bundle.url(forResource: "Atmosphere", withExtension: "metal") else {
            NSLog("Cyberpunk: no Metal library and no Atmosphere.metal in the bundle")
            return nil
        }
        do {
            let source = try String(contentsOf: url, encoding: .utf8)
            let start = CACurrentMediaTime()
            let library = try device.makeLibrary(source: source, options: nil)
            NSLog("Cyberpunk: compiled Atmosphere.metal at runtime in %.0f ms", (CACurrentMediaTime() - start) * 1000)
            compiledLibraries[device.registryID] = library
            return library
        } catch {
            NSLog("Cyberpunk: cannot compile Atmosphere.metal: \(error)")   // the compiler's message, with line numbers
            return nil
        }
    }

    private static func pipeline(_ device: MTLDevice, _ lib: MTLLibrary, _ v: String, _ f: String,
                                 _ format: MTLPixelFormat, additive: Bool,
                                 depth: MTLPixelFormat = .invalid) throws -> MTLRenderPipelineState {
        guard let vf = lib.makeFunction(name: v) else { throw RendererError.missingFunction(v) }
        guard let ff = lib.makeFunction(name: f) else { throw RendererError.missingFunction(f) }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = vf
        d.fragmentFunction = ff
        d.colorAttachments[0].pixelFormat = format
        d.depthAttachmentPixelFormat = depth
        if additive, let ca = d.colorAttachments[0] {
            ca.isBlendingEnabled = true
            ca.rgbBlendOperation = .add
            ca.alphaBlendOperation = .add
            ca.sourceRGBBlendFactor = .one
            ca.destinationRGBBlendFactor = .one
            ca.sourceAlphaBlendFactor = .one
            ca.destinationAlphaBlendFactor = .one
        }
        return try device.makeRenderPipelineState(descriptor: d)
    }

    private static func placeholderTexture(device: MTLDevice) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        var px: [UInt8] = [0, 0, 0, 255]
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &px, bytesPerRow: 4)
        return t
    }
}
