import AppKit
import BBCController
import BBCFrame
import CoreGraphics
import FrakCore
import simd

protocol GameSceneHost: AnyObject {
    func toggleFullScreen()
    func quitApp()
}

extension FrakColor {
    var tint: RGBA { color(r, g, b, a) }
}

final class GameScene {
    /// The title page's extra pages, on F5, F6 and F7.
    enum Page { case none, scores, controls, cast }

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
    private var page: Page = .none

    private var time: Double = 0
    private var fade: Float = 1
    private var accumulator: Double = 0
    private let fixedStep = 1.0 / 60.0
    private var lightAmbient: Float = 1.0
    private var latchedJumpPressed = false
    private var latchedFirePressed = false

    private var lastPhaseKey = ""
    private var banner: Banner?
    /// The score of the last game played this session, for its secret phrase (F5 page, game over, initials).
    private var lastGameScore: Int?
    /// The score being entered in the table, and where it went (to highlight it on the title page).
    private var pendingEntryScore: Int?
    private var lastPlacedRank: Int?

    /// F8: keyboard only (the default), or a joystick as well; kept between runs. No mouse: the game needs too many keys.
    let controllerSession: BBCControllerSession
    private var controlMode: ControlMode { controllerSession.mode }
    private var musicOn = true
    /// The function-key strip's place in the host view (points, y up), the view's size, and the key under the mouse.
    var stripRect: CGRect = .zero
    var hostViewSize: CGSize = .zero
    var stripHover: Int?

    private var viewPoints = CGSize(width: 1024, height: 768)
    private var pixelHeight: Float = 1536
    /// The left and right edges of the world in view this frame (world units), for keeping the speech bubble on screen.
    private var viewLeft: Float = 0
    private var viewRight: Float = Float(WorldConfig.viewportWidth)

    // The 512-unit-high play field fills the 4:3 picture's height between the score line along the top (44 of the
    // picture's 768 points) and a 24-point band along the bottom (spare Troggs, light, keys). The view is as wide as the
    // picture, so more of the scrolling stage shows than the core's 640-unit camera window; the stages and the
    // camera's rules are unchanged.
    private let topBand: Float = 44, bottomBand: Float = 24
    private var viewWorldHeight: Float { Float(WorldConfig.worldHeight) * 768 / (768 - topBand - bottomBand) }
    /// The field's centre sits this far (world units) below the picture's, as the top band is deeper than the bottom.
    private var camYOffset: Float { (topBand - bottomBand) / 2 * Float(WorldConfig.worldHeight) / (768 - topBand - bottomBand) }

    private enum Overlay { case none, paused }
    private struct Banner { var title: String; var subtitle: String; var time: Double; var duration: Double; var tint: RGBA }

    init(renderer: Renderer, audio: AudioEngine, input: InputManager) {
        self.renderer = renderer
        self.audio = audio
        self.input = input
        self.controllerSession = BBCControllerSession(monitor: input.controllerMonitor, allowedModes: [.keys, .joystick])
        input.setDevices(mouse: controllerSession.isMouseActive, controller: controllerSession.isJoystickActive)
        audio.startSong(Song.title, loop: true)
    }

    // World coordinate converter: FrakCore is Y-down (0 top .. 512 bottom), Metal world is Y-up (512 top .. 0 bottom)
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

    /// Whether the game can be paused now (the core pauses only while playing or at a stage's start).
    private var canPause: Bool {
        switch engine.phase {
        case .playing, .levelIntro: return true
        default: return false
        }
    }

    private var isRetro: Bool { displayMode == .micro }

    /// The middle of the view in world units: the core's camera, widened to the picture and kept within the stage.
    private func viewCentre(viewW: Float, flipped: Bool) -> SIMD2<Float> {
        let worldW = Float(engine.level.worldWidth)
        let want = Float(engine.cameraX + WorldConfig.viewportWidth * 0.5)
        var x = worldW <= viewW ? worldW / 2 : min(max(want, viewW / 2), worldW - viewW / 2)
        if let fixed = debugCamX { x = fixed }
        let midY = Float(WorldConfig.worldHeight) * 0.5
        return SIMD2(x, flipped ? midY - camYOffset : midY + camYOffset)
    }

    // MARK: - Actions

    func startGame() {
        controllerSession.clearPauseBanner()
        effects.reset()
        audio.stopSong()
        lightAmbient = 1.0
        overlay = .none
        page = .none
        lastPlacedRank = nil
        latchedJumpPressed = false
        latchedFirePressed = false
        input.clearAll()
        engine.startNewGame()
        lastPhaseKey = ""
        watchPhase()
    }

    /// F12: Hi-Res or the BBC Micro picture.
    func cycleDisplayMode() {
        displayMode = displayMode == .modern ? .micro : .modern
    }

    func toggleMute() { muted.toggle() }

    func toggleMusic() {
        musicOn.toggle()
        audio.musicVolume = musicOn ? 1 : 0
    }

    /// Pauses the game if it is being played (also when the app loses focus).
    func pauseIfPlaying() {
        guard overlay == .none, canPause, !engine.isPaused else { return }
        engine.togglePause()
        overlay = .paused
        latchedJumpPressed = false
        latchedFirePressed = false
        input.clearAll()
    }

    private func resume() {
        guard overlay == .paused else { return }
        controllerSession.clearPauseBanner()
        if engine.isPaused { engine.togglePause() }
        overlay = .none
        input.clearAll()
    }

    /// The Game menu's Pause / Resume.
    func togglePauseFromMenu() {
        if overlay == .paused { resume() } else { pauseIfPlaying() }
    }

    func returnToTitle() {
        controllerSession.clearPauseBanner()
        overlay = .none
        page = .none
        banner = nil
        latchedJumpPressed = false
        latchedFirePressed = false
        effects.reset()
        lightAmbient = 1.0
        input.clearAll()
        engine.returnToTitle()
        lastPhaseKey = ""
        audio.startSong(Song.title, loop: true)
    }

    /// Leaves the game for the title page (F11), by way of the initials if the score makes the table.
    private func abandonGame() {
        controllerSession.clearPauseBanner()
        overlay = .none
        if !isTitle && !isEntry && !isGameOver { lastGameScore = engine.score }
        if engine.abandonToHighScoreEntry() {
            input.clearAll()
            banner = nil
            watchPhase()
        } else {
            returnToTitle()
        }
    }

    // MARK: - Function keys

    /// The twelve keys on the strip, as they stand now.
    func stripKeys() -> [StripKey] {
        let paused = overlay == .paused
        let playing = !isTitle && !isEntry
        let f8Active = (isTitle || paused) && controllerSession.canToggleF8
        let f8State: StripKey.State = f8Active ? (controllerSession.f8IsHighlighted ? .on : .normal) : .dim
        return [
            StripKey(label: "F1", title: isTitle ? "PLAY" : (paused ? "RESUME" : "PLAYING"),
                     state: isTitle || paused ? .normal : (isEntry || isGameOver ? .dim : .on)),
            StripKey(label: "F2", title: "PAUSE", status: paused ? "ON" : "",
                     state: paused ? .on : (canPause ? .normal : .dim)),
            StripKey(label: "F3", title: "SOUND", status: muted ? "OFF" : "ON"),
            StripKey(label: "F4", title: "MUSIC", status: musicOn ? "ON" : "OFF"),
            StripKey(label: "F5", title: "HI-SCORES", state: isTitle ? (page == .scores ? .on : .normal) : .dim),
            StripKey(label: "F6", title: "CONTROLS", state: isTitle ? (page == .controls ? .on : .normal) : .dim),
            StripKey(label: "F7", title: "CAST", state: isTitle ? (page == .cast ? .on : .normal) : .dim),
            StripKey(label: "F8", title: "CONTROL", status: controllerSession.mode.title, state: f8State),
            .unused(9),
            StripKey(label: "F10", title: "FULLSCRN"),
            StripKey.endGame(isActiveGame: playing, state: playing ? .normal : .dim),
            StripKey(label: "F12", title: "HI-RES", status: isRetro ? "OFF" : "ON", state: isRetro ? .normal : .on),
        ]
    }

    /// A function key pressed, or its button on the strip clicked (1-12).
    func pressKey(_ f: Int) {
        let keys = stripKeys()
        guard (1 ... 12).contains(f), keys[f - 1].state != .dim else { return }
        switch f {
        case 1:
            if isTitle { audio.menuSelect(); startGame() } else if overlay == .paused { resume() }
        case 2: if overlay == .paused { resume() } else { pauseIfPlaying() }
        case 3: toggleMute()
        case 4: toggleMusic()
        case 5: page = page == .scores ? .none : .scores; audio.menuMove()
        case 6: page = page == .controls ? .none : .controls; audio.menuMove()
        case 7: page = page == .cast ? .none : .cast; audio.menuMove()
        case 8:
            controllerSession.cycleMode()
            input.setDevices(mouse: controllerSession.isMouseActive, controller: controllerSession.isJoystickActive)
            audio.menuMove()
        case 10: host?.toggleFullScreen()
        case 11: abandonGame()
        case 12: cycleDisplayMode()
        default: break
        }
    }

    // MARK: - Update Loop

    func update(dt rawDt: Double, viewPoints size: CGSize, pixelHeight pxH: CGFloat) {
        viewPoints = size
        pixelHeight = Float(pxH)
        let dt = min(max(rawDt, 0), 0.05)
        time += dt

        let isPausedState = (overlay == .paused)
        let ctrlTick = controllerSession.tick(
            dt: dt,
            isPlaying: canPause && !isPausedState,
            isPaused: isPausedState,
            allowBatteryPopup: !isTitle && !isEntry
        )
        if ctrlTick.shouldAutoPause { pauseIfPlaying() }
        input.setDevices(mouse: controllerSession.isMouseActive, controller: controllerSession.isJoystickActive)
        for (code, f) in KeyStrip.fKeyCodes where input.wasPressed(code) { pressKey(f) }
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

    private func updateTitle(_ dt: Double) {
        stepEngine(dt, input: InputState())
        let m = input.menu()
        if page != .none, m.back { page = .none; audio.menuMove(); return }
        if m.confirm {
            audio.menuSelect()
            startGame()
        }
    }

    private func updatePaused() {
        let m = input.menu()
        if m.pause || m.back || input.consumeControllerPauseEdge() { resume() }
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
        watchPhase()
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

    // The walk is driven by the distance walked, not by time, so a planted foot stays put on the ledge. Measured from
    // the art at the size it is drawn (60 x 72 world units): in the Hi-Res frames the foot on the ground moves back
    // about 16 of the sprite's 240 pixels (4 world units) from one frame to the next; in the BBC Micro's four frames,
    // about 8 world units. Both make a full cycle (two steps) every 32 world units.
    private static let hiResStepPerFrame = 4.0
    private static let microStepPerFrame = 8.0
    private var walkDistance = 0.0
    private var lastTroggX: Double?

    /// Adds the ground covered while walking; standing still starts the next walk from its first frame.
    private func trackWalk() {
        let x = engine.trogg.pos.x
        defer { lastTroggX = x }
        switch engine.trogg.motion {
        case .walking:
            // Ignore jumps in position (a respawn or a new stage), anything more than a few steps' worth in one tick.
            if let last = lastTroggX, abs(x - last) < 12 { walkDistance += abs(x - last) }
        case .idle:
            walkDistance = 0
        default:
            break
        }
    }

    // The climb is driven by Trogg's height on the climbable, not by time: he changes hands (or, on the BBC Micro, feet)
    // once per rung, so the gripping hand or foot sits on a rung in the middle of each step, and a stop holds the frame.
    // Measured from the art at its drawn size (Trogg 44 x 72, a ladder piece 28 x 32 every 28 units):
    //  - Hi-Res: the raised hand's palm is 6 units below the top of the sprite (64 above his feet); the ladder's two
    //    rungs, and the chain's two links, sit 8 units either side of each piece's centre.
    //  - BBC Micro: the lower foot's sole is about 2.6 units above his feet; the ladder's rungs are 6 units thick, centred
    //    7.25 above and 6.75 below each piece's centre; the chain's cross-bars 5.5 either side of it.
    //  - Ropes have no rungs: one step per 19 units (the Hi-Res hands' reach) or per 14 (the BBC rung spacing).

    /// The climbable Trogg is on (the nearest one that spans his height).
    private func currentClimbable() -> ClimbablePiece? {
        let p = engine.trogg.pos
        return engine.level.climbables
            .filter { p.y >= $0.visualTopY - 80 && p.y <= $0.bottomY + 24 }
            .min { abs($0.centerX - p.x) < abs($1.centerX - p.x) }
    }

    /// The heights (world units, y down) of the rungs or links Trogg grips on this climbable, top first; nil for a rope.
    private func gripHeights(_ c: ClimbablePiece, micro: Bool) -> [Double]? {
        var ys: [Double] = []
        switch engine.level.theme {
        case .prehistoricSkies:
            for k in 0 ..< c.unitCount {
                let cy = c.visualTopY + (Double(k) + 0.5) * 28.0
                ys += micro ? [cy - 7.25, cy + 6.75] : [cy - 8.125, cy + 7.875]
            }
        case .citySkyline:
            for k in 0 ..< c.unitCount {
                let cy = c.visualTopY + 28.0 + (Double(k) + 0.5) * 28.0
                ys += micro ? [cy - 5.5, cy + 5.5] : [cy - 8.0, cy + 8.0]
            }
        case .jungleCanopy:
            return nil
        }
        return ys
    }

    /// The climbing frame for Trogg's height: 0/1 on BBC Micro, or 0...3 (2 sub-frames per rung) in Hi-Res.
    private func climbFrame(micro: Bool) -> Int {
        let y = engine.trogg.pos.y
        // Hi-Res: the raised hand's palm; BBC Micro: the lower foot's sole, measured in the render at 2.6 units above
        // his feet, so it rests on a rung in the middle of each step.
        let anchor = micro ? y - 2.6 : y - 64
        guard let c = currentClimbable() else { return 0 }
        guard let grips = gripHeights(c, micro: micro), !grips.isEmpty else {
            let step = micro ? 14.0 : 19.0
            if micro {
                let i = Int(((anchor - c.visualTopY) / step).rounded())
                return ((i % 2) + 2) % 2
            } else {
                let rungCoord = (c.bottomY - anchor) / step
                let idx = Int(floor(rungCoord * 2.0 + 0.5))
                return ((idx % 4) + 4) % 4
            }
        }
        if micro {
            var best = 0
            for (i, g) in grips.enumerated() where abs(g - anchor) < abs(grips[best] - anchor) { best = i }
            // Above the top rung or below the bottom one, keep counting in the same rhythm.
            let spacing = grips.count > 1 ? (grips.last! - grips.first!) / Double(grips.count - 1) : 14
            if anchor < grips.first! - spacing / 2 { best = -Int(((grips.first! - anchor) / spacing).rounded()) }
            if anchor > grips.last! + spacing / 2 { best = grips.count - 1 + Int(((anchor - grips.last!) / spacing).rounded()) }
            return ((best % 2) + 2) % 2
        }
        // Hi-Res: continuous rung coordinate increasing by +1.0 per rung climbed upward.
        // grips is top-first (ascending y); index grips.count - 1 is bottom rung (rungCoord = 0).
        let spacing = grips.count > 1 ? (grips.last! - grips.first!) / Double(grips.count - 1) : 16.0
        let rungCoord: Double
        if anchor <= grips.first! {
            rungCoord = Double(grips.count - 1) + (grips.first! - anchor) / spacing
        } else if anchor >= grips.last! {
            rungCoord = -(anchor - grips.last!) / spacing
        } else {
            var coord = 0.0
            for i in 0 ..< grips.count - 1 {
                let yTop = grips[i], yBot = grips[i + 1]
                if anchor >= yTop && anchor <= yBot {
                    let frac = (yBot - anchor) / max(0.001, yBot - yTop)
                    coord = Double(grips.count - 1 - (i + 1)) + frac
                    break
                }
            }
            rungCoord = coord
        }
        let idx = Int(floor(rungCoord * 2.0 + 0.5))
        return ((idx % 4) + 4) % 4
    }

    private func stepEngine(_ dt: Double, input: InputState) {
        accumulator += dt
        var steps = 0
        var stepInput = input
        while accumulator >= fixedStep && steps < 8 {
            let wasGrounded = engine.trogg.onGround
            engine.update(dt: fixedStep, input: stepInput)
            trackWalk()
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
        case let .highScoreEntry(state):
            pendingEntryScore = state.score
            lastGameScore = state.score
            banner = nil
            if lastPhaseKey != "over" { audio.startSong(Song.gameOver, loop: false) }
        case .gameOver:
            if lastPhaseKey == "entry", let sc = pendingEntryScore {
                lastPlacedRank = engine.highScoreStore.entries.firstIndex { $0.score == sc }
                pendingEntryScore = nil
            } else {
                lastGameScore = engine.score
                audio.startSong(Song.gameOver, loop: false)
            }
            banner = nil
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
        let s = H / 768
        let viewH = viewWorldHeight, viewW = viewH * W / H
        let flipY = engine.loopTwist.isUpsideDown && !isTitle
        var shakeOff = SIMD2<Float>(0, 0)
        if effects.shake > 0 { shakeOff = SIMD2(effects.r(-1, 1), effects.r(-1, 1)) * effects.shake * 0.45 }
        let c = viewCentre(viewW: viewW, flipped: flipY) + shakeOff
        viewLeft = c.x - viewW / 2
        viewRight = c.x + viewW / 2

        frame.worldXform = SIMD4(c.x, c.y, 2 / viewW, (flipY ? -2 : 2) / viewH)
        frame.hudXform = SIMD4(W / 2, H / 2, 2 / W, 2 / H)

        // The play field: the whole width of the picture, between the two bands (from the top left, normalized).
        let fieldTop = topBand * s / H, fieldH = (H - (topBand + bottomBand) * s) / H
        frame.arenaNormRect = SIMD4(0, fieldTop, 1, fieldH)
        let arenaUV = SIMD4<Float>(0, fieldTop, 1, fieldTop + fieldH)

        frame.terrain = backdropUniforms(cam: c, viewW: viewW, viewH: viewH, flipY: flipY, arenaUV: arenaUV)

        var world = SpriteBatch(atlas: atlas)
        var hud = SpriteBatch(atlas: atlas)
        drawWorld(into: &world)
        effects.draw(into: &world)

        if isTitle {
            drawTitle(into: &hud, W: W, H: H)
        } else {
            drawHUD(into: &hud, W: W, H: H)
            if isEntry {
                drawInitials(into: &hud, W: W, H: H)
            } else if isGameOver {
                drawGameOver(into: &hud, W: W, H: H)
            } else if overlay == .paused {
                drawPaused(into: &hud, W: W, H: H)
            }
        }
        if controllerSession.showLowBatteryBanner {
            BBCOverlay.drawLowBatteryBanner(
                percent: controllerSession.lowBatteryToastPercent,
                time: time,
                viewWidth: W,
                viewHeight: H,
                into: &hud
            )
        }

        frame.world = world.items
        frame.hud = hud.items
        if stripRect.width > 0, hostViewSize.width > 0 {
            var strip = SpriteBatch(atlas: atlas)
            KeyStrip.draw(stripKeys(), into: &strip, strip: stripRect, hover: stripHover)
            frame.overlay = strip.items
            let vw = Float(hostViewSize.width), vh = Float(hostViewSize.height)
            frame.overlayXform = SIMD4(vw / 2, vh / 2, 2 / vw, 2 / vh)
        }
        let bloomAmt: Float = isRetro ? 0.0 : 0.28
        frame.composite.a = SIMD4(Float(displayMode.rawValue), bloomAmt, Float(time), fade)
        frame.composite.flash = isRetro ? .zero : effects.screenFlash
        frame.composite.arenaUV = arenaUV
        // The loop twists (upside down, monochrome, strobe) act on the field only, in both pictures.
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
        switch debugClimbFrame != nil ? .climbing : (debugWalkFrame != nil ? .walking : engine.trogg.motion) {
        case .idle:
            spriteName = isMicro ? (pfx + "troggWalk\(dirChar)1") : "troggIdle\(dirChar)"
        case .walking:
            if isMicro {
                let f = debugWalkFrame ?? Int(walkDistance / Self.microStepPerFrame) % 4
                spriteName = pfx + "troggWalk\(dirChar)\(f)"
            } else {
                let f = debugWalkFrame ?? Int(walkDistance / Self.hiResStepPerFrame) % 8
                spriteName = "troggWalk\(dirChar)\(f)"
            }
        case .climbing:
            let f = debugClimbFrame ?? climbFrame(micro: isMicro)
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
            let bx = min(max(viewLeft + 75, tp.x + 56), viewRight - 75)
            let by = min(Float(WorldConfig.worldHeight - 36), tp.y + 42)
            b.sprite(pfx + "frakBubble", x: bx, y: by, w: 120, h: 46)
        }
    }

    // MARK: - Score line, bands & HUD

    private let black = RGBA(0, 0, 0, 1)
    private let labelBlue = color(0.37, 0.82, 1.0)
    private let gold = color(1, 0.85, 0.45)
    private let grey = color(0.56, 0.64, 0.75)
    private let ink = color(0.88, 0.94, 1)
    /// The text style for headings and figures: the BBC Micro's own (monospaced) letters in that picture.
    private var headStyle: FontStyle { isRetro ? .mono : .display }
    private var bodyStyle: FontStyle { isRetro ? .mono : .body }

    /// The score line along the top of the picture, as on the BBC: SCORE, HIGH and STAGE, on its own black band.
    private func drawScoreLine(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        let style = headStyle
        let size = (isRetro ? 19 : 24) * s, track = (isRetro ? 1 : 3) * s
        let y = H - 32 * s
        let value = color(0.97, 0.98, 1.0)
        h.rect(x: 0, y: H - topBand * s, w: W, h: topBand * s, color: black)
        func pair(_ label: String, _ v: String, _ x: Float, _ align: TextAlign, _ lc: RGBA) {
            let lw = h.textWidth(label + "  ", size: size, style: style, tracking: track)
            let total = lw + h.textWidth(v, size: size, style: style, tracking: track)
            let x0 = align == .left ? x : (align == .center ? x - total / 2 : x - total)
            h.text(label, x: x0, y: y, size: size, style: style, color: lc, tracking: track)
            h.text(v, x: x0 + lw, y: y, size: size, style: style, color: value, tracking: track)
        }
        pair("SCORE", String(format: "%06d", engine.score), 32 * s, .left, labelBlue)
        pair("HIGH", String(format: "%06d", engine.highScore), W / 2, .center, color(1.0, 0.85, 0.43))
        pair("STAGE", "\(engine.stageNumber) \(engine.level.theme.title)", W - 32 * s, .right, labelBlue)
    }

    /// The band along the bottom of the picture, under the play field.
    private func drawBottomBand(into h: inout SpriteBatch, W: Float, H: Float) {
        h.rect(x: 0, y: 0, w: W, h: bottomBand * H / 768, color: black)
    }

    private func drawHUD(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        drawScoreLine(into: &h, W: W, H: H)
        drawBottomBand(into: &h, W: W, H: H)
        let y = 12 * s, textY = 6 * s

        // Spare Troggs along the bottom left.
        let headKey = isRetro ? "bbc_troggHead" : "troggHead"
        for i in 0..<min(max(0, engine.lives - 1), WorldConfig.maxLives) {
            h.sprite(headKey, x: (40 + Float(i) * 24) * s, y: y, w: 20 * s, h: 20 * s)
        }

        // The loop and its twist in the middle, once the stages come round again.
        if engine.loopIndex > 0 {
            let twist = engine.loopTwist == .normal ? "" : "  ·  \(engine.loopTwist.label)"
            h.text("LOOP \(engine.loopIndex + 1)\(twist)", x: W / 2 - 90 * s, y: textY, size: 13 * s, style: .mono, align: .center,
                   color: color(1, 0.55, 0.85))
        }

        // The keys collected and the light left, along the bottom right.
        let keyW: Float = 30 * s, keyH: Float = 14 * s, keyStep: Float = 36 * s
        let keysRight = W - 32 * s
        let total = engine.keysTotal
        for i in 0..<total {
            let kx = keysRight - keyW / 2 - Float(total - 1 - i) * keyStep
            let got = i < engine.keysCollected
            if got && !isRetro {
                h.sprite("keyGlow", x: kx, y: y, w: keyW * 1.24, h: keyH * 1.85, color: glow(color(1, 0.86, 0.25), 0.6))
            }
            h.sprite(isRetro ? "bbc_key" : "key", x: kx, y: y, w: keyW, h: keyH,
                     color: got ? RGBA(1, 1, 1, 1) : RGBA(0.30, 0.30, 0.34, 0.5))
        }
        let keysLeft = keysRight - Float(total - 1) * keyStep - keyW
        h.text("KEYS", x: keysLeft - 10 * s, y: textY, size: 13 * s, style: bodyStyle, align: .right, color: grey, tracking: 2 * s)

        let frac = Float(max(0, min(1, engine.lightTimer / max(1, engine.maxLightTimer))))
        let low = frac < 0.22 && !engine.isLightsOut
        let blink: Float = low ? (Int(time * 4) % 2 == 0 ? 1 : 0.45) : 1
        let barCol: RGBA = engine.isLightsOut ? color(0.45, 0.45, 0.85) : (low ? color(1, 0.28, 0.22) : color(1, 0.86, 0.24))
        let secs = Int(ceil(engine.lightTimer))
        let lightText = engine.isLightsOut ? "OUT" : String(format: "%d:%02d", secs / 60, secs % 60)
        let timeRight = keysLeft - 70 * s
        h.text(lightText, x: timeRight, y: textY, size: 13 * s, style: .mono, align: .right, color: barCol * blink)
        let bw: Float = 140 * s, bh: Float = 8 * s
        let bx = timeRight - 48 * s - bw
        h.rect(x: bx, y: 8 * s, w: bw, h: bh, color: color(0.16, 0.18, 0.24))
        if frac > 0 {
            h.rect(x: bx, y: 8 * s, w: bw * frac, h: bh, color: isRetro ? barCol * blink : glow(barCol, 1.1 * blink))
        }
        h.text("LIGHT", x: bx - 10 * s, y: textY, size: 13 * s, style: bodyStyle, align: .right, color: grey, tracking: 2 * s)

        if let bn = banner { drawBanner(bn, into: &h, W: W, H: H, s: s) }
    }

    private func drawBanner(_ bn: Banner, into h: inout SpriteBatch, W: Float, H: Float, s: Float) {
        let inT = Float(min(1, bn.time * 4)), outT = Float(min(1, (bn.duration - bn.time) * 3))
        let a = max(0, min(inT, outT))
        let y = H * 0.56
        h.rect(x: W / 2 - 240 * s, y: y - 52 * s, w: 480 * s, h: 100 * s, color: RGBA(0, 0, 0, (isRetro ? 1 : 0.72) * a))
        h.glowText(bn.title, x: W / 2, y: y, size: 36 * s, style: headStyle, color: bn.tint * a, glowStrength: isRetro ? 0 : 0.6,
                   tracking: 4 * s)
        if !bn.subtitle.isEmpty {
            h.text(bn.subtitle, x: W / 2, y: y - 34 * s, size: 15 * s, style: bodyStyle, align: .center,
                   color: color(0.95, 0.97, 1.0) * a, tracking: 2 * s)
        }
    }

    /// The pause screen: no menu, the keys are on the strip.
    private func drawPaused(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        h.rect(x: 0, y: bottomBand * s, w: W, h: H - (topBand + bottomBand) * s, color: RGBA(0, 0, 0, 0.6))
        let endLine = "F11 TO END GAME (RETURN TO TITLE)"
        let statusLine = "F8: \(controllerSession.statusText(showNoController: false))"
        let bannerText: String
        let bannerColor: RGBA
        let hint: String
        switch controllerSession.pauseBanner {
        case .disconnected:
            bannerText = "CONTROLLER DISCONNECTED"
            bannerColor = color(1.0, 0.38, 0.24)
            hint = "RECONNECT OR PRESS SPACE / F1 FOR KEYS"
        case .reconnected:
            bannerText = "CONTROLLER RECONNECTED"
            bannerColor = color(0.45, 0.96, 0.44)
            hint = "F1, F2, ESC OR OPTIONS TO RESUME"
        case .none:
            bannerText = ""
            bannerColor = color(1, 0.92, 0.8)
            hint = "F2 OR ESC TO CARRY ON"
        }
        let pw = max(
            h.textWidth("PAUSED", size: 56 * s, style: headStyle, tracking: 10 * s),
            h.textWidth(hint, size: 15 * s, style: bodyStyle, tracking: 1.5 * s),
            h.textWidth(bannerText, size: 18 * s, style: .mono),
            h.textWidth(endLine, size: 14 * s, style: .mono),
            h.textWidth(statusLine, size: 14 * s, style: .mono)
        ) + 84 * s
        let ph: Float = 240 * s
        let py: Float = H * 0.47 - ph / 2
        h.rect(x: W / 2 - pw / 2, y: py, w: pw, h: ph, color: card)
        h.glowText("PAUSED", x: W / 2, y: py + ph - 64 * s, size: 56 * s, style: headStyle, color: color(1, 0.92, 0.8),
                   glowStrength: isRetro ? 0 : 0.5, tracking: 10 * s)
        if !bannerText.isEmpty {
            h.text(bannerText, x: W / 2, y: py + 118 * s, size: 18 * s, style: .mono, align: .center, color: bannerColor)
            h.text(hint, x: W / 2, y: py + 86 * s, size: 14 * s, style: bodyStyle, align: .center, color: color(0.92, 0.96, 1))
        } else {
            h.text(hint, x: W / 2, y: py + 100 * s, size: 15 * s, style: bodyStyle,
                   align: .center, color: color(0.84, 0.84, 0.92), tracking: 1.5 * s)
        }
        h.text(endLine, x: W / 2, y: py + 52 * s, size: 14 * s, style: .mono, align: .center, color: gold)
        h.text(statusLine, x: W / 2, y: py + 24 * s, size: 14 * s, style: .mono, align: .center, color: labelBlue)
    }

    // MARK: - Title page

    private func drawTitle(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        // The F5-F7 pages have a solid background of their own, so the field doesn't show through.
        h.rect(x: 0, y: bottomBand * s, w: W, h: H - (topBand + bottomBand) * s,
               color: page == .none ? RGBA(0, 0, 0, isRetro ? 0.55 : 0.45) : color(0.02, 0.016, 0.03))
        drawScoreLine(into: &h, W: W, H: H)
        drawBottomBand(into: &h, W: W, H: H)
        switch page {
        case .scores: drawScoresPage(into: &h, W: W, H: H); return
        case .controls: drawControlsPage(into: &h, W: W, H: H); return
        case .cast: drawCastPage(into: &h, W: W, H: H); return
        case .none: break
        }

        let tagY: Float
        if isRetro {
            // Big MODE 2 block letters on their own black, clear of the ledges.
            let r = BBCTitle.red, y = BBCTitle.yellow, m = BBCTitle.magenta
            let rows = [y, y, y, m, m, m, r, r]
            let width = min(W * 0.62, 640 * s), maxP = 16 * s
            let p = min(maxP, width / 39)
            let ly = H * 0.68
            h.rect(x: W / 2 - 39 * p / 2 - 16 * s, y: ly - 5.5 * p, w: 39 * p + 32 * s, h: 11 * p, color: black)
            BBCTitle.draw("FRAK!", into: &h, cx: W / 2, cy: ly, width: width, maxPixel: maxP, rows: rows)
            drawBang(into: &h, cx: W / 2, cy: ly, p: p, chars: 5, index: 4, rows: rows)
            tagY = ly - 5.5 * p - 24 * s
        } else {
            let ly = H * 0.68
            let logoW = min(W * 0.72, 740 * s), logoH = logoW * 280 / 1024
            // On its own dark panel, so the statues on the ledges behind don't show through the letters.
            h.rect(x: W / 2 - logoW * 0.5 - 12 * s, y: ly - logoH * 0.5 - 8 * s, w: logoW + 24 * s, h: logoH + 16 * s, color: card)
            h.sprite("dot", x: W / 2, y: ly, w: logoW * 1.2, h: logoH * 1.4, color: glow(color(1.0, 0.65, 0.15), 0.22))
            h.sprite("logo", x: W / 2, y: ly, w: logoW, h: logoH)
            tagY = ly - logoH * 0.56 - 6 * s
        }
        // Each line of text on its own black, so ledges and ladders don't run through it.
        let tag = "TROGG & HIS TRUSTY YO-YO  ·  COLLECT ALL THE KEYS!"
        backing(&h, cx: W / 2, y: tagY, w: h.textWidth(tag, size: 16 * s, style: bodyStyle, tracking: 3 * s), size: 16 * s, s: s)
        h.text(tag, x: W / 2, y: tagY, size: 16 * s, style: bodyStyle, align: .center, color: color(1, 0.92, 0.48), tracking: 3 * s)

        let blink: Float = Int(time * 2) % 2 == 0 ? 1 : 0.55
        let press = "PRESS SPACE OR F1 TO PLAY"
        backing(&h, cx: W / 2, y: H * 0.36, w: h.textWidth(press, size: 25 * s, style: headStyle, tracking: 3 * s), size: 25 * s, s: s)
        h.glowText(press, x: W / 2, y: H * 0.36, size: 25 * s, style: headStyle, color: gold * blink,
                   glowStrength: isRetro ? 0 : 0.3, tracking: 3 * s)
        let top3 = engine.highScoreStore.entries.prefix(3)
        let rowY = H * 0.27
        if !top3.isEmpty {
            let y1 = rowY - Float(top3.count - 1) * 26 * s
            h.rect(x: W / 2 - 134 * s, y: y1 - 12 * s, w: 268 * s, h: rowY - y1 + 36 * s, color: panel)
        }
        for (i, e) in top3.enumerated() {
            let y = rowY - Float(i) * 26 * s
            let c = lastPlacedRank == i ? gold : ink
            h.text("\(i + 1).", x: W / 2 - 110 * s, y: y, size: 18 * s, style: .mono, color: labelBlue)
            h.text(e.initials, x: W / 2 - 70 * s, y: y, size: 18 * s, style: .mono, color: c)
            h.text("\(e.score)", x: W / 2 + 110 * s, y: y, size: 18 * s, style: .mono, align: .right, color: c)
        }
        let hint = "F5 HIGH SCORES   ·   F6 CONTROLS   ·   F7 CAST & POINTS"
        backing(&h, cx: W / 2, y: H * 0.07, w: h.textWidth(hint, size: 14 * s, style: bodyStyle, tracking: 1 * s), size: 14 * s, s: s)
        h.text(hint, x: W / 2, y: H * 0.07, size: 14 * s, style: bodyStyle, align: .center, color: grey, tracking: 1 * s)
    }

    /// The "!" of the BBC Micro title: BBCTitle has letters only, so it is drawn here in the same 8 x 8 cell and colours.
    private func drawBang(into h: inout SpriteBatch, cx: Float, cy: Float, p: Float, chars: Int, index: Int, rows: [RGBA]) {
        let bits: [UInt8] = [0x30, 0x30, 0x30, 0x30, 0x30, 0x00, 0x30, 0x00]
        let left = cx - Float(chars * 8 - 1) * p / 2 + Float(index * 8) * p, top = cy + 3.5 * p
        for (r, b) in bits.enumerated() where b != 0 {
            h.rect(x: left + 2 * p, y: top - Float(r + 1) * p, w: 2 * p, h: p, color: rows[r])
        }
    }

    /// The dark card behind the pause, game-over and initials text (solid in the BBC Micro picture).
    private var card: RGBA { isRetro ? RGBA(0, 0, 0, 1) : RGBA(0.02, 0.03, 0.06, 0.88) }

    /// Behind title text: 70% black in Hi-Res; solid black in the BBC Micro picture, so ledges stop cleanly at its edge.
    private var panel: RGBA { isRetro ? RGBA(0, 0, 0, 1) : RGBA(0, 0, 0, 0.7) }

    /// A black panel behind one line of text centred on cx, with a little padding.
    private func backing(_ h: inout SpriteBatch, cx: Float, y: Float, w: Float, size: Float, s: Float) {
        h.rect(x: cx - w / 2 - 14 * s, y: y - 0.45 * size - 4 * s, w: w + 28 * s, h: size * 1.45 + 8 * s, color: panel)
    }

    private func pageHeading(_ title: String, into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        h.glowText(title, x: W / 2, y: H * 0.80, size: 40 * s, style: headStyle, color: gold, glowStrength: isRetro ? 0 : 0.4,
                   tracking: 6 * s)
    }

    private func pageFooter(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        h.text("ESC TO CLOSE   ·   SPACE TO PLAY", x: W / 2, y: H * 0.07, size: 14 * s, style: bodyStyle, align: .center,
               color: grey, tracking: 1 * s)
    }

    /// The secret phrase for the last game's score (or, before a game has been played, the top score's), in two lines.
    private func drawPhrase(into h: inout SpriteBatch, score: Int, label: String, W: Float, y: Float, s: Float) {
        h.text(label, x: W / 2, y: y, size: 14 * s, style: bodyStyle, align: .center, color: color(1, 0.86, 0.32), tracking: 2 * s)
        h.glowText(HighScorePhrase.encode(score: score), x: W / 2, y: y - 30 * s, size: 20 * s, style: .mono,
                   color: color(0.45, 0.96, 1.0), glowStrength: isRetro ? 0 : 0.4)
    }

    /// F5: the whole high-score table, and the secret phrase.
    private func drawScoresPage(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        pageHeading("HIGH SCORES", into: &h, W: W, H: H)
        let top = H * 0.71
        h.text("NAME", x: W / 2 - 150 * s, y: top, size: 14 * s, style: bodyStyle, color: grey, tracking: 2 * s)
        h.text("SCORE", x: W / 2 + 70 * s, y: top, size: 14 * s, style: bodyStyle, align: .right, color: grey, tracking: 2 * s)
        h.text("STAGE", x: W / 2 + 190 * s, y: top, size: 14 * s, style: bodyStyle, align: .right, color: grey, tracking: 2 * s)
        let entries = engine.highScoreStore.entries.prefix(8)
        for (i, e) in entries.enumerated() {
            let y = top - 40 * s - Float(i) * 34 * s
            let c = lastPlacedRank == i ? gold : ink
            h.text("\(i + 1).", x: W / 2 - 200 * s, y: y, size: 22 * s, style: .mono, color: labelBlue)
            h.text(e.initials, x: W / 2 - 150 * s, y: y, size: 22 * s, style: .mono, color: c)
            h.text("\(e.score)", x: W / 2 + 70 * s, y: y, size: 22 * s, style: .mono, align: .right, color: c)
            h.text("\(e.stage)", x: W / 2 + 190 * s, y: y, size: 22 * s, style: .mono, align: .right, color: grey)
        }
        if entries.isEmpty {
            h.text("NO SCORES YET", x: W / 2, y: top - 80 * s, size: 20 * s, style: bodyStyle, align: .center, color: grey)
        }
        if let sc = lastGameScore {
            drawPhrase(into: &h, score: sc, label: "SECRET PHRASE FOR YOUR LAST SCORE (\(sc))", W: W, y: H * 0.21, s: s)
        } else if let best = entries.first {
            drawPhrase(into: &h, score: best.score, label: "SECRET PHRASE FOR THE TOP SCORE (\(best.score))", W: W, y: H * 0.21, s: s)
        }
        pageFooter(into: &h, W: W, H: H)
    }

    /// F6: the keyboard and the controller.
    private func drawControlsPage(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        pageHeading("CONTROLS", into: &h, W: W, H: H)
        let groups: [(String, [(String, String)])] = [
            ("KEYBOARD", [("Move / Climb", "← → ↑ ↓  or  W A S D"), ("Jump", "Z, or ↑ / W off a ladder"),
                          ("Yo-yo (hold)", "Space, X or Shift"), ("Pause", "F2, Esc or P")]),
            ("CONTROLLER", [("Move / Climb", "Left stick or D-pad"), ("Jump", "A / ✕"),
                            ("Yo-yo (hold)", "X / □, B / ○, R1 or R2"), ("Pause", "Menu / Options")]),
        ]
        var y = H * 0.70
        for (heading, rows) in groups {
            h.text(heading, x: W / 2, y: y, size: 16 * s, style: headStyle, align: .center, color: labelBlue, tracking: 3 * s)
            y -= 30 * s
            for r in rows {
                h.text(r.0.uppercased(), x: W / 2 - 20 * s, y: y, size: 14 * s, style: bodyStyle, align: .right,
                       color: color(0.62, 0.72, 0.82), tracking: 2 * s)
                h.text(r.1, x: W / 2, y: y, size: 16 * s, style: .body, color: color(0.92, 0.96, 1))
                y -= 26 * s
            }
            y -= 22 * s
        }
        h.text("Step off a ledge to drop diagonally; a long fall is fatal (FRAK!)", x: W / 2, y: H * 0.17, size: 15 * s,
               style: .body, align: .center, color: color(1, 0.75, 0.45))
        h.text("F8 CHOOSES KEYS OR JOYSTICK   ·   NOW: \(controllerSession.statusText(showNoController: true))", x: W / 2, y: H * 0.12, size: 15 * s, style: bodyStyle,
               align: .center, color: gold, tracking: 1.5 * s)
        pageFooter(into: &h, W: W, H: H)
    }

    /// F7: the cast and what each is worth, with their sprites.
    private func drawCastPage(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        pageHeading("CAST & POINTS", into: &h, W: W, H: H)
        let pfx = isRetro ? "bbc_" : ""
        let rows: [(String, Float, Float, String, String)] = [
            ("scrubbly", 38, 44, "Scrubbly (stage 1): hit with the yo-yo", "\(EnemyKind.scrubbly.points)"),
            ("poglet", 32, 44, "Poglet (stage 2): hit with the yo-yo", "\(EnemyKind.poglet.points)"),
            ("hooter", 39, 44, "Hooter (stage 3): hit with the yo-yo", "\(EnemyKind.hooter.points)"),
            ("balloon", 34, 29, "Balloon: burst it with the yo-yo", "\(HazardKind.balloon.points)"),
            ("dagger0", 32, 30, "Dagger: knock it away with the yo-yo", "\(HazardKind.dagger.points)"),
            ("key", 46, 21, "Key: collect them all to clear the stage", "\(PickupKind.key.points)"),
            ("lightBulb", 26, 32, "Bulb: \(Int(WorldConfig.lightBulbBonusSeconds)) more seconds of light", "\(PickupKind.lightBulb.points)"),
            ("gem", 32, 25, "Gem", "\(PickupKind.gem.points)"),
        ]
        for (i, r) in rows.enumerated() {
            let y = H * 0.70 - Float(i) * 50 * s
            h.sprite(pfx + r.0, x: W / 2 - 230 * s, y: y + 7 * s, w: r.1 * s, h: r.2 * s)
            h.text(r.3, x: W / 2 - 180 * s, y: y, size: 19 * s, style: .body, color: color(0.90, 0.95, 1))
            h.text(r.4, x: W / 2 + 250 * s, y: y, size: 19 * s, style: .mono, align: .right, color: gold)
        }
        h.text("An extra Trogg every \(WorldConfig.extraLifeInterval.formatted()) points. When the light runs out, it's dark!",
               x: W / 2, y: H * 0.135, size: 15 * s, style: .body, align: .center, color: color(0.72, 0.82, 0.90))
        pageFooter(into: &h, W: W, H: H)
    }

    // MARK: - Initials & game over

    private func drawInitials(into h: inout SpriteBatch, W: Float, H: Float) {
        guard case let .highScoreEntry(state) = engine.phase else { return }
        let s = H / 768
        h.rect(x: 0, y: bottomBand * s, w: W, h: H - (topBand + bottomBand) * s, color: RGBA(0, 0, 0, 0.62))
        h.rect(x: W / 2 - 330 * s, y: H * 0.14, w: 660 * s, h: H * 0.66, color: card)
        h.glowText("NEW HIGH SCORE!", x: W / 2, y: H * 0.72, size: 50 * s, style: headStyle, color: color(1, 0.86, 0.25),
                   glowStrength: isRetro ? 0 : 0.65, tracking: 8 * s)
        h.text("\(state.score)", x: W / 2, y: H * 0.64, size: 34 * s, style: .mono, align: .center, color: color(1, 1, 1))
        let letters = Array(state.initialsString)
        for i in 0..<3 {
            let x = W / 2 + Float(i - 1) * 80 * s
            let sel = i == state.activeSlot
            let pulse: Float = sel ? 0.7 + 0.3 * sinf(Float(time) * 8) : 0.4
            h.rect(x: x - 30 * s, y: H * 0.47 - 14 * s, w: 60 * s, h: 4 * s, color: glow(color(0.45, 0.95, 1.0), 1.5 * pulse))
            h.glowText(String(letters[i]), x: x, y: H * 0.47, size: 64 * s, style: headStyle,
                       color: sel ? color(1, 1, 1) : color(0.75, 0.80, 0.88), glowStrength: sel && !isRetro ? 0.5 : 0.1)
        }
        h.text("Type your initials, or use ↑ ↓ ← →.  Return to advance.", x: W / 2, y: H * 0.36, size: 18 * s, style: .body,
               align: .center, color: color(0.84, 0.90, 0.96))
        drawPhrase(into: &h, score: state.score, label: "YOUR SECRET HIGH-SCORE PHRASE", W: W, y: H * 0.22, s: s)
    }

    private func drawGameOver(into h: inout SpriteBatch, W: Float, H: Float) {
        let s = H / 768
        h.rect(x: 0, y: bottomBand * s, w: W, h: H - (topBand + bottomBand) * s, color: RGBA(0, 0, 0, 0.58))
        h.rect(x: W / 2 - 330 * s, y: H * 0.21, w: 660 * s, h: H * 0.49, color: card)
        h.glowText("GAME OVER", x: W / 2, y: H * 0.62, size: 64 * s, style: headStyle, color: color(1, 0.35, 0.25),
                   glowStrength: isRetro ? 0 : 0.7, tracking: 8 * s)
        h.text("FINAL SCORE  \(engine.score)", x: W / 2, y: H * 0.52, size: 28 * s, style: .mono, align: .center, color: color(1, 1, 1))
        drawPhrase(into: &h, score: engine.score, label: "SECRET HIGH-SCORE PHRASE", W: W, y: H * 0.43, s: s)
        h.text("PRESS SPACE FOR THE TITLE PAGE", x: W / 2, y: H * 0.26, size: 17 * s, style: bodyStyle, align: .center,
               color: color(0.82, 0.88, 0.94), tracking: 1.5 * s)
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

    /// Draws this walking frame whatever Trogg is doing (for measuring the walk art), or nil.
    var debugWalkFrame: Int?
    /// The climbing frame that would be drawn now (for the climb-strip check).
    func debugClimbFrameNow() -> Int { climbFrame(micro: displayMode == .micro) }

    /// Draws this climbing frame whatever Trogg is doing (for measuring the climb art), or nil.
    var debugClimbFrame: Int?

    /// Holds the view's centre at a world x (for the walk-strip check), or nil to follow the camera.
    var debugCamX: Float?

    /// The view's scale (picture points per world unit) and centre in world units (y up), for cropping snapshots.
    func debugViewMapping() -> (scale: Float, centre: SIMD2<Float>) {
        let H = Float(viewPoints.height), W = Float(viewPoints.width)
        let viewW = viewWorldHeight * W / H
        return (H / viewWorldHeight, viewCentre(viewW: viewW, flipped: false))
    }

    /// Sets the time shown by blinking text (so a snapshot catches it lit).
    func debugSetTime(_ t: Double) { time = t }
}
