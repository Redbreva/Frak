import AppKit
import BBCAppShell
import BBCFrame
import MetalKit

/// Metal view forwarding keyboard and mouse events to InputManager, and clicks on the function-key strip to the scene.
final class GameView: MTKView {
    weak var inputManager: InputManager?
    var isPlayingProvider: (() -> Bool)?
    /// The scene, for the function-key strip under the picture.
    weak var scene: GameScene?
    /// Where the picture and the strip are in the view (set each frame).
    var layout = FrameLayout.fit(CGSize(width: 1024, height: 832))

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        // The pointer stays the ordinary arrow everywhere; the mouse never plays the game.
        addCursorRect(bounds, cursor: .arrow)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited,
                                                               .cursorUpdate],
                                       owner: self, userInfo: nil))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.arrow.set() }

    override func mouseExited(with event: NSEvent) { scene?.stripHover = nil }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) { super.keyDown(with: event); return }
        if event.isARepeat { return }   // a key still held is not a new press
        inputManager?.keyDown(event.keyCode,
                              characters: event.charactersIgnoringModifiers,
                              isPlaying: isPlayingProvider?() ?? false)
    }

    override func keyUp(with event: NSEvent) { inputManager?.keyUp(event.keyCode) }
    override func flagsChanged(with event: NSEvent) { inputManager?.flagsChanged(event.modifierFlags) }

    private func viewPoint(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    /// A point in the game picture's own points (the scene works in the picture, not the window).
    private func point(_ e: NSEvent) -> CGPoint {
        let p = viewPoint(e)
        return CGPoint(x: p.x - layout.picture.minX, y: p.y - layout.picture.minY)
    }

    override func mouseMoved(with event: NSEvent) {
        let p = viewPoint(event)
        scene?.stripHover = KeyStrip.hit(layout.strip, p)
        if layout.strip.contains(p) { return }
        inputManager?.mouseMoved(to: point(event), delta: hypot(event.deltaX, event.deltaY))
    }
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if layout.strip.contains(viewPoint(event)) {
            if let f = KeyStrip.fKeyNumber(at: viewPoint(event), in: layout.strip) { scene?.pressKey(f) }
            return
        }
        inputManager?.mouseMoved(to: point(event), delta: 10)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, MTKViewDelegate, GameSceneHost, NSWindowDelegate {
    var window: NSWindow!
    var view: GameView!
    var renderer: Renderer!
    var scene: GameScene!
    let input = InputManager()
    let audio = AudioEngine()
    let frame = FrameData()
    var lastTime = CACurrentMediaTime()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice(), let r = Renderer(device: device) else {
            let alert = NSAlert()
            alert.messageText = "Frak! requires a Metal graphics device."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        renderer = r
        buildMenu()

        window = BBCAppShell.makeWindow(BBCWindowConfig(title: "Frak!"), delegate: self)
        let rect = window.contentRect(forFrameRect: window.frame)

        scene = GameScene(renderer: r, audio: audio, input: input)
        scene?.restoreDisplayMode()
        scene.host = self

        view = GameView(frame: NSRect(origin: .zero, size: rect.size), device: device)
        view.colorPixelFormat = r.outputFormat
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 120
        view.inputManager = input
        view.scene = scene
        view.isPlayingProvider = { [weak self] in
            guard let self, let scene = self.scene else { return false }
            if case .playing = scene.engine.phase, !scene.engine.isPaused { return true }
            return false
        }
        view.delegate = self
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)

        audio.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidResignActive(_ notification: Notification) {
        scene?.pauseIfPlaying()
        input.clearAll()
    }

    private func buildMenu() {
        BBCAppShell.installStandardMenu(BBCMenuConfig(
            appName: "Frak!",
            onPauseResume: { [weak self] in self?.scene?.togglePauseFromMenu() },
            onEndGame: { [weak self] in self?.scene?.pressKey(11) },
            extraGameItems: [
                BBCMenuItemSpec(title: "New Game", keyEquivalent: "n") { [weak self] in
                    self?.scene?.startGame()
                },
                BBCMenuItemSpec(title: "Pause / Resume (F2)", keyEquivalent: "p") { [weak self] in
                    self?.scene?.togglePauseFromMenu()
                },
                BBCMenuItemSpec(title: "Mute Sound", keyEquivalent: "m") { [weak self] in
                    self?.scene?.toggleMute()
                },
            ],
            onToggleDisplayMode: { [weak self] in self?.scene?.cycleDisplayMode() },
            onToggleFullScreen: { [weak self] in self?.toggleFullScreen() }
        ))
    }

    @objc func toggleFullScreen() { window.toggleFullScreen(nil) }
    @objc func quitApp() { NSApp.terminate(nil) }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in mtkView: MTKView) {
        guard scene != nil else { return }
        let now = CACurrentMediaTime()
        let dt = now - lastTime
        lastTime = now
        let size = mtkView.bounds.size
        let layout = FrameLayout.fit(size)
        if layout.picture != view.layout.picture {
            view.layout = layout
            window.invalidateCursorRects(for: view)
        }
        let pxPerPoint = mtkView.drawableSize.height / max(1, size.height)
        scene.stripRect = layout.strip
        scene.hostViewSize = size
        scene.update(dt: dt, viewPoints: layout.picture.size, pixelHeight: layout.picture.height * pxPerPoint)
        scene.buildFrame(frame)
        frame.picturePx = layout.picturePixels(viewSize: size, targetWidth: Int(mtkView.drawableSize.width),
                                               targetHeight: Int(mtkView.drawableSize.height))
        guard let drawable = mtkView.currentDrawable, let cb = renderer.queue.makeCommandBuffer() else { return }
        renderer.render(frame, to: drawable.texture, commandBuffer: cb)
        cb.present(drawable)
        cb.commit()
    }
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--walkstrip"), i + 1 < args.count {
    Snapshot.walkStrip(outputDirectory: args[i + 1])
} else if let i = args.firstIndex(of: "--climbstrip"), i + 1 < args.count {
    Snapshot.climbStrip(outputDirectory: args[i + 1])
} else if BBCAppShell.handleStandardCLI(
    arguments: args,
    onIcon: { IconRenderer.write(to: $0.path) },
    onSnapshot: { Snapshot.run(outputDirectory: $0.path) }
) {
    exit(0)
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
