import AppKit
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
        inputManager?.keyDown(event.keyCode,
                              characters: event.isARepeat ? nil : event.charactersIgnoringModifiers,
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

        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // The BBC frame: a 4:3 picture over the function-key strip (1024 x 832), as large as fits.
        let k = min(1.4, min(screen.width * 0.9 / FrameLayout.logical.width, screen.height * 0.9 / FrameLayout.logical.height))
        let w = FrameLayout.logical.width * k, h = FrameLayout.logical.height * k
        let rect = NSRect(x: screen.midX - w / 2, y: screen.midY - h / 2, width: w, height: h)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Frak!"
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentMinSize = NSSize(width: 640, height: 520)
        window.contentAspectRatio = FrameLayout.logical
        window.backgroundColor = .black
        window.delegate = self
        window.acceptsMouseMovedEvents = true

        scene = GameScene(renderer: r, audio: audio, input: input)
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
        let bar = NSMenu()
        let appItem = NSMenuItem(); bar.addItem(appItem)
        let app = NSMenu()
        app.addItem(withTitle: "About Frak!", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Frak!", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Frak!", action: #selector(quitApp), keyEquivalent: "q")
        appItem.submenu = app

        let gameItem = NSMenuItem(title: "Game", action: nil, keyEquivalent: ""); bar.addItem(gameItem)
        let game = NSMenu(title: "Game")
        game.addItem(withTitle: "New Game", action: #selector(newGame), keyEquivalent: "n")
        game.addItem(withTitle: "Pause / Resume (F2)", action: #selector(togglePause), keyEquivalent: "p")
        game.addItem(withTitle: "End Current Game (F11)", action: #selector(endCurrentGame), keyEquivalent: "")
        game.addItem(withTitle: "Mute Sound", action: #selector(toggleMute), keyEquivalent: "m")
        gameItem.submenu = game

        let viewItem = NSMenuItem(title: "View", action: nil, keyEquivalent: ""); bar.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Hi-Res / BBC Micro Picture", action: #selector(nextDisplayMode), keyEquivalent: "g")
        let fs = viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(toggleFullScreen), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        viewItem.submenu = viewMenu
        NSApp.mainMenu = bar
    }

    @objc func newGame() { scene.startGame() }
    @objc func togglePause() { scene.togglePauseFromMenu() }
    @objc func endCurrentGame() { scene.pressKey(11) }
    @objc func toggleMute() { scene.toggleMute() }
    @objc func nextDisplayMode() { scene.cycleDisplayMode() }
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
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    Snapshot.run(outputDirectory: args[i + 1])
} else if let i = args.firstIndex(of: "--walkstrip"), i + 1 < args.count {
    Snapshot.walkStrip(outputDirectory: args[i + 1])
} else if let i = args.firstIndex(of: "--climbstrip"), i + 1 < args.count {
    Snapshot.climbStrip(outputDirectory: args[i + 1])
} else if let i = args.firstIndex(of: "--icon"), i + 1 < args.count {
    IconRenderer.write(to: args[i + 1])
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
