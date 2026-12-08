//
//  ScreenExperience.swift
//  Cyberpunk
//
//  Screen saver entry point. Hosts a CAMetalLayer and drives MetalAtmosphere.
//

import AppKit
import ScreenSaver
import QuartzCore
import Metal
import notify
import os

@objc(AshesExperienceView)
final class ScreenExperience: ScreenSaverView {

    /// legacyScreenSaver creates a new view on every activation without releasing
    /// the old ones, so live instances are tracked to shut stale ones down.
    private static let instances = NSHashTable<ScreenExperience>.weakObjects()

    /// One activation spans every display: all screens started within a few seconds
    /// of the first one share the seed, so they show the same randomly built scene.
    /// The window is fixed from the first screen's start — it must not slide, or a
    /// long-lived host process would keep handing out the same seed forever.
    private static var sharedSeed: UInt64 = 0
    private static var sharedSeedStart: CFTimeInterval = -1_000

    private static func activationSeed() -> UInt64 {
        let now = CACurrentMediaTime()
        if now - sharedSeedStart > 3 {
            sharedSeed = UInt64.random(in: 1...UInt64.max)
            sharedSeedStart = now
        }
        return sharedSeed
    }

    /// This run's seed, taken once when the run starts.
    private var runSeed: UInt64?

    /// The seed this view builds its world from: the activation's shared seed, so all
    /// displays show the same scene, or — with "Different view on each display" — that
    /// seed mixed with the display's own number, so each one gets its own random take.
    private func worldSeed() -> UInt64 {
        let base = runSeed ?? UInt64.random(in: 1...UInt64.max)
        guard !isPreview, settings.independentDisplays, let id = displayID else { return base }
        var z = base &+ UInt64(id) &* 0x9E37_79B9_7F4A_7C15          // splitmix64 step
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return (z ^ (z >> 31)) | 1
    }

    /// The display this view is on (nil while it is not in a window yet).
    private var displayID: UInt32? {
        (window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private let metalLayer = CAMetalLayer()
    private var renderer: MetalAtmosphere?
    private var rendererRetryAfter: CFTimeInterval = 0
    private var settings = ExperienceStore.load()
    private var lastTimestamp: CFTimeInterval = 0
    private var halted = false
    private var optionNotificationToken: Int32?
    private var accessibilityObserver: NSObjectProtocol?

    /// Saving energy (on battery / Low Power Mode, with the option on): 30 fps, 75 % resolution.
    private var economy = false
    private var frameCount: UInt64 = 0

    /// Intel integrated graphics: economy always on (see EnergyPolicy.isWeakGPU).
    private lazy var weakGPU = EnergyPolicy.isWeakGPU(metalLayer.device)

    /// Dynamic resolution: if the GPU can't keep up, draw fewer pixels (down to half the
    /// resolution), and climb back slowly once it has room again. 1 on any Mac with headroom.
    private var dynamicScale: CGFloat = 1
    private var scaleCooldown = 0
    private var roomyChecks = 0

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        if let token = optionNotificationToken { notify_cancel(token) }
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
        DistributedNotificationCenter.default().removeObserver(self)
    }

    private func commonInit() {
        animationTimeInterval = 1.0 / 60.0

        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.maximumDrawableCount = 3
        metalLayer.backgroundColor = NSColor.black.cgColor
        wantsLayer = true
        updateDrawableSize()

        #if DEBUG
        if isPreview { addDebugSettingsButton() }
        #endif

        Self.instances.add(self)

        // legacyScreenSaver (macOS 14+) does not reliably call stopAnimation;
        // this notification is the dependable "dismissed" signal.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(screenSaverWillStop(_:)),
            name: Notification.Name("com.apple.screensaver.willstop"),
            object: nil)

        // System Settings can run the options sheet and the preview in separate
        // legacyScreenSaver processes; preferences alone do not reach the live view.
        observeOptionChanges()
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyRendererSettings()
        }
    }

    private func observeOptionChanges() {
        var token: Int32 = 0
        let status = notify_register_dispatch(ExperienceStore.event, &token, DispatchQueue.main) { [weak self] _ in
            self?.applySettings(ExperienceStore.load())
        }
        if status == 0 { optionNotificationToken = token }
    }

    // MARK: - Layer

    override func makeBackingLayer() -> CALayer { metalLayer }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { /* Metal renders into the layer */ }
    override func draw(_ rect: NSRect) { /* Metal renders into the layer */ }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDrawableSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        metalLayer.contentsScale = scale
        // saving energy or a struggling GPU: fewer pixels, and the layer scales them up to fill the display
        let k = (economy ? (weakGPU ? EnergyPolicy.weakGPUScale : EnergyPolicy.economyScale) : 1) * dynamicScale
        metalLayer.drawableSize = CGSize(width: max(1, (bounds.width * scale * k).rounded()),
                                         height: max(1, (bounds.height * scale * k).rounded()))
    }

    // MARK: - Animation

    override func startAnimation() {
        super.startAnimation()
        // A fresh run makes an older instance stale only on the same display —
        // with several displays, each one has its own live instance.
        if !isPreview, let mine = displayID {
            for view in Self.instances.allObjects
            where view !== self && !view.isPreview && view.displayID == mine {
                view.shutDown()
            }
        }
        halted = false
        frameCount = 0
        dynamicScale = 1
        scaleCooldown = 0
        roomyChecks = 0
        runSeed = isPreview ? UInt64.random(in: 1...UInt64.max) : Self.activationSeed()
        // A preview host can outlive the options sheet process, so re-read the
        // preferences at the start of every run instead of trusting its cache.
        settings = ExperienceStore.load()
        resetRenderer()
        ensureRenderer()
    }

    override func stopAnimation() {
        super.stopAnimation()
        shutDown()
    }

    override func animateOneFrame() {
        guard !halted else { return }
        if frameCount % 30 == 0 {            // periodic power-policy and GPU budget check
            let saving = weakGPU || settings.budget == .efficient || (settings.budget == .adaptive && EnergyPolicy.constrained)
            if saving != economy {
                economy = saving
                dynamicScale = 1
                scaleCooldown = 4
                updateDrawableSize()         // the renderer rebuilds its textures for the new size
            } else {
                adjustResolution()
            }
        }
        frameCount &+= 1
        if economy && frameCount % 2 == 1 { return }   // every other frame: 30 fps
        ensureRenderer()
        guard let renderer else { return }
        let now = CACurrentMediaTime()
        let dt = lastTimestamp == 0 ? 1.0 / 60.0 : now - lastTimestamp
        lastTimestamp = now
        renderer.render(dt: Float(min(max(dt, 0.0), 0.1)))
    }

    /// Checked twice a second: the frame's GPU time against what the frame rate allows.
    /// The GPU lowers its own clock when it has room, so a busy but fitting GPU is normal;
    /// only a frame that no longer fits at all (over budget) means it can't keep up.
    /// Down quickly (10 % steps), back up slowly (5 %, after 3 s with plenty of room).
    private func adjustResolution() {
        guard let renderer else { return }
        // Allocation failure is actionable even when GPU timing is not available yet.
        if renderer.textureAllocationFailed {
            let next = max(0.5, dynamicScale - 0.1)
            if next < dynamicScale {
                dynamicScale = next
                scaleCooldown = 4
                roomyChecks = 0
                updateDrawableSize()
            }
            return
        }
        guard !isPreview else { return }
        if scaleCooldown > 0 { scaleCooldown -= 1; return }          // let a new size settle first
        let gpu = renderer.gpuFrameTime
        guard gpu > 0 else { return }
        let budget = (economy ? 2.0 : 1.0) / 60.0
        var next = dynamicScale
        if gpu > budget * 1.05 {
            next = max(0.5, dynamicScale - 0.1)
            roomyChecks = 0
        } else if gpu < budget * 0.5 && dynamicScale < 1 {
            roomyChecks += 1
            if roomyChecks >= 6 { next = min(1, dynamicScale + 0.05); roomyChecks = 0 }
        } else {
            roomyChecks = 0
        }
        if abs(next - dynamicScale) > 0.001 {
            dynamicScale = next
            scaleCooldown = 4
            updateDrawableSize()
        }
    }

    /// Instantiate the render engine for the current realm and activation seed.
    private func ensureRenderer() {
        guard renderer == nil, CACurrentMediaTime() >= rendererRetryAfter else { return }
        updateDrawableSize()
        renderer = MetalAtmosphere(layer: metalLayer,
                                bundle: Bundle(for: ScreenExperience.self),
                                isPreview: isPreview,
                                scene: settings.realm,
                                worldSeed: worldSeed())
        if renderer == nil {
            rendererRetryAfter = CACurrentMediaTime() + 1
        }
        applyRendererSettings()
    }

    private func resetRenderer() {
        renderer = nil
        rendererRetryAfter = 0
        lastTimestamp = 0
    }

    private func applyRendererSettings() {
        renderer?.apply(settings, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Stops drawing and releases GPU resources; the view can be restarted later.
    private func shutDown() {
        halted = true
        resetRenderer()
        runSeed = nil
    }

    private func applySettings(_ newSettings: ExperienceSettings) {
        let next = newSettings.normalized()
        guard settings != next else { return }
        let rebuild = settings.realm != next.realm || settings.independentDisplays != next.independentDisplays
        settings = next
        EnergyPolicy.invalidate()
        if rebuild {
            resetRenderer()
        } else {
            applyRendererSettings()
        }
    }

    @objc private func screenSaverWillStop(_ note: Notification) {
        // The small thumbnail in System Settings keeps running.
        guard !isPreview else { return }
        shutDown()
    }

    // MARK: - Options

    #if DEBUG
    private func addDebugSettingsButton() {
        let polish = Locale.current.language.languageCode?.identifier == "pl"
        let button = NSButton(title: polish ? "Ustawienia…" : "Settings…",
                              target: self, action: #selector(openDebugSettings))
        button.identifier = NSUserInterfaceItemIdentifier("DebugSettingsButton")
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            button.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
    }

    @objc private func openDebugSettings() {
        guard let window, window.attachedSheet == nil, let sheet = configureSheet else { return }
        window.beginSheet(sheet)
    }
    #endif

    private static var optionsSheet: ControlDeckWindow?
    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        if let old = Self.optionsSheet, !old.isDismissed { old.dismiss() }
        let sheet = ControlDeckWindow { settings in
            for view in ScreenExperience.instances.allObjects { view.applySettings(settings) }
        }
        Self.optionsSheet = sheet
        return sheet.window
    }
}
