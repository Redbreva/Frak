import AppKit
import CoreGraphics
import FrakCore
import simd

protocol GameSceneHost: AnyObject {
    func toggleFullScreen()
    func quitApp()
}

final class GameScene {
    let engine = FrakEngine()
    let renderer: Renderer
    let audio: AudioEngine
    let input: InputManager
    weak var host: GameSceneHost?

    var displayMode: RenderDisplayMode = .modern
    var muted = false { didSet { audio.masterMuted = muted } }

    private var atlas: Atlas { renderer.atlas }
    private var effects = Effects()
    private var overlay: Overlay = .none
    private var menuIndex = 0
    private var menuRects: [CGRect] = []
    private var lastMouse: CGPoint?

    private var time: Double = 0
    private var fade: Float = 1
    private var accumulator: Double = 0
    private let fixedStep = 1.0 / 60.0
    private var lightAmbient: Float = 1.0
    private var lastWasLightsOut = false
    private var latchedJumpPressed = false
    private var latchedFirePressed = false

    private var lastPhaseKey = ""
    private var banner: Banner?
    private var lastScore = 0
    private var lastLives = 3

    private var viewPoints = CGSize(width: 1440, height: 900)
    private var pixelHeight: Float = 1800

    private enum Overlay { case none, paused }
    private struct Banner { var title: String; var subtitle: String; var time: Double; var duration: Double; var tint: RGBA }

    init(renderer: Renderer, audio: AudioEngine, input: InputManager) {
        self.renderer = renderer
        self.audio = audio
        self.input = input
        audio.startSong(Song.title, loop: true)
    }

    // World coordinate converter: FrakCore is Y-down (0 top .. 704 bottom), Metal world is Y-up (704 top .. 0 bottom)
    private func w(_ x: Double, _ y: Double) -> SIMD2<Float> {
        SIMD2(Float(x), Float(WorldConfig.worldHeight - y))
    }

    private func w(_ v: Vec2) -> SIMD2<Float> { w(v.x, v.y) }

    private var isTitle: Bool {
        if case .title = engine.phase { return true }
        return false
    }

    private var isEntry: Bool {
        if case .highScoreEntry = engine.phase { return true }
        return false
    }

    private var isGameOver: Bool {
        if case .gameOver = engine.phase { return true }
        return false
    }

    private var camCenter: SIMD2<Float> {
        SIMD2(Float(engine.cameraX + WorldConfig.viewportWidth * 0.5),
              Float(WorldConfig.worldHeight * 0.5))
    }

    private var arenaRect: CGRect {
        let W = max(1, Float(viewPoints.width)), H = max(1, Float(viewPoints.height))
        let aspect = Float(WorldConfig.viewportWidth / WorldConfig.viewportHeight)
        let minSide = max(110, min(172, W * 0.115))
        let bottomMargin: Float = 26
        let topMargin: Float = 14
        let maxH = max(64, min(H * 0.94, H - bottomMargin - topMargin))
        let maxW = max(64, W - minSide * 2)
        let aw = min(maxW, maxH * aspect)
        let finalH = aw / aspect
        let y = max(bottomMargin, (H - finalH) * 0.5 + (bottomMargin - topMargin) * 0.5)
        return CGRect(x: CGFloat((W - aw) * 0.5), y: CGFloat(y),
                      width: CGFloat(aw), height: CGFloat(finalH))
    }

    // MARK: - Actions

    func startGame() {
        effects.reset()
        audio.stopSong()
        lightAmbient = 1.0
        lastWasLightsOut = false
        lastScore = 0
        lastLives = 3
        overlay = .none
        latchedJumpPressed = false
        latchedFirePressed = false
        engine.startNewGame()
        lastPhaseKey = ""
        watchPhase()
    }

    func cycleDisplayMode() {
        displayMode = RenderDisplayMode(rawValue: (displayMode.rawValue + 1) % RenderDisplayMode.allCases.count) ?? .modern
    }

    func toggleMute() { muted.toggle() }

    func pauseIfPlaying() {
        switch engine.phase {
        case .playing, .levelIntro:
            if overlay == .none {
                engine.togglePause()
                overlay = .paused
                menuIndex = 0
                latchedJumpPressed = false
                latchedFirePressed = false
            } else {
                engine.togglePause()
                overlay = .none
            }
        default:
            break
        }
    }

    func returnToTitle() {
        overlay = .none
        menuIndex = 0
        latchedJumpPressed = false
        latchedFirePressed = false
        effects.reset()
        lightAmbient = 1.0
        engine.returnToTitle()
        audio.startSong(Song.title, loop: true)
    }

    // MARK: - Update Loop

    func update(dt rawDt: Double, viewPoints size: CGSize, pixelHeight pxH: CGFloat) {
        viewPoints = size
        pixelHeight = Float(pxH)
        let dt = min(max(rawDt, 0), 0.05)
        time += dt

        if !isEntry {
            if input.wasPressed(InputManager.K.m) { toggleMute() }
            if input.wasPressed(InputManager.K.g) { cycleDisplayMode() }
            if input.wasPressed(InputManager.K.f) { host?.toggleFullScreen() }
        }

        if isTitle {
            updateTitle(dt)
        } else if overlay == .paused {
            updatePaused()
        } else {
            switch engine.phase {
            case .highScoreEntry:
                updateEntry()
            case .gameOver:
                hoverMenu()
                let m = input.menu()
                if m.confirm || m.back {
                    audio.menuSelect()
                    returnToTitle()
                }
            default:
                updatePlaying(dt)
            }
        }

        let targetAmbient: Float = engine.isLightsOut ? 0.06 : 1.0
        lightAmbient += (targetAmbient - lightAmbient) * Float(min(1, dt * 6.5))

        if var b = banner {
            b.time += dt
            banner = b.time < b.duration ? b : nil
        }
        effects.update(dt: Float(dt))
        let dyingNow: Bool
        if case .dying = engine.phase { dyingNow = true } else { dyingNow = false }
        input.updateLightBar(palette: engine.palette, lightsOut: engine.isLightsOut, isDying: dyingNow)
        input.endFrame()
    }

    private func hoverMenu() {
        if let m = input.mousePoint, m != lastMouse {
            lastMouse = m
            if let i = menuRects.firstIndex(where: { $0.contains(m) }), i != menuIndex {
                menuIndex = i
                audio.menuMove()
            }
        }
    }

    private func titleItems() -> [String] {
        ["PLAY", "DISPLAY  \(displayMode.title)", "SOUND  \(muted ? "OFF" : "ON")", "QUIT"]
    }

    private func pauseItems() -> [String] {
        ["RESUME", "DISPLAY  \(displayMode.title)", "SOUND  \(muted ? "OFF" : "ON")", "ABANDON GAME"]
    }

    private func updateTitle(_ dt: Double) {
        stepEngine(dt, input: InputState())
        hoverMenu()
        let m = input.menu()
        let items = titleItems()
        if m.up { menuIndex = (menuIndex + items.count - 1) % items.count; audio.menuMove() }
        if m.down { menuIndex = (menuIndex + 1) % items.count; audio.menuMove() }
        if m.confirm {
            if input.lastDevice == .mouse, let mp = input.mousePoint, !menuRects.isEmpty,
               !menuRects.contains(where: { $0.contains(mp) }) {
                audio.menuSelect()
                startGame()
                return
            }
            audio.menuSelect()
            switch menuIndex {
            case 0: startGame()
            case 1: cycleDisplayMode()
            case 2: toggleMute()
            default: host?.quitApp()
            }
        }
    }

    private func updatePaused() {
        hoverMenu()
        let m = input.menu()
        let items = pauseItems()
        if m.pause || m.back || input.consumeControllerPauseEdge() {
            engine.togglePause()
            overlay = .none
            return
        }
        if m.up { menuIndex = (menuIndex + items.count - 1) % items.count; audio.menuMove() }
        if m.down { menuIndex = (menuIndex + 1) % items.count; audio.menuMove() }
        if m.confirm {
            audio.menuSelect()
            switch menuIndex {
            case 0: engine.togglePause(); overlay = .none
            case 1: cycleDisplayMode()
            case 2: toggleMute()
            default:
                engine.togglePause()
                returnToTitle()
            }
        }
    }

    private func updateEntry() {
        for ch in input.typedCharacters where ch.isLetter || ch.isNumber || ch == " " {
            engine.highScoreTypeChar(ch)
            audio.menuMove()
        }
        if input.wasPressed(InputManager.K.delete) { engine.highScoreBackspace(); audio.menuMove() }
        let m = input.menu()
        if m.up { engine.highScoreMoveChar(delta: 1); audio.menuMove() }
        if m.down { engine.highScoreMoveChar(delta: -1); audio.menuMove() }
        if m.left { engine.highScorePrevSlot(); audio.menuMove() }
        if m.right { engine.highScoreNextSlot(); audio.menuMove() }
        if input.wasPressed(InputManager.K.enter) || input.wasPressed(InputManager.K.keypadEnter) {
            engine.highScoreNextSlot()
            audio.menuSelect()
        } else if m.confirm && !input.wasPressed(InputManager.K.space) {
            engine.highScoreNextSlot()
            audio.menuSelect()
        }
    }

    private func updatePlaying(_ dt: Double) {
        let m = input.menu()
        if m.pause || input.consumeControllerPauseEdge() {
            pauseIfPlaying()
            return
        }
        var inp = input.sampleGameplay(engine: engine, dt: dt)
        if inp.jumpPressed { latchedJumpPressed = true }
        if inp.firePressed { latchedFirePressed = true }
        inp.jumpPressed = latchedJumpPressed
        inp.firePressed = latchedFirePressed
        stepEngine(dt, input: inp)
    }

    private func stepEngine(_ dt: Double, input: InputState) {
        accumulator += dt
        var steps = 0
        var stepInput = input
        while accumulator >= fixedStep && steps < 8 {
            let wasGrounded = engine.trogg.onGround
            engine.update(dt: fixedStep, input: stepInput)
            stepInput.jumpPressed = false
            stepInput.firePressed = false
            latchedJumpPressed = false
            latchedFirePressed = false
            if !wasGrounded && engine.trogg.onGround && !isTitle {
                effects.dustPuff(at: w(engine.trogg.pos), color: color(0.9, 0.78, 0.45, 0.55))
            }
            accumulator -= fixedStep
            steps += 1
        }
        if steps == 8 { accumulator = 0 }

        handleSounds(engine.drainSoundEvents())
        handleHaptics(engine.drainHapticEvents())
        watchPhase()
    }

    private func watchPhase() {
        let key: String
        switch engine.phase {
        case .title: key = "title"
        case .levelIntro: key = "intro-\(engine.stageNumber)"
        case .playing: key = "playing-\(engine.stageNumber)"
        case .dying: key = "dying-\(engine.stageNumber)-\(engine.lives)"
        case .levelClear: key = "clear-\(engine.stageNumber)"
        case .highScoreEntry: key = "entry"
        case .gameOver: key = "over"
        }
        guard key != lastPhaseKey else { return }

        switch engine.phase {
        case .levelIntro:
            let twistNote = engine.loopTwist == .normal ? "" : " · \(engine.loopTwist.label)"
            banner = Banner(
                title: "LEVEL \(engine.levelIndex + 1)\(engine.loopIndex > 0 ? " (LOOP \(engine.loopIndex + 1))" : "")",
                subtitle: "\(engine.level.theme.title)\(twistNote)",
                time: 0, duration: 1.8, tint: engine.palette.hudAccent.tint
            )
        case let .levelClear(_, bonus):
            banner = Banner(
                title: "STAGE CLEAR!",
                subtitle: "TIME LIGHT BONUS +\(bonus)",
                time: 0, duration: 2.1, tint: color(0.45, 1.0, 0.68)
            )
        case .gameOver:
            audio.startSong(Song.gameOver, loop: false)
        default:
            break
        }
        lastPhaseKey = key
    }

    private func handleSounds(_ events: [SoundEvent]) {
        for e in events {
            audio.play(e)
            switch e {
            case let .yoYoHit(pts):
                let hitP = engine.yoYo.isActive ? w(engine.yoYo.tip) : w(engine.trogg.pos)
                effects.burst(at: hitP, color: pts >= 200 ? color(1, 0.4, 0.9) : color(0.35, 0.96, 1.0), count: 16, speed: 210)
            case .keyPickup:
                effects.burst(at: w(engine.trogg.pos) + SIMD2(0, 16), color: color(1, 0.88, 0.25), count: 22, speed: 240)
            case .bulbPickup:
                effects.burst(at: w(engine.trogg.pos) + SIMD2(0, 16), color: color(1, 0.98, 0.55), count: 18, speed: 200)
                effects.screenFlash = color(1, 0.96, 0.65) * 0.28
            case .gemPickup:
                effects.sparks(at: w(engine.trogg.pos) + SIMD2(0, 16), count: 12, color: color(0.35, 1.0, 0.78))
            case .lightsOut:
                effects.screenFlash = color(0.2, 0.3, 0.9) * 0.25
                banner = Banner(title: "LIGHTS OUT!", subtitle: "COLLECT BULBS TO RESTORE LIGHT", time: 0, duration: 1.9, tint: color(0.65, 0.72, 1.0))
            case .frakDeath:
                effects.shake = 14
                effects.screenFlash = color(1, 0.2, 0.16) * 0.45
                effects.burst(at: w(engine.trogg.pos) + SIMD2(0, 18), color: color(1, 0.35, 0.25), count: 20, speed: 250)
            case .extraLife:
                banner = Banner(title: "EXTRA LIFE!", subtitle: "10,000 POINT BONUS", time: 0, duration: 1.9, tint: color(1, 0.88, 0.25))
            default:
                break
            }
        }
    }

    private func handleHaptics(_ events: [HapticEvent]) {
        for e in events {
            switch e {
            case .launchYoYo: input.rumble(intensity: 0.35, sharpness: 0.75, duration: 0.06)
            case .hitTarget:  input.rumble(intensity: 0.70, sharpness: 0.50, duration: 0.12)
            case .pickup:     input.rumble(intensity: 0.45, sharpness: 0.85, duration: 0.08)
            case .death:      input.rumble(intensity: 0.95, sharpness: 0.35, duration: 0.35)
            case .levelClear: input.rumble(intensity: 0.65, sharpness: 0.80, duration: 0.22)
            }
        }
    }

    // MARK: - Frame Building

    func buildFrame(_ frame: FrameData) {
        frame.reset()
        let W = max(1, Float(viewPoints.width)), H = max(1, Float(viewPoints.height))
        let a = arenaRect
        let viewW = Float(WorldConfig.viewportWidth) * W / max(1, Float(a.width))
        let viewH = Float(WorldConfig.viewportHeight) * H / max(1, Float(a.height))
        var shakeOff = SIMD2<Float>(0, 0)
        if effects.shake > 0 { shakeOff = SIMD2(effects.r(-1, 1), effects.r(-1, 1)) * effects.shake * 0.45 }
        let c = camCenter + shakeOff

        let flipY = engine.loopTwist.isUpsideDown && !isTitle
        frame.worldXform = SIMD4(c.x, c.y, 2 / viewW, (flipY ? -2 : 2) / viewH)
        frame.hudXform = SIMD4(W / 2, H / 2, 2 / W, 2 / H)

        let topY = H - Float(a.maxY) // Top-origin Y for Metal scissor + composite UV
        frame.arenaNormRect = SIMD4(Float(a.minX) / W, topY / H, Float(a.width) / W, Float(a.height) / H)
        let arenaUV = SIMD4(Float(a.minX) / W, topY / H, Float(a.maxX) / W, (topY + Float(a.height)) / H)

        frame.terrain = backdropUniforms(cam: c, viewW: viewW, viewH: viewH, flipY: flipY, arenaUV: arenaUV)

        var world = SpriteBatch(atlas: atlas)
        var hud = SpriteBatch(atlas: atlas)
        drawWorld(into: &world)
        effects.draw(into: &world)

        // Frame border around the central 768x704 playfield viewport
        let trimCol = engine.isLightsOut ? color(0.28, 0.32, 0.58) : engine.palette.trimAccent.tint
        drawArenaBorder(a, color: trimCol, into: &hud)

        if isTitle {
            drawTitle(into: &hud, W: W, H: H)
        } else if isEntry {
            drawHUD(into: &hud, W: W, H: H)
            drawInitials(into: &hud, W: W, H: H)
        } else if isGameOver {
            drawHUD(into: &hud, W: W, H: H)
            drawGameOver(into: &hud, W: W, H: H)
        } else {
            drawHUD(into: &hud, W: W, H: H)
            if overlay == .paused { drawMenuPanel(title: "PAUSED", items: pauseItems(), into: &hud, W: W, H: H) }
        }
        if input.lastDevice == .mouse, let m = input.mousePoint, isTitle || overlay == .paused {
            hud.sprite("reticle", x: Float(m.x), y: Float(m.y), w: 22, h: 22, color: glow(color(0.45, 0.96, 1.0), 0.9))
        }

        frame.world = world.items
        frame.hud = hud.items
        let bloomAmt: Float = displayMode == .micro ? 0.0 : (displayMode == .crt ? 0.58 : 0.28)
        frame.composite.a = SIMD4(Float(displayMode.rawValue), bloomAmt, Float(time), fade)
        frame.composite.flash = displayMode == .micro ? .zero : effects.screenFlash
        frame.composite.arenaUV = SIMD4(Float(a.minX) / W, topY / H, Float(a.maxX) / W, (topY + Float(a.height)) / H)
        let strobe: Float = (engine.loopTwist.isFlashing && !isTitle && Int(time * 2.2) % 4 == 3) ? 0.08 : 1.0
        frame.composite.twist = SIMD4(flipY ? 1 : 0, (engine.loopTwist.isMonochrome && !isTitle) ? 1 : 0, strobe, 0)
    }

    private func backdropUniforms(cam c: SIMD2<Float>, viewW: Float, viewH: Float, flipY: Bool, arenaUV: SIMD4<Float>) -> TerrainUniforms {
        let pal = engine.palette
        var u = TerrainUniforms()
        u.cam = SIMD4(c.x, c.y, viewW, viewH)
        u.params = SIMD4(Float(time), lightAmbient, flipY ? 1 : 0, Float(engine.levelIndex))
        u.level = SIMD4(Float(engine.level.worldWidth), Float(WorldConfig.worldHeight), Float(engine.stageNumber), Float(displayMode.rawValue))
        u.arenaUV = arenaUV
        u.rockA = pal.distantSilhouette.tint
        u.rockB = pal.midSilhouette.tint
        u.trim = pal.trimAccent.tint
        u.skyTop = pal.skyTop.tint
        u.skyBottom = pal.skyBottom.tint
        u.glowCol = pal.hudAccent.tint

        var lights: [(SIMD4<Float>, SIMD4<Float>)] = []
        let tp = w(engine.trogg.pos) + SIMD2(0, 36)
        // Dramatic torch aura only when Lights Out; gentle subtle warmth in daylight
        if engine.isLightsOut {
            lights.append((SIMD4(tp.x, tp.y, 195, 1.45), color(1.0, 0.88, 0.45)))
            for p in engine.pickups where !p.collected {
                let pp = w(p.pos)
                if p.kind == .lightBulb {
                    lights.append((SIMD4(pp.x, pp.y, 175, 1.35), color(1.0, 0.96, 0.45)))
                } else if p.kind == .key {
                    lights.append((SIMD4(pp.x, pp.y, 130, 0.95), color(1.0, 0.86, 0.22)))
                }
            }
        }
        if engine.yoYo.isActive {
            let yp = w(engine.yoYo.tip)
            lights.append((SIMD4(yp.x, yp.y, 110, engine.isLightsOut ? 1.2 : 0.45), color(0.28, 0.96, 1.0)))
        }
        for l in effects.lights {
            let k = l.life / l.maxLife
            lights.append((SIMD4(l.p.x, l.p.y, l.radius, l.intensity * k * k), l.color))
        }
        for (i, l) in lights.prefix(8).enumerated() { u.setLight(i, pos: l.0, col: l.1) }
        return u
    }

    private func drawArenaBorder(_ a: CGRect, color c: RGBA, into h: inout SpriteBatch) {
        let x0 = Float(a.minX), x1 = Float(a.maxX), y0 = Float(a.minY), y1 = Float(a.maxY)
        h.segment("white", from: SIMD2(x0, y0), to: SIMD2(x1, y0), thickness: 3, color: c)
        h.segment("white", from: SIMD2(x0, y1), to: SIMD2(x1, y1), thickness: 3, color: c)
        h.segment("white", from: SIMD2(x0, y0), to: SIMD2(x0, y1), thickness: 3, color: c)
        h.segment("white", from: SIMD2(x1, y0), to: SIMD2(x1, y1), thickness: 3, color: c)
    }

    private func drawWorld(into b: inout SpriteBatch) {
        let t = Float(time)
        let isMicro = displayMode == .micro
        let pfx = isMicro ? "bbc_" : ""
        let amb = isMicro ? (engine.isLightsOut ? Float(0.0) : Float(1.0)) : (0.08 + 0.92 * lightAmbient)
        let tileTint = RGBA(amb, amb, amb, 1)

        // Exact 1984 platforms (turf pods L1, complete logs L2, cornices L3)
        for p in engine.level.platforms {
            switch engine.level.theme {
            case .prehistoricSkies:
                for k in 0..<p.unitCount {
                    let cx = p.minX + (Double(k) + 0.5) * 32.0
                    let wp = w(cx, p.centerY)
                    b.sprite(pfx + "tileStone", x: wp.x, y: wp.y, w: 36, h: 32, color: tileTint)
                }
            case .jungleCanopy:
                let wp = w(p.centerX, p.centerY)
                let sprName = pfx + String(format: "log%02X", p.spriteId)
                b.sprite(sprName, x: wp.x, y: wp.y, w: Float(p.width + 4.0), h: Float(p.height + 4.0), color: tileTint)
            case .citySkyline:
                for k in 0..<p.unitCount {
                    let cx = p.minX + (Double(k) + 0.5) * 24.0
                    let wp = w(cx, p.centerY)
                    b.sprite(pfx + "tileGirder", x: wp.x, y: wp.y, w: 28, h: 32, color: tileTint)
                }
            }
        }

        // Exact 1984 climbables (ladders L1, braided ropes L2, hooked chains L3)
        for c in engine.level.climbables {
            switch engine.level.theme {
            case .prehistoricSkies:
                for k in 0..<c.unitCount {
                    let cy = c.visualTopY + (Double(k) + 0.5) * 28.0
                    let wp = w(c.centerX, cy)
                    b.sprite(pfx + "ladderWood", x: wp.x, y: wp.y, w: 28, h: 32, color: tileTint)
                }
            case .jungleCanopy:
                for k in 0..<c.unitCount {
                    let cy = c.visualTopY + 26.0 + Double(k) * 50.0
                    let wp = w(c.centerX, cy)
                    b.sprite(pfx + "ladderRope", x: wp.x, y: wp.y, w: 14, h: 56, color: tileTint)
                }
            case .citySkyline:
                let wpTop = w(c.centerX, c.visualTopY + 14.0)
                b.sprite(pfx + "ladderChainTop", x: wpTop.x, y: wpTop.y, w: 20, h: 32, color: tileTint)
                for k in 0..<c.unitCount {
                    let cy = c.visualTopY + 28.0 + (Double(k) + 0.5) * 28.0
                    let wpMid = w(c.centerX, cy)
                    b.sprite(pfx + "ladderChainMid", x: wpMid.x, y: wpMid.y, w: 20, h: 32, color: tileTint)
                }
                let botY = c.visualTopY + 28.0 + Double(c.unitCount) * 28.0 + 6.0
                let wpBot = w(c.centerX, botY)
                b.sprite(pfx + "ladderChainBot", x: wpBot.x, y: wpBot.y, w: 20, h: 16, color: tileTint)
            }
        }

        let glowStrength: Float = engine.isLightsOut ? 0.85 : 0.14
        // Pickups (Keys, Pear Light Bulbs, Inverted-Cone Gems)
        for p in engine.pickups where !p.collected {
            let bob = isMicro ? Float(0) : sinf(t * 3.4 + Float(p.id)) * 1.2
            let rot = isMicro ? Float(0) : sinf(t * 2 + Float(p.id)) * 0.08
            let wp = w(p.pos) + SIMD2(0, bob)
            switch p.kind {
            case .key:
                if !isMicro {
                    b.sprite("keyGlow", x: wp.x, y: wp.y, w: 56, h: 36, color: glow(color(1, 0.88, 0.25), glowStrength * (0.8 + 0.2 * sinf(t * 5))))
                }
                b.sprite(pfx + "key", x: wp.x, y: wp.y, w: 52, h: 24, rotation: rot)
            case .lightBulb:
                if !isMicro {
                    let pulse = 0.75 + 0.25 * sinf(t * 6 + Float(p.id))
                    b.sprite("lightBulbGlow", x: wp.x, y: wp.y, w: 46, h: 52, color: glow(color(1, 0.96, 0.45), glowStrength * pulse))
                }
                b.sprite(pfx + "lightBulb", x: wp.x, y: wp.y, w: 28, h: 34)
            case .gem:
                if !isMicro {
                    b.sprite("gemGlow", x: wp.x, y: wp.y, w: 40, h: 36, color: glow(color(1, 0.94, 0.30), glowStrength * 0.7))
                }
                b.sprite(pfx + "gem", x: wp.x, y: wp.y, w: 28, h: 22)
            }
        }

        // Giant Statues (Scrubbly, Poglet, Hooter) at exact 2x BBC proportions
        let dimBody = isMicro
            ? RGBA(engine.isLightsOut ? 0.12 : 1.0, engine.isLightsOut ? 0.12 : 1.0, engine.isLightsOut ? 0.12 : 1.0, 1)
            : RGBA(0.18 + 0.82 * lightAmbient, 0.18 + 0.82 * lightAmbient, 0.22 + 0.78 * lightAmbient, 1)
        for st in engine.statues where st.alive {
            let flip: Float = st.facing == .left ? 1 : -1
            switch st.kind {
            case .scrubbly:
                let wp = w(st.pos) + SIMD2(0, 42)
                if !isMicro && engine.isLightsOut {
                    b.sprite("scrubblyGlow", x: wp.x, y: wp.y, w: 84, h: 92, color: glow(color(1, 0.28, 0.92), 0.45))
                }
                b.sprite(pfx + "scrubbly", x: wp.x, y: wp.y, w: 76 * flip, h: 88, color: dimBody)
            case .poglet:
                let wp = w(st.pos) + SIMD2(0, 34)
                if !isMicro && engine.isLightsOut {
                    b.sprite("pogletGlow", x: wp.x, y: wp.y, w: 74, h: 82, color: glow(color(1, 0.35, 0.65), 0.45))
                }
                b.sprite(pfx + "poglet", x: wp.x, y: wp.y, w: 52 * flip, h: 72, color: dimBody)
            case .hooter:
                let wp = w(st.pos) + SIMD2(0, 23)
                if !isMicro && engine.isLightsOut {
                    b.sprite("hooterGlow", x: wp.x, y: wp.y, w: 68, h: 72, color: glow(color(0.75, 0.35, 1.0), 0.45))
                }
                b.sprite(pfx + "hooter", x: wp.x, y: wp.y, w: 44 * flip, h: 50, color: dimBody)
            }
        }

        // Dynamic Hazards (Balloons & Daggers oriented strictly along velocity vector)
        for hz in engine.hazards where hz.alive {
            let wp = w(hz.pos)
            switch hz.kind {
            case .balloon:
                let sway = isMicro ? Float(0) : sinf(Float(hz.age) * 3.5) * 0.10
                b.sprite(pfx + "balloon", x: wp.x, y: wp.y, w: 28, h: 24, rotation: sway, color: dimBody)
            case .dagger:
                if isMicro {
                    // BBC Micro sprite $25 blade points bottom-left; mirror horizontally when traveling right
                    let wDir: Float = hz.vel.x > 0 ? -28 : 28
                    b.sprite(pfx + "dagger0", x: wp.x, y: wp.y, w: wDir, h: 26)
                } else {
                    // dagger0 native blade tip points toward -3pi/4 in Metal Y-up; rotate cleanly onto travel direction
                    let targetAng = atan2f(Float(-hz.vel.y), Float(hz.vel.x))
                    let rot = targetAng + Float.pi * 0.75
                    b.sprite(pfx + "dagger0", x: wp.x, y: wp.y, w: 28, h: 26, rotation: rot)
                }
            }
        }

        // Yo-Yo string & spinning puck
        if engine.yoYo.isActive {
            let o = w(engine.yoYo.origin), tip = w(engine.yoYo.tip)
            b.segment("white", from: o, to: tip, thickness: isMicro ? 3.5 : 3.8, color: color(0.03, 0.03, 0.05))
            if !isMicro {
                b.segment("white", from: o, to: tip, thickness: 1.6, color: color(1.0, 0.94, 0.15))
                b.sprite("yoyoGlow", x: tip.x, y: tip.y, w: 34, h: 34, color: glow(color(0.32, 0.96, 1.0), engine.isLightsOut ? 0.9 : 0.35))
            }
            let yoyoFrame = Int(t * 14) % 2
            b.sprite(pfx + "yoyo\(yoyoFrame)", x: tip.x, y: tip.y, w: isMicro ? 20 : 18, h: isMicro ? 16 : 18, rotation: isMicro ? 0 : t * 14)
        }

        // Trogg the Caveman (exact 2x BBC proportions: 56x68 content, +4 pad)
        let troggAlpha: Float = (engine.trogg.invulnerableTimer > 0 && Int(time * 18) % 2 == 1) ? 0.35 : 1.0
        let tp = w(engine.trogg.pos) + SIMD2(0, 34)
        let dirChar = engine.trogg.facing == .left ? "L" : "R"
        let spriteName: String
        var troggW: Float = 60
        switch engine.trogg.motion {
        case .idle:
            spriteName = isMicro ? (pfx + "troggWalk\(dirChar)1") : "troggIdle\(dirChar)"
        case .walking:
            if isMicro {
                let f = Int(engine.trogg.walkCycle * 3.5) % 4
                spriteName = pfx + "troggWalk\(dirChar)\(f)"
            } else {
                let f = Int(engine.trogg.walkCycle * 7.0) % 8
                spriteName = "troggWalk\(dirChar)\(f)"
            }
        case .climbing:
            let f = Int(engine.trogg.climbCycle * 3.5) % 2
            spriteName = pfx + "troggClimb\(f)"
            troggW = 44
        case .jumping, .falling:
            spriteName = isMicro ? (pfx + "troggThrow\(dirChar)") : "troggWalk\(dirChar)2"
        case .throwing, .dying:
            spriteName = pfx + "troggThrow\(dirChar)"
        }
        if !isMicro && engine.isLightsOut {
            b.sprite("dot", x: tp.x, y: tp.y, w: 96, h: 96, color: glow(color(1, 0.85, 0.45), 0.45))
        }
        b.sprite(spriteName, x: tp.x, y: tp.y, w: troggW, h: 72, color: RGBA(troggAlpha, troggAlpha, troggAlpha, troggAlpha))

        // Iconic comic speech bubble on "FRAK!" death!
        if case .dying = engine.phase {
            let bx = min(max(Float(engine.cameraX + 75), tp.x + 56), Float(engine.cameraX + WorldConfig.viewportWidth - 75))
            let by = min(Float(WorldConfig.worldHeight - 36), tp.y + 42)
            b.sprite(pfx + "frakBubble", x: bx, y: by, w: 120, h: 46)
        }
    }

    // MARK: - HUD & Overlays

    private func drawHUD(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.45, min(1.4, min(W / 1440, H / 900)))
        let a = arenaRect
        let sideW = Float(a.minX)
        let sideS = max(0.52, min(s, sideW / 182.0))
        let leftX = Float(a.minX) / 2, rightX = (Float(a.maxX) + W) / 2
        let pal = engine.palette
        let label = color(0.76, 0.82, 0.92)
        let bright = color(0.98, 0.98, 0.96)

        // LEFT PANEL: Score, High Score, Light Timer Bar, Keys & Loop Twist
        h.text("SCORE", x: leftX, y: H - 72 * s, size: 15.5 * sideS, style: .body, align: .center, color: label, tracking: 2.5 * sideS)
        h.glowText(String(format: "%06d", engine.score), x: leftX, y: H - 108 * s, size: 28 * sideS, style: .mono, color: bright, glowStrength: 0.35)

        h.text("HIGH SCORE", x: leftX, y: H - 166 * s, size: 15.5 * sideS, style: .body, align: .center, color: pal.hudAccent.tint, tracking: 2.5 * sideS)
        h.glowText(String(format: "%06d", engine.highScore), x: leftX, y: H - 198 * s, size: 22 * sideS, style: .mono, color: bright * 0.9, glowStrength: 0.2)

        h.text("LIGHT TIMER", x: leftX, y: H - 262 * s, size: 15 * sideS, style: .body, align: .center, color: label, tracking: 2 * sideS)
        let barW = min(sideW * 0.78, 172 * sideS), barH: Float = 15 * sideS
        let barX = leftX - barW / 2, barY = H - 292 * s
        h.rect(x: barX, y: barY, w: barW, h: barH, color: RGBA(0.08, 0.10, 0.16, 0.9))
        let frac = Float(max(0, min(1, engine.lightTimer / max(1, engine.maxLightTimer))))
        let barCol: RGBA = engine.isLightsOut ? color(0.45, 0.45, 0.85) : (frac < 0.22 ? color(1, 0.28, 0.22) : color(1, 0.86, 0.24))
        if frac > 0 {
            h.rect(x: barX + 2, y: barY + 2, w: (barW - 4) * frac, h: barH - 4, color: barCol)
        }
        let secs = Int(ceil(engine.lightTimer))
        let lightLabel = engine.isLightsOut ? "LIGHTS OUT!" : String(format: "%d:%02d", secs / 60, secs % 60)
        h.text(lightLabel, x: leftX, y: barY - 22 * s, size: 14.5 * sideS, style: .mono, align: .center,
               color: engine.isLightsOut ? color(0.7, 0.75, 1.0) : bright * 0.9)

        h.text("KEYS", x: leftX, y: H - 368 * s, size: 14 * sideS, style: .body, align: .center, color: label, tracking: 2.5 * sideS)
        let maxKeySpan = max(18, sideW - 20)
        let keySpacing: Float = min(engine.keysTotal >= 4 ? 34 * sideS : 42 * sideS, maxKeySpan / max(1, Float(engine.keysTotal)))
        let keyW = min(34 * sideS, keySpacing * 0.88), keyH = keyW * (16.0 / 34.0)
        for i in 0..<engine.keysTotal {
            let kx = leftX + (Float(i) - Float(engine.keysTotal - 1) * 0.5) * keySpacing
            let ky = H - 404 * s
            let got = i < engine.keysCollected
            if got {
                h.sprite("keyGlow", x: kx, y: ky, w: keyW * 1.24, h: keyH * 1.85, color: glow(color(1, 0.86, 0.25), 0.75))
            }
            h.sprite("key", x: kx, y: ky, w: keyW, h: keyH, color: got ? RGBA(1, 1, 1, 1) : RGBA(0.28, 0.30, 0.36, 0.45))
        }

        h.text("LOOP MODE", x: leftX, y: H - 472 * s, size: 13 * sideS, style: .body, align: .center, color: label, tracking: 2 * sideS)
        h.glowText(engine.loopTwist.label, x: leftX, y: H - 498 * s, size: 15.5 * sideS, style: .display,
                   color: engine.loopTwist == .normal ? pal.trimAccent.tint : color(1, 0.42, 0.78), glowStrength: 0.4)

        // Secret BBC Micro Score Code phrase at bottom left
        h.text("SECRET PHRASE", x: leftX, y: 120 * s, size: 12 * sideS, style: .body, align: .center, color: pal.hudAccent.tint, tracking: 1.5 * sideS)
        let words = engine.secretPhrase.split(separator: " ")
        let line1 = words.prefix(3).joined(separator: " ")
        let line2 = words.dropFirst(3).joined(separator: " ")
        h.text(line1, x: leftX, y: 94 * s, size: 12.5 * sideS, style: .mono, align: .center, color: bright * 0.88)
        h.text(line2, x: leftX, y: 72 * s, size: 12.5 * sideS, style: .mono, align: .center, color: bright * 0.88)

        // RIGHT PANEL: Stage, Lives (Trogg Head Icons), and Controls
        h.text("STAGE", x: rightX, y: H - 72 * s, size: 15.5 * sideS, style: .body, align: .center, color: label, tracking: 2.5 * sideS)
        h.glowText("\(engine.stageNumber)", x: rightX, y: H - 114 * s, size: 40 * sideS, style: .display, color: pal.hudAccent.tint, glowStrength: 0.55)
        h.text(engine.level.theme.title, x: rightX, y: H - 142 * s, size: 13.5 * sideS, style: .body, align: .center, color: pal.trimAccent.tint, tracking: 1.5 * sideS)

        h.text("TROGG LIVES", x: rightX, y: H - 204 * s, size: 15 * sideS, style: .body, align: .center, color: label, tracking: 2 * sideS)
        let showLives = min(engine.lives, 5)
        let headKey = displayMode == .micro ? "bbc_troggHead" : "troggHead"
        let lifeStep = min(32 * sideS, max(16, sideW - 18) / max(1, Float(showLives)))
        let headSz = min(30 * sideS, lifeStep * 0.92)
        for i in 0..<showLives {
            let lx = rightX + (Float(i) - Float(showLives - 1) * 0.5) * lifeStep
            h.sprite(headKey, x: lx, y: H - 242 * s, w: headSz, h: headSz)
        }

        drawControls(into: &h, x: rightX, y: 276 * s, s: sideS)

        h.text("M mute   G \(displayMode.title.lowercased())   F full screen   Esc pause", x: W / 2, y: 10 * s,
               size: 13 * s, style: .body, align: .center, color: color(0.62, 0.68, 0.78), tracking: 1 * s)

        if let bn = banner { drawBanner(bn, into: &h, W: W, H: H, s: s) }
    }

    private func drawBanner(_ bn: Banner, into h: inout SpriteBatch, W: Float, H: Float, s: Float) {
        let inT = Float(min(1, bn.time * 4)), outT = Float(min(1, (bn.duration - bn.time) * 3))
        let a = max(0, min(inT, outT))
        let y = H * 0.56
        h.rect(x: W / 2 - 220 * s, y: y - 52 * s, w: 440 * s, h: 100 * s, color: RGBA(0.02, 0.03, 0.06, 0.72 * a))
        h.glowText(bn.title, x: W / 2, y: y, size: 36 * s, style: .display, color: bn.tint * a, glowStrength: 0.6, tracking: 4 * s)
        if !bn.subtitle.isEmpty {
            h.text(bn.subtitle, x: W / 2, y: y - 34 * s, size: 15 * s, style: .body, align: .center,
                   color: color(0.95, 0.97, 1.0) * a, tracking: 2 * s)
        }
    }

    // MARK: - Title, Pause, Initials & Game Over Overlays

    private func drawMenuPanel(title: String, items: [String], into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.65, min(1.4, H / 900))
        h.rect(x: 0, y: 0, w: W, h: H, color: RGBA(0, 0, 0, 0.65))
        h.rect(x: W / 2 - 240 * s, y: H * 0.52 - 175 * s, w: 480 * s, h: 365 * s, color: RGBA(0.02, 0.04, 0.09, 0.90))
        h.glowText(title, x: W / 2, y: H * 0.65, size: 54 * s, style: .display, color: color(0.35, 0.94, 1.0), glowStrength: 0.55, tracking: 10 * s)
        drawMenuItems(items, into: &h, W: W, topY: H * 0.52, s: s)
    }

    private func drawMenuItems(_ items: [String], into h: inout SpriteBatch, W: Float, topY: Float, s: Float) {
        menuRects = []
        for (i, item) in items.enumerated() {
            let y = topY - Float(i) * 44 * s
            let sel = i == menuIndex
            let tw = h.textWidth(item, size: 22 * s, style: .display, tracking: 2.5 * s)
            menuRects.append(CGRect(x: CGFloat(W / 2 - tw / 2 - 30 * s), y: CGFloat(y - 12 * s),
                                    width: CGFloat(tw + 60 * s), height: CGFloat(38 * s)))
            if sel {
                let pulse = 0.75 + 0.25 * sinf(Float(time) * 6)
                h.segment("vignetteBar", from: SIMD2(W / 2 - tw / 2 - 60 * s, y + 9 * s), to: SIMD2(W / 2 + tw / 2 + 60 * s, y + 9 * s),
                          thickness: 32 * s, color: glow(color(0.24, 0.85, 1.0), 0.44 * pulse))
                h.text("›", x: W / 2 - tw / 2 - 24 * s, y: y, size: 22 * s, style: .display, align: .center, color: color(0.45, 0.96, 1.0))
            }
            h.text(item, x: W / 2, y: y, size: 22 * s, style: .display, align: .center,
                   color: sel ? color(1, 1, 1) : color(0.68, 0.74, 0.82), tracking: 2.5 * s)
        }
    }

    private func drawTitle(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.55, min(1.4, min(W / 1440, H / 900)))
        let a = arenaRect
        let aMidY = Float(a.midY), aMaxY = Float(a.maxY), aH = Float(a.height)
        let ts = max(0.55, min(s, aH / 760.0))
        let sideW = Float(a.minX)
        let sideS = max(0.52, min(s, sideW / 182.0))
        h.rect(x: Float(a.minX), y: Float(a.minY), w: Float(a.width), h: Float(a.height), color: RGBA(0, 0, 0, 0.45))

        let logoW = min(Float(a.width) * 0.86, 740 * ts), logoH = logoW * 280 / 1024
        let ly = aMaxY - aH * 0.16
        h.sprite("dot", x: W / 2, y: ly, w: logoW * 1.25, h: logoH * 1.45, color: glow(color(1.0, 0.65, 0.15), 0.26))
        h.sprite("logo", x: W / 2, y: ly, w: logoW, h: logoH)
        let subW = min(Float(a.width) * 0.90, 510 * ts)
        h.rect(x: W / 2 - subW * 0.5, y: ly - logoH * 0.56 - 10 * ts, w: subW, h: 32 * ts, color: RGBA(0.02, 0.04, 0.09, 0.86))
        h.text("TROGG & HIS TRUSTY YO-YO  ·  COLLECT ALL KEYS!", x: W / 2, y: ly - logoH * 0.56, size: 15 * ts,
               style: .body, align: .center, color: color(1, 0.92, 0.48), tracking: 3.5 * ts)
        let menuTop = aMidY + aH * 0.04
        let panelW = min(Float(a.width) * 0.72, 440 * ts)
        h.rect(x: W / 2 - panelW * 0.5, y: menuTop - 160 * ts, w: panelW, h: 205 * ts, color: RGBA(0.02, 0.04, 0.09, 0.88))
        drawMenuItems(titleItems(), into: &h, W: W, topY: menuTop, s: ts)

        // Left panel: Cast & Collectibles Guide
        let leftX = Float(a.minX) / 2, rightX = (Float(a.maxX) + W) / 2
        h.text("CAST & POINTS", x: leftX, y: H * 0.78, size: 14.5 * sideS, style: .display, align: .center, color: color(0.45, 0.95, 1.0), tracking: 2.5 * sideS)
        let rows: [(String, String)] = [
            ("scrubbly", "Scrubbly   150"),
            ("poglet", "Poglet   200"),
            ("hooter", "Hooter   250"),
            ("balloon", "Balloon   100"),
            ("dagger", "Dagger   125"),
            ("key", "Key (Goal)   500"),
            ("lightBulb", "Bulb   +28s Light")
        ]
        let iconOff = min(74 * sideS, sideW * 0.36)
        let textOff = min(48 * sideS, sideW * 0.21)
        for (i, r) in rows.enumerated() {
            let y = H * 0.78 - 44 * s - Float(i) * 44 * s
            let iw: Float = r.0 == "key" ? 32 * sideS : 25 * sideS
            let ih: Float = r.0 == "key" ? 15 * sideS : 25 * sideS
            h.sprite(r.0, x: leftX - iconOff, y: y + 5 * sideS, w: iw, h: ih)
            h.text(r.1, x: leftX - textOff, y: y, size: 13.5 * sideS, style: .body, color: color(0.94, 0.96, 1.0))
        }
        h.text("Step off ledges = diagonal fall!", x: leftX, y: 92 * s, size: 12 * sideS, style: .body, align: .center, color: color(1, 0.75, 0.45))
        h.text("Long falls are fatal (FRAK!)", x: leftX, y: 70 * s, size: 12 * sideS, style: .body, align: .center, color: color(1, 0.48, 0.45))

        // Right panel: Alternates between Controls & High Scores + Secret Phrase
        if Int(time / 8) % 2 == 1 {
            h.text("HIGH SCORES", x: rightX, y: H * 0.78, size: 14.5 * sideS, style: .display, align: .center,
                   color: color(1, 0.84, 0.35), tracking: 2.5 * sideS)
            let hsOff = min(78 * sideS, sideW * 0.41)
            for (i, e) in engine.highScoreStore.entries.prefix(8).enumerated() {
                let y = H * 0.78 - 38 * s - Float(i) * 28 * s
                h.text("\(i + 1). \(e.initials)", x: rightX - hsOff, y: y, size: 14 * sideS, style: .mono, color: color(0.90, 0.94, 0.98))
                h.text("\(e.score)", x: rightX + hsOff, y: y, size: 14 * sideS, style: .mono, align: .right, color: color(0.45, 0.95, 1.0))
            }
            if let top = engine.highScoreStore.entries.first {
                h.text("TOP CODE:", x: rightX, y: 118 * s, size: 12 * sideS, style: .body, align: .center, color: color(1, 0.82, 0.35), tracking: 2 * sideS)
                let wds = HighScorePhrase.encode(score: top.score).split(separator: " ")
                h.text(wds.prefix(3).joined(separator: " "), x: rightX, y: 94 * s, size: 12.5 * sideS, style: .mono, align: .center, color: color(0.92, 0.96, 1.0))
                h.text(wds.dropFirst(3).joined(separator: " "), x: rightX, y: 72 * s, size: 12.5 * sideS, style: .mono, align: .center, color: color(0.92, 0.96, 1.0))
            }
        } else {
            drawControls(into: &h, x: rightX, y: H * 0.78, s: sideS)
        }
        h.text("M mute   G display   F full screen   Esc pause", x: W / 2, y: 10 * s, size: 13 * s, style: .body,
               align: .center, color: color(0.62, 0.68, 0.78), tracking: 1 * s)
    }

    private func drawControls(into h: inout SpriteBatch, x: Float, y: Float, s: Float) {
        let rows: [(String, String)]
        let heading: String
        switch input.lastDevice {
        case .playstation:
            heading = "DUALSENSE"
            rows = [("Move / Climb", "Stick / D-Pad"), ("Jump", "Cross"), ("Yo-Yo (Hold)", "Square / R2"), ("Pause", "Options")]
        case .xbox, .gamepad:
            heading = input.lastDevice == .xbox ? "XBOX" : "CONTROLLER"
            rows = [("Move / Climb", "Stick / D-Pad"), ("Jump", "A Button"), ("Yo-Yo (Hold)", "X / RT"), ("Pause", "Menu")]
        case .keyboard, .mouse:
            heading = "CONTROLS"
            rows = [("Move / Climb", "Arrows / WASD"), ("Jump", "Z or Up / W"), ("Yo-Yo (Hold)", "Space / X"), ("Pause", "Esc")]
        }
        h.text(heading, x: x, y: y, size: 14.5 * s, style: .display, align: .center, color: color(0.45, 0.92, 1.0), tracking: 2.5 * s)
        for (i, r) in rows.enumerated() {
            let yy = y - 34 * s - Float(i) * 44 * s
            h.text(r.0.uppercased(), x: x, y: yy, size: 12.5 * s, style: .body, align: .center, color: color(0.74, 0.80, 0.88), tracking: 1.5 * s)
            h.text(r.1, x: x, y: yy - 18 * s, size: 13.5 * s, style: .body, align: .center, color: color(0.96, 0.98, 1.0))
        }
    }

    private func drawInitials(into h: inout SpriteBatch, W: Float, H: Float) {
        guard case let .highScoreEntry(state) = engine.phase else { return }
        let s = max(0.65, min(1.4, H / 900))
        h.rect(x: 0, y: 0, w: W, h: H, color: RGBA(0, 0, 0, 0.62))
        h.glowText("NEW HIGH SCORE!", x: W / 2, y: H * 0.68, size: 50 * s, style: .display, color: color(1, 0.86, 0.25),
                   glowStrength: 0.65, tracking: 8 * s)
        h.text("\(state.score) PTS", x: W / 2, y: H * 0.60, size: 32 * s, style: .mono, align: .center, color: color(1, 1, 1))
        let letters = Array(state.initialsString)
        for i in 0..<3 {
            let x = W / 2 + Float(i - 1) * 80 * s
            let sel = i == state.activeSlot
            let pulse: Float = sel ? 0.7 + 0.3 * sinf(Float(time) * 8) : 0.4
            h.rect(x: x - 30 * s, y: H * 0.42 - 14 * s, w: 60 * s, h: 4 * s, color: glow(color(0.45, 0.95, 1.0), 1.5 * pulse))
            h.glowText(String(letters[i]), x: x, y: H * 0.42, size: 64 * s, style: .display,
                       color: sel ? color(1, 1, 1) : color(0.75, 0.80, 0.88), glowStrength: sel ? 0.5 : 0.1)
        }
        h.text("Type initials or ↑ ↓ ← →. Return to commit.", x: W / 2, y: H * 0.30, size: 18 * s, style: .body,
               align: .center, color: color(0.84, 0.90, 0.96))
    }

    private func drawGameOver(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = max(0.65, min(1.4, H / 900))
        h.rect(x: 0, y: 0, w: W, h: H, color: RGBA(0, 0, 0, 0.58))
        h.glowText("GAME OVER", x: W / 2, y: H * 0.62, size: 64 * s, style: .display, color: color(1, 0.35, 0.25), glowStrength: 0.7, tracking: 8 * s)
        h.text("FINAL SCORE: \(engine.score)", x: W / 2, y: H * 0.52, size: 28 * s, style: .mono, align: .center, color: color(1, 1, 1))
        h.text("SECRET HIGH-SCORE PHRASE:", x: W / 2, y: H * 0.44, size: 14 * s, style: .body, align: .center, color: color(1, 0.86, 0.32), tracking: 2 * s)
        h.glowText(engine.secretPhrase, x: W / 2, y: H * 0.39, size: 20 * s, style: .mono, color: color(0.45, 0.96, 1.0), glowStrength: 0.45)
        h.text("Press Space / Return for Title", x: W / 2, y: H * 0.28, size: 17 * s, style: .body, align: .center, color: color(0.82, 0.88, 0.94))
    }

    // MARK: - Screenshot / Debug Harness

    func debugPump(seconds: Double, input inp: InputState = InputState()) {
        var t = 0.0
        while t < seconds {
            stepEngine(fixedStep, input: inp)
            let targetAmb: Float = engine.isLightsOut ? 0.06 : 1.0
            lightAmbient += (targetAmb - lightAmbient) * Float(min(1, fixedStep * 12))
            effects.update(dt: Float(fixedStep))
            time += fixedStep
            t += fixedStep
        }
        fade = 1
    }

    func debugSetView(_ size: CGSize, pixelHeight: CGFloat) {
        viewPoints = size
        self.pixelHeight = Float(pixelHeight)
    }

    func debugAdvanceTitle(_ seconds: Double) {
        var t = 0.0
        while t < seconds {
            update(dt: 1.0 / 60, viewPoints: viewPoints, pixelHeight: CGFloat(pixelHeight))
            t += 1.0 / 60
        }
    }

    func debugPause() { pauseIfPlaying() }

    func debugClearEffects() { effects.reset() }
}
