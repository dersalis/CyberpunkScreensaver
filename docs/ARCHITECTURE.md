# Architecture — Cyberpunk

## Layers

- Host / ScreenExperience: the ScreenSaverView adapter. It owns the CAMetalLayer, activation seed, lifecycle and the energy adaptation logic.
- Engine / MetalAtmosphere: the command queue, triple-buffered scene data, multipass Metal/MPS pipeline and recoverable texture allocation.
- Engine / RenderContracts: shared Swift-side layout of GPU uniforms and instances. Keep aligned with Atmosphere.metal.
- Engine / FrameTelemetry: thread-safe GPU measurement.
- Engine / TimeSignal: CoreText clock rasterization and glow textures.
- World / ProceduralMetropolis: deterministic realm generation, geometric batches, dynamic craft and emissive accents.
- World / NeonStreets: seeded street, pavement and architecture in world-space metres, cached at initialization.
- World / NoirArtDirection: central cinematic palette and original tapered searchlight geometry (shape kind 6).
- Simulation / GlassParticles + SeededRandom: water droplets, collisions and deterministic randomness.
- Interface / ExperienceSettings: Codable value configuration, normalized numeric inputs, observation model and ScreenSaverDefaults storage.
- Interface / ControlDeck: SwiftUI settings hosted inside an AppKit NSWindow with Canvas thumbnails and availability-guarded Liquid Glass.

## Rendering

Realm IDs 7 and 8 map to the shader palettes and world geometry variations. The prior 0–6 scene shaders and classes are no longer compiled. Opaque facades are rendered before additive lights; all realms share optical layers with Gaussian blur, refractive height field, persistent condensation, and filmic compositing. Ashfall adds a procedural ember field. Neon Spire renders additively blended searchlight proxies; this is a stylized 2D volume approximation, not physical volumetric ray marching. A warm atmospheric layer and a subtle per-realm colour grade are computed on GPU. A changed world or multi-screen policy rebuilds the renderer; atmosphere sliders update live.

Settings are persisted as a single normalized Codable data record. Darwin notifications signal other host processes; the same process also receives an immediate preview callback. An unchanged snapshot is ignored. The bundle ID, storage key and Codable layout remain compatible with 0.2.x. Reset and first launch select Opustoszała ulica. Saved choices of the original first slot or the retired Orbital Docks scene select Opustoszała ulica and retain the other preferences. Neon Spire and Ashfall keep their identifiers.

Realm ID 10 uses Opustoszała ulica (internally Neon Streets). Its static geometry packs each world-space quad as three XYZ corners, a material ID and a seed into the existing instance stride. The street vertex shader projects geometry from eye height 1.7 m using a fixed vertical field of view and a low horizon at 82% of image height. Aspect ratio changes horizontal coverage. Optional camera drift combines a height-normalized pan with a small camera translation in metres. The same projection moves both opaque geometry and lights, while world-space material coordinates stay fixed. A depth attachment on the existing shape pass handles occlusion. Surface detail uses perspective-correct coordinates, and facade and pavement patterns fade with fragment derivatives. The street uses the existing rain, refraction and composite passes. Three seeded aircraft paths run high above the distant bridge. Their hulls and position lights use the street depth attachment, so architecture can hide both. The ground vehicle reuses the same opaque and emissive batches. A seeded schedule leaves 43–82 seconds without traffic between drives. TimeSignal draws the chronograph into the pink sign on the near bridge through the emissive pass. With the chronograph disabled, that face uses ordinary procedural lettering.

The street's opaque prefix is followed by static emissive quads for sign faces, trim and projected wall spill. The emissive pipeline shares the perspective vertex shader and reads the scene's depth without writing to it. Its fragment shader derives each fixture's intensity from time, seed and profile. The same source state controls trim, spill, and bloom generated from the HDR texture. The animated letters are analytic strokes; sampled textures are not used for signs.

The street renderer mirrors its depth-tested geometry and emissive signs across the road into an HDR texture covering the bottom quarter of the viewport. It uses the same frame's clock masks, vehicles and fixture intensity for both draws. A blurred copy supplies rough asphalt and paving. Puddle coverage comes from world-space surface noise, and seeded ripples perturb the reflection at a scale filtered by distance. The road uses a single reflection plane; paving compensates approximately for its small height above the road. No reflection pass runs at zero rain or in the legacy realms.

## Apple platform choices

SwiftUI and Observation cover the new interface and data binding, using NSHostingController for the legacy screen-saver host boundary. Canvas draws lightweight, original vector previews; these are illustrative, not Metal screenshots. Liquid Glass is limited to the primary action on macOS 26+ with older-system SwiftUI fallback. Metal/MPS are retained to support both Apple Silicon and Intel. Swift 5 compatibility mode remains until actor-isolation and framework interoperability are validated in Xcode. No Metal 4-only or visionOS features are claimed.

## Next stages

See [Roadmap](ROADMAP.md) and [Decisions](DECISIONS.md).
