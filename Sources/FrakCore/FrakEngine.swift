import Foundation

public final class FrakEngine {
    public private(set) var phase: GamePhase = .title
    public private(set) var stageNumber: Int = 1 // 1..∞, cycles Levels 1..3 + loop twists
    public private(set) var level: LevelBlueprint
    public private(set) var trogg: TroggState
    public private(set) var yoYo: YoYoState = YoYoState()
    public private(set) var statues: [EnemyStatue] = []
    public private(set) var pickups: [PickupItem] = []
    public private(set) var hazards: [MovingHazard] = []

    public private(set) var score: Int = 0
    public private(set) var lives: Int = 3
    public private(set) var keysCollected: Int = 0
    public private(set) var keysTotal: Int = 3
    public private(set) var lightTimer: Double = 120.0
    public private(set) var maxLightTimer: Double = 120.0
    public private(set) var isLightsOut: Bool = false

    public private(set) var cameraX: Double = 0
    public private(set) var lastSafePos: Vec2
    public private(set) var nextExtraLifeScore: Int = WorldConfig.extraLifeInterval
    public private(set) var isPaused: Bool = false
    public private(set) var elapsedTime: Double = 0

    public let highScoreStore: HighScoreStore

    private var soundEvents: [SoundEvent] = []
    private var hapticEvents: [HapticEvent] = []
    private var nextHazardId: Int = 1000
    private var balloonSpawnTimer: Double = 2.8
    private var daggerSpawnTimer: Double = 3.6
    private var footstepTimer: Double = 0
    private var attractTime: Double = 0
    private var mustReleaseUpBeforeClimb: Bool = false
    private var mustReleaseDownBeforeClimb: Bool = false
    private var activeClimbableIndex: Int? = nil
    private var fireBufferTimer: Double = 0
    private var rngState: UInt64 = 0xCAFEBABEDEADBEEF

    public var levelIndex: Int { ((stageNumber - 1) % 3 + 3) % 3 }
    public var loopIndex: Int { max(0, (stageNumber - 1) / 3) }
    public var loopTwist: LoopTwist { LoopTwist.forLoop(loopIndex) }
    public var palette: LevelPalette { LevelPalette.palette(for: level.theme) }
    public var highScore: Int { max(score, highScoreStore.topScore) }
    public var secretPhrase: String { HighScorePhrase.encode(score: score) }

    public init(highScoreStore: HighScoreStore = HighScoreStore()) {
        self.highScoreStore = highScoreStore
        let bp = LevelData.level(index: 0)
        self.level = bp
        self.trogg = TroggState(pos: bp.startPos)
        self.lastSafePos = bp.startPos
        self.statues = bp.statues
        self.pickups = bp.pickups
        self.keysTotal = max(1, bp.pickups.filter { $0.kind == .key }.count)
        self.cameraX = 0
    }

    // MARK: - Game Lifecycle

    public func startNewGame() {
        score = 0
        lives = 3
        nextExtraLifeScore = WorldConfig.extraLifeInterval
        stageNumber = 1
        isPaused = false
        loadStage(stageNumber, resetPickups: true)
        phase = .levelIntro(timer: 1.8)
        soundEvents.append(.levelStart)
    }

    public func returnToTitle() {
        isPaused = false
        stageNumber = 1
        loadStage(1, resetPickups: true)
        phase = .title
    }

    /// Ends the game early (F11): to the high-score entry if the score makes the table. Returns whether it did;
    /// otherwise the caller goes straight back to the title.
    public func abandonToHighScoreEntry() -> Bool {
        switch phase {
        case .title, .highScoreEntry, .gameOver: return false
        default: break
        }
        isPaused = false
        guard highScoreStore.qualifies(score: score) else { return false }
        phase = .highScoreEntry(HighScoreEntryState(score: score, stage: stageNumber))
        return true
    }

    public func togglePause() {
        switch phase {
        case .playing, .levelIntro:
            isPaused.toggle()
        default:
            break
        }
    }

    public func drainSoundEvents() -> [SoundEvent] {
        let out = soundEvents
        soundEvents.removeAll(keepingCapacity: true)
        return out
    }

    public func drainHapticEvents() -> [HapticEvent] {
        let out = hapticEvents
        hapticEvents.removeAll(keepingCapacity: true)
        return out
    }

    // MARK: - High Score Entry

    public func highScoreMoveChar(delta: Int) {
        guard case .highScoreEntry(var state) = phase else { return }
        let count = HighScoreEntryState.alphabet.count
        let cur = state.letters[state.activeSlot]
        state.letters[state.activeSlot] = ((cur + delta) % count + count) % count
        phase = .highScoreEntry(state)
    }

    public func highScoreNextSlot() {
        guard case .highScoreEntry(var state) = phase else { return }
        if state.activeSlot < 2 {
            state.activeSlot += 1
            phase = .highScoreEntry(state)
        } else {
            highScoreCommit()
        }
    }

    public func highScorePrevSlot() {
        guard case .highScoreEntry(var state) = phase else { return }
        if state.activeSlot > 0 {
            state.activeSlot -= 1
            phase = .highScoreEntry(state)
        }
    }

    public func highScoreTypeChar(_ char: Character) {
        guard case .highScoreEntry(var state) = phase else { return }
        let upper = Character(String(char).uppercased())
        if let idx = HighScoreEntryState.alphabet.firstIndex(of: upper) {
            state.letters[state.activeSlot] = idx
            if state.activeSlot < 2 { state.activeSlot += 1 }
            phase = .highScoreEntry(state)
        }
    }

    public func highScoreBackspace() {
        guard case .highScoreEntry(var state) = phase else { return }
        if state.activeSlot > 0 { state.activeSlot -= 1 }
        state.letters[state.activeSlot] = 0
        phase = .highScoreEntry(state)
    }

    public func highScoreCommit() {
        guard case .highScoreEntry(let state) = phase else { return }
        highScoreStore.record(initials: state.initialsString, score: state.score, stage: state.stage)
        phase = .gameOver
    }

    // MARK: - Fixed-Step Simulation

    public func update(dt: Double, input: InputState = InputState()) {
        guard !isPaused else { return }
        elapsedTime += dt

        switch phase {
        case .title:
            updateAttractDemo(dt: dt)

        case let .levelIntro(timer):
            let next = timer - dt
            if next <= 0 {
                phase = .playing
            } else {
                phase = .levelIntro(timer: next)
            }

        case .playing:
            updatePlaying(dt: dt, input: input)

        case let .dying(timer, reason):
            let next = timer - dt
            if next <= 0 {
                if lives > 0 {
                    respawnTrogg()
                    phase = .playing
                } else if highScoreStore.qualifies(score: score) {
                    phase = .highScoreEntry(HighScoreEntryState(score: score, stage: stageNumber))
                } else {
                    phase = .gameOver
                }
            } else {
                phase = .dying(timer: next, reason: reason)
            }

        case let .levelClear(timer, bonus):
            let next = timer - dt
            if next <= 0 {
                stageNumber += 1
                loadStage(stageNumber, resetPickups: true)
                phase = .levelIntro(timer: 1.9)
                soundEvents.append(.levelStart)
            } else {
                phase = .levelClear(timer: next, timeBonus: bonus)
            }

        case .highScoreEntry, .gameOver:
            break
        }
    }

    private func updateAttractDemo(dt: Double) {
        attractTime += dt
        // Gentle title-screen demo patrolling on the starting ledge and throwing yo-yo
        let cycle = attractTime.truncatingRemainder(dividingBy: 5.0)
        var inp = InputState()
        if cycle < 0.14 && trogg.pos.x < level.startPos.x + 12 { inp.right = true }
        else if cycle < 1.2 { inp.firePressed = attractTime.truncatingRemainder(dividingBy: 0.45) < dt; inp.fireHeld = true }
        else if cycle < 1.5 && trogg.pos.x > level.startPos.x - 10 { inp.left = true }
        else if cycle < 2.8 { inp.firePressed = attractTime.truncatingRemainder(dividingBy: 0.45) < dt; inp.fireHeld = true }
        updateTrogg(dt: dt, input: inp, allowDeath: false)
        updateYoYo(dt: dt, input: inp)
        updateCamera(dt: dt)
    }

    private func updatePlaying(dt: Double, input: InputState) {
        if trogg.invulnerableTimer > 0 {
            trogg.invulnerableTimer = max(0, trogg.invulnerableTimer - dt)
        }

        // Countdown light timer
        if !isLightsOut {
            lightTimer = max(0, lightTimer - dt)
            if lightTimer <= 0 {
                isLightsOut = true
                soundEvents.append(.lightsOut)
            }
        }

        updateTrogg(dt: dt, input: input, allowDeath: true)
        if case .dying = phase { return }

        updateYoYo(dt: dt, input: input)
        updateHazards(dt: dt)
        if case .dying = phase { return }

        checkStatueCollisions()
        if case .dying = phase { return }

        checkPickups()
        updateCamera(dt: dt)
    }

    // MARK: - Trogg Physics & Movement

    private func updateTrogg(dt: Double, input: InputState, allowDeath: Bool) {
        if !input.up {
            mustReleaseUpBeforeClimb = false
        }
        if !input.down {
            mustReleaseDownBeforeClimb = false
        }
        let rawMove: Double = input.moveX ?? ((input.left ? -1 : 0) + (input.right ? 1 : 0))
        let moveDir: Double = min(1.0, max(-1.0, rawMove))
        let moveSign: Double = abs(moveDir) > 0.05 ? (moveDir < 0 ? -1.0 : 1.0) : 0.0
        if moveSign != 0 && !yoYo.isActive {
            trogg.facing = moveSign < 0 ? .left : .right
        }

        let climbReachX = 18.0

        // Grabbing / climbing ladder, rope, or chain
        if !trogg.onLadder && !yoYo.isActive {
            if trogg.onGround && input.up && !mustReleaseUpBeforeClimb,
               let hit = climbableToGrabUp(at: trogg.pos, reachX: climbReachX) {
                enterClimbable(index: hit.index, hit.piece)
                let effBottom = level.effectiveBottomY(for: hit.piece)
                if trogg.pos.y > effBottom {
                    trogg.pos.y = effBottom
                }
                return
            } else if input.down && !mustReleaseDownBeforeClimb,
                      let hit = climbableToGrabDown(at: trogg.pos, reachX: climbReachX) {
                enterClimbable(index: hit.index, hit.piece)
                trogg.pos.y = max(trogg.pos.y + 4.0, hit.piece.climbTopY + 4.0)
                return
            }
        }

        if trogg.onLadder {
            guard let active = activeClimbable(at: trogg.pos) else {
                trogg.onLadder = false
                activeClimbableIndex = nil
                trogg.onGround = false
                trogg.fallStartY = trogg.pos.y
                trogg.motion = .falling
                return
            }
            activeClimbableIndex = active.index
            let c = active.piece
            let effBottom = level.effectiveBottomY(for: c)

            if input.jumpPressed {
                // Jump off ladder cleanly
                trogg.onLadder = false
                activeClimbableIndex = nil
                trogg.onGround = false
                trogg.vel = Vec2(moveSign * WorldConfig.jumpMoveSpeedX * 0.85, WorldConfig.jumpVelocityY)
                trogg.fallStartY = trogg.pos.y
                trogg.motion = .jumping
                soundEvents.append(.jump)
                return
            }

            let climbDir: Double = (input.up ? -1 : 0) + (input.down ? 1 : 0)
            trogg.vel = Vec2(0, climbDir * WorldConfig.climbSpeed)
            trogg.pos.y += trogg.vel.y * dt
            if climbDir != 0 {
                trogg.climbCycle += abs(trogg.vel.y) * dt * 0.12
            }
            trogg.fallStartY = trogg.pos.y

            // Pull smoothly toward climbable center
            trogg.pos.x += (c.centerX - trogg.pos.x) * min(1, dt * 16)

            // 1) Auto-top-out cleanly onto the upper platform when holding Up reaches climbTopY
            if climbDir < 0 && trogg.pos.y <= c.climbTopY + 2.0 {
                trogg.onLadder = false
                activeClimbableIndex = nil
                trogg.onGround = true
                mustReleaseUpBeforeClimb = true
                trogg.pos.y = c.climbTopY
                if let topPlat = level.supportingPlatform(x: trogg.pos.x, y: c.climbTopY, tol: 8.0, footHalf: 14.0) {
                    trogg.pos.x = min(max(topPlat.minX + 6.0, c.centerX), topPlat.maxX - 6.0)
                }
                trogg.vel = .zero
                trogg.fallStartY = trogg.pos.y
                trogg.motion = abs(moveDir) > 0.05 ? .walking : .idle
                recordSafePosIfValid()
                return
            }

            // 2) Effortless sideways step-off onto any adjacent/intersecting platform deck
            if abs(moveDir) > 0.15, let stepPlat = sidewaysStepPlatform(from: trogg.pos, dir: moveSign, climbable: c) {
                trogg.onLadder = false
                activeClimbableIndex = nil
                trogg.onGround = true
                trogg.pos.y = stepPlat.topY
                trogg.pos.x = min(max(trogg.pos.x + moveSign * 8.0, stepPlat.minX + 4.0), stepPlat.maxX - 4.0)
                trogg.vel = Vec2(moveSign * WorldConfig.walkSpeed, 0)
                trogg.fallStartY = stepPlat.topY
                trogg.motion = .walking
                recordSafePosIfValid()
                return
            }

            // 3) Reaching bottom of climbable
            if climbDir > 0 && trogg.pos.y >= effBottom {
                if let floorPlat = level.supportingPlatform(x: trogg.pos.x, y: effBottom, tol: 22.0, footHalf: 12.0) {
                    trogg.onLadder = false
                    activeClimbableIndex = nil
                    trogg.onGround = true
                    mustReleaseDownBeforeClimb = true
                    trogg.pos.y = floorPlat.topY
                    trogg.vel = .zero
                    trogg.fallStartY = floorPlat.topY
                    trogg.motion = .idle
                    recordSafePosIfValid()
                    return
                } else {
                    // Dangling rope/chain with empty sky underneath -> drop cleanly off bottom
                    trogg.onLadder = false
                    activeClimbableIndex = nil
                    trogg.onGround = false
                    mustReleaseDownBeforeClimb = true
                    trogg.pos.y = effBottom + 2.0
                    trogg.vel = Vec2(0, 12.0)
                    trogg.fallStartY = trogg.pos.y
                    trogg.motion = .falling
                    return
                }
            }

            trogg.pos.y = max(c.climbTopY, min(effBottom, trogg.pos.y))
            trogg.motion = .climbing
            trogg.pos.x = min(max(WorldConfig.troggHalfWidth, trogg.pos.x), level.worldWidth - WorldConfig.troggHalfWidth)
            return
        }

        // Ground & Airborne movement
        if trogg.onGround {
            trogg.fallStartY = trogg.pos.y

            if input.jumpPressed && !yoYo.isActive {
                mustReleaseUpBeforeClimb = false
                trogg.onGround = false
                trogg.vel = Vec2(moveSign * WorldConfig.jumpMoveSpeedX, WorldConfig.jumpVelocityY)
                trogg.fallStartY = trogg.pos.y
                trogg.motion = .jumping
                soundEvents.append(.jump)
            } else {
                // Walking pauses briefly while extending yo-yo (classic Frak! stance)
                trogg.vel.x = yoYo.isActive ? 0 : moveDir * WorldConfig.walkSpeed
                trogg.vel.y = 0
                trogg.pos.x += trogg.vel.x * dt
                trogg.pos.x = min(max(WorldConfig.troggHalfWidth, trogg.pos.x), level.worldWidth - WorldConfig.troggHalfWidth)

                if abs(trogg.vel.x) > 1 {
                    trogg.walkCycle += abs(trogg.vel.x) * dt * 0.08
                    footstepTimer += dt
                    if footstepTimer >= 0.22 {
                        footstepTimer = 0
                        soundEvents.append(.footstep)
                    }
                }

                // Check if ground support vanished under feet -> authentic diagonal slide-fall!
                if let p = level.supportingPlatform(x: trogg.pos.x, y: trogg.pos.y, tol: 6.0) {
                    trogg.pos.y = p.topY
                    trogg.motion = yoYo.isActive ? .throwing : (abs(trogg.vel.x) > 1 ? .walking : .idle)
                    recordSafePosIfValid()
                } else {
                    trogg.onGround = false
                    // Signature Frak! mechanic: stepping off a ledge launches a diagonal slide-fall
                    let slideDir = moveSign != 0 ? moveSign : trogg.facing.rawValue
                    trogg.vel = Vec2(slideDir * WorldConfig.slideFallSpeedX, 18.0)
                    trogg.fallStartY = trogg.pos.y
                    trogg.motion = .falling
                }
            }
        } else {
            // Airborne (jumping or diagonal slide-falling)
            let prevY = trogg.pos.y
            let prevVy = trogg.vel.y

            if trogg.motion == .jumping {
                if moveSign != 0 {
                    let targetVx = moveSign * WorldConfig.jumpMoveSpeedX
                    trogg.vel.x += (targetVx - trogg.vel.x) * min(1, dt * 6.0)
                }
            } else {
                if moveSign != 0 {
                    trogg.vel.x += moveSign * 48.0 * dt
                    let maxDrift = WorldConfig.slideFallSpeedX * 1.2
                    trogg.vel.x = min(max(-maxDrift, trogg.vel.x), maxDrift)
                }
            }

            trogg.vel.y = min(WorldConfig.maxFallSpeed, trogg.vel.y + WorldConfig.gravity * dt)

            if prevVy <= 0 && trogg.vel.y > 0 {
                trogg.fallStartY = min(trogg.fallStartY, prevY)
            }
            if trogg.vel.y > 0 && prevVy <= 0 {
                trogg.fallStartY = prevY
            }

            trogg.pos.x += trogg.vel.x * dt
            trogg.pos.x = min(max(WorldConfig.troggHalfWidth, trogg.pos.x), level.worldWidth - WorldConfig.troggHalfWidth)
            trogg.pos.y += trogg.vel.y * dt

            // Catch ladder/rope/chain mid-air if holding up or down
            if (input.up && !mustReleaseUpBeforeClimb) || (input.down && !mustReleaseDownBeforeClimb),
               let hit = climbableIndexed(nearX: trogg.pos.x, y: trogg.pos.y, minYPad: -4.0, maxYPad: 12.0, reachX: 16.0) {
                enterClimbable(index: hit.index, hit.piece)
                let effBottom = level.effectiveBottomY(for: hit.piece)
                trogg.pos.y = min(max(hit.piece.climbTopY + 2.0, trogg.pos.y), effBottom)
                return
            }

            if trogg.vel.y > 0 {
                if let floorY = findFloorCrossing(x: trogg.pos.x, prevY: prevY, newY: trogg.pos.y) {
                    let fallDist = floorY - trogg.fallStartY
                    trogg.pos.y = floorY
                    trogg.vel = .zero
                    trogg.onGround = true
                    if allowDeath && fallDist > WorldConfig.maxSafeFall {
                        triggerDeath(reason: .fatalFall)
                        return
                    }
                    trogg.fallStartY = floorY
                    trogg.motion = .idle
                    recordSafePosIfValid()
                    return
                }
            }

            trogg.motion = trogg.vel.y < 0 ? .jumping : .falling
            if allowDeath && trogg.pos.y > WorldConfig.worldHeight + 14 {
                triggerDeath(reason: .abyssFall)
                return
            }
        }
    }

    private func enterClimbable(index: Int, _ c: ClimbablePiece) {
        trogg.onLadder = true
        activeClimbableIndex = index
        trogg.onGround = false
        trogg.vel = .zero
        trogg.pos.x = c.centerX
        trogg.fallStartY = trogg.pos.y
        trogg.motion = .climbing
    }

    private func climbableIndexed(nearX x: Double, y: Double, minYPad: Double, maxYPad: Double, reachX: Double) -> (index: Int, piece: ClimbablePiece)? {
        var best: (Int, ClimbablePiece)?
        var bestDx = Double.infinity
        for (i, c) in level.climbables.enumerated() {
            let dx = abs(x - c.centerX)
            let effBottom = level.effectiveBottomY(for: c)
            if dx <= reachX && y >= (c.climbTopY - minYPad) && y <= (effBottom + maxYPad) && dx < bestDx {
                best = (i, c)
                bestDx = dx
            }
        }
        return best
    }

    private func climbableToGrabUp(at pos: Vec2, reachX: Double) -> (index: Int, piece: ClimbablePiece)? {
        var best: (Int, ClimbablePiece)?
        var bestDx = Double.infinity
        for (i, c) in level.climbables.enumerated() {
            let dx = abs(pos.x - c.centerX)
            let effBottom = level.effectiveBottomY(for: c)
            if dx <= reachX && pos.y >= c.climbTopY + 3.0 && pos.y <= effBottom + 18.0 && dx < bestDx {
                best = (i, c)
                bestDx = dx
            }
        }
        return best
    }

    private func climbableToGrabDown(at pos: Vec2, reachX: Double) -> (index: Int, piece: ClimbablePiece)? {
        var best: (Int, ClimbablePiece)?
        var bestDx = Double.infinity
        for (i, c) in level.climbables.enumerated() {
            let dx = abs(pos.x - c.centerX)
            let effBottom = level.effectiveBottomY(for: c)
            if dx <= reachX && pos.y >= c.climbTopY - 8.0 && pos.y <= effBottom - 4.0 && dx < bestDx {
                best = (i, c)
                bestDx = dx
            }
        }
        return best
    }

    private func activeClimbable(at pos: Vec2) -> (index: Int, piece: ClimbablePiece)? {
        if let idx = activeClimbableIndex, idx >= 0, idx < level.climbables.count {
            let c = level.climbables[idx]
            let effBottom = level.effectiveBottomY(for: c)
            if abs(pos.x - c.centerX) <= 24.0 && pos.y >= (c.climbTopY - 12.0) && pos.y <= (effBottom + 16.0) {
                return (idx, c)
            }
        }
        return climbableIndexed(nearX: pos.x, y: pos.y, minYPad: 12.0, maxYPad: 16.0, reachX: 24.0)
    }

    private func sidewaysStepPlatform(from pos: Vec2, dir: Double, climbable c: ClimbablePiece) -> PlatformPiece? {
        // Near top deck or intersecting intermediate platform: allow clean sideways walk-off without delicate tapping
        let probeX = pos.x + dir * 10.0
        var best: PlatformPiece?
        var bestDy = Double.infinity
        for p in level.platforms {
            let dy = abs(pos.y - p.topY)
            // When right at top of climbable, accept slightly wider tolerance (16u) so exiting top is effortless
            let maxTol = abs(pos.y - c.climbTopY) <= 18.0 ? 16.0 : 12.0
            let overlaps = (probeX >= p.minX - 6.0 && probeX <= p.maxX + 6.0) || (pos.x >= p.minX - 6.0 && pos.x <= p.maxX + 6.0)
            if dy <= maxTol && overlaps && dy < bestDy {
                best = p
                bestDy = dy
            }
        }
        return best
    }

    private func findFloorCrossing(x: Double, prevY: Double, newY: Double) -> Double? {
        var bestTop: Double?
        let footHalf = 9.0
        for p in level.platforms {
            if prevY <= p.topY + 6.0 && newY >= p.topY - 0.5 && (x + footHalf) >= p.minX && (x - footHalf) <= p.maxX {
                if bestTop == nil || p.topY < bestTop! {
                    bestTop = p.topY
                }
            }
        }
        return bestTop
    }

    private func isStatueTooClose(at pos: Vec2, minDistX: Double = 46.0) -> Bool {
        for st in statues where st.alive {
            if abs(st.pos.x - pos.x) < minDistX && abs(st.pos.y - pos.y) < 56.0 {
                return true
            }
        }
        return false
    }

    private func safeInteriorX(on p: PlatformPiece, preferredX: Double) -> Double {
        let margin = min(14.0, (p.maxX - p.minX) * 0.42)
        return min(max(p.minX + margin, preferredX), p.maxX - margin)
    }

    private func recordSafePosIfValid() {
        guard trogg.onGround && !trogg.onLadder else { return }
        guard let p = level.supportingPlatform(x: trogg.pos.x, y: trogg.pos.y, tol: 4.0, footHalf: 4.0) else { return }
        let safeX = safeInteriorX(on: p, preferredX: trogg.pos.x)
        let candidate = Vec2(safeX, p.topY)
        guard !isStatueTooClose(at: candidate, minDistX: 46.0) else { return }
        lastSafePos = candidate
    }

    // MARK: - Yo-Yo Weapon

    private func updateYoYo(dt: Double, input: InputState) {
        if input.firePressed {
            fireBufferTimer = 0.12
        } else {
            fireBufferTimer = max(0, fireBufferTimer - dt)
        }

        let handOrigin = Vec2(trogg.pos.x + trogg.facing.rawValue * 24, trogg.pos.y - 40)

        if !yoYo.isActive {
            if (input.firePressed || fireBufferTimer > 0) && !trogg.onLadder {
                fireBufferTimer = 0
                yoYo = YoYoState(
                    phase: .extending,
                    origin: handOrigin,
                    tip: handOrigin,
                    direction: trogg.facing,
                    extensionDistance: 12
                )
                soundEvents.append(.yoYoThrow)
                hapticEvents.append(.launchYoYo)
            }
            return
        }

        yoYo.origin = Vec2(trogg.pos.x + yoYo.direction.rawValue * 24, trogg.pos.y - 40)

        switch yoYo.phase {
        case .inactive:
            break
        case .extending:
            yoYo.extensionDistance += WorldConfig.yoYoSpeed * dt
            if (!input.fireHeld && yoYo.extensionDistance >= WorldConfig.yoYoMinReach) ||
               yoYo.extensionDistance >= WorldConfig.yoYoMaxReach {
                yoYo.extensionDistance = min(yoYo.extensionDistance, WorldConfig.yoYoMaxReach)
                yoYo.phase = .retracting
            }
        case .retracting:
            yoYo.extensionDistance -= WorldConfig.yoYoSpeed * 1.25 * dt
            if yoYo.extensionDistance <= 10 {
                yoYo.phase = .inactive
                yoYo.extensionDistance = 0
                return
            }
        }

        yoYo.tip = Vec2(yoYo.origin.x + yoYo.direction.rawValue * yoYo.extensionDistance, yoYo.origin.y)

        // Hit giant statues (always work, even in Lights Out!)
        for i in statues.indices where statues[i].alive {
            let sc = Vec2(statues[i].pos.x, statues[i].pos.y - 44)
            if (sc - yoYo.tip).length <= 36 || pointToSegmentDist(sc, a: yoYo.origin, b: yoYo.tip) <= 28 {
                statues[i].alive = false
                let pts = statues[i].kind.points
                addScore(pts)
                soundEvents.append(.yoYoHit(points: pts))
                hapticEvents.append(.hitTarget)
                yoYo.phase = .retracting
                break
            }
        }

        // Hit balloons & daggers ONLY when lights are ON
        if !isLightsOut {
            for i in hazards.indices where hazards[i].alive {
                let hc = hazards[i].pos
                if (hc - yoYo.tip).length <= 26 || pointToSegmentDist(hc, a: yoYo.origin, b: yoYo.tip) <= 18 {
                    hazards[i].alive = false
                    let pts = hazards[i].kind.points
                    addScore(pts)
                    soundEvents.append(.yoYoHit(points: pts))
                    hapticEvents.append(.hitTarget)
                    yoYo.phase = .retracting
                    break
                }
            }
            hazards.removeAll { !$0.alive }
        }
    }

    private func pointToSegmentDist(_ p: Vec2, a: Vec2, b: Vec2) -> Double {
        let ab = b - a
        let len2 = ab.lengthSquared
        guard len2 > 1e-6 else { return (p - a).length }
        let t = max(0, min(1, ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / len2))
        let proj = Vec2(a.x + ab.x * t, a.y + ab.y * t)
        return (p - proj).length
    }

    // MARK: - Dynamic Hazards (Balloons & Daggers)

    private func updateHazards(dt: Double) {
        let speedScale = 1.0 + Double(stageNumber - 1) * 0.12

        balloonSpawnTimer -= dt * speedScale
        if balloonSpawnTimer <= 0 {
            balloonSpawnTimer = max(1.6, 3.4 - Double(stageNumber) * 0.18)
            if hazards.filter({ $0.kind == .balloon }).count < 2 + min(2, loopIndex) {
                spawnDynamicHazard(.balloon)
            }
        }

        daggerSpawnTimer -= dt * speedScale
        if daggerSpawnTimer <= 0 {
            daggerSpawnTimer = max(1.9, 4.0 - Double(stageNumber) * 0.16)
            if hazards.filter({ $0.kind == .dagger }).count < 2 + min(2, levelIndex + loopIndex) {
                spawnDynamicHazard(.dagger)
            }
        }

        let troggCenter = Vec2(trogg.pos.x, trogg.pos.y - 34)
        for i in hazards.indices {
            hazards[i].age += dt
            hazards[i].pos = hazards[i].pos + hazards[i].vel * dt

            if trogg.invulnerableTimer <= 0 {
                let d = (hazards[i].pos - troggCenter).length
                if d < 24 {
                    let kind = hazards[i].kind
                    triggerDeath(reason: kind == .balloon ? .balloon : .dagger)
                    return
                }
            }
        }

        hazards.removeAll { h in
            h.pos.y < -36 || h.pos.y > WorldConfig.worldHeight + 36 ||
            h.pos.x < -40 || h.pos.x > level.worldWidth + 40
        }
    }

    private func spawnDynamicHazard(_ kind: HazardKind) {
        let minX = max(32.0, cameraX + 40)
        let maxX = min(level.worldWidth - 32.0, cameraX + WorldConfig.viewportWidth - 40)
        var sx = minX + nextUnit() * max(40, maxX - minX)
        if abs(sx - trogg.pos.x) < 75 {
            sx = min(maxX, max(minX, trogg.pos.x + (sx < trogg.pos.x ? -110 : 110)))
        }
        nextHazardId += 1
        let speedMult = 1.0 + Double(stageNumber - 1) * 0.08
        switch kind {
        case .balloon:
            hazards.append(MovingHazard(
                id: nextHazardId,
                kind: .balloon,
                pos: Vec2(sx, WorldConfig.worldHeight + 16),
                vel: Vec2(0, -82 * speedMult)
            ))
        case .dagger:
            let dirX: Double = (sx > trogg.pos.x) ? -1 : 1
            hazards.append(MovingHazard(
                id: nextHazardId,
                kind: .dagger,
                pos: Vec2(sx, -16),
                vel: Vec2(dirX * 92 * speedMult, 118 * speedMult)
            ))
        }
    }

    // MARK: - Collisions, Pickups, Camera

    private func checkStatueCollisions() {
        guard trogg.invulnerableTimer <= 0 else { return }
        let tc = Vec2(trogg.pos.x, trogg.pos.y - 34)
        for st in statues where st.alive {
            let sc = Vec2(st.pos.x, st.pos.y - 44)
            if abs(tc.x - sc.x) < 26 && abs(tc.y - sc.y) < 42 {
                triggerDeath(reason: .statue(st.kind))
                return
            }
        }
    }

    private func checkPickups() {
        let tc = Vec2(trogg.pos.x, trogg.pos.y - 34)
        for i in pickups.indices where !pickups[i].collected {
            if (pickups[i].pos - tc).length < 34 {
                pickups[i].collected = true
                let kind = pickups[i].kind
                addScore(kind.points)
                hapticEvents.append(.pickup)
                switch kind {
                case .key:
                    keysCollected += 1
                    soundEvents.append(.keyPickup)
                    if keysCollected >= keysTotal {
                        let bonus = Int(ceil(lightTimer)) * 20
                        addScore(bonus)
                        soundEvents.append(.levelClear)
                        hapticEvents.append(.levelClear)
                        phase = .levelClear(timer: 2.2, timeBonus: bonus)
                        return
                    }
                case .lightBulb:
                    isLightsOut = false
                    lightTimer = min(maxLightTimer, lightTimer + WorldConfig.lightBulbBonusSeconds)
                    soundEvents.append(.bulbPickup)
                case .gem:
                    soundEvents.append(.gemPickup)
                }
            }
        }
    }

    private func updateCamera(dt: Double) {
        let target = min(max(0, trogg.pos.x - WorldConfig.viewportWidth * 0.5),
                         max(0, level.worldWidth - WorldConfig.viewportWidth))
        cameraX += (target - cameraX) * min(1, dt * 8.0)
    }

    private func triggerDeath(reason: DeathReason) {
        lives = max(0, lives - 1)
        yoYo.phase = .inactive
        trogg.vel = .zero
        trogg.motion = .dying
        soundEvents.append(.frakDeath)
        hapticEvents.append(.death)
        phase = .dying(timer: 1.85, reason: reason)
    }

    private func respawnTrogg() {
        var safePos = level.startPos
        if let plat = level.supportingPlatform(x: lastSafePos.x, y: lastSafePos.y, tol: 6.0, footHalf: 4.0) {
            let safeX = safeInteriorX(on: plat, preferredX: lastSafePos.x)
            let candidate = Vec2(safeX, plat.topY)
            if !isStatueTooClose(at: candidate, minDistX: 40.0) {
                safePos = candidate
            }
        }
        trogg = TroggState(pos: safePos)
        trogg.onGround = true
        trogg.onLadder = false
        activeClimbableIndex = nil
        trogg.vel = .zero
        trogg.fallStartY = safePos.y
        trogg.invulnerableTimer = 2.0
        lastSafePos = safePos
        mustReleaseUpBeforeClimb = false
        mustReleaseDownBeforeClimb = false
        fireBufferTimer = 0
        yoYo.phase = .inactive
        hazards.removeAll()
        cameraX = min(max(0, trogg.pos.x - WorldConfig.viewportWidth * 0.5),
                      max(0, level.worldWidth - WorldConfig.viewportWidth))
    }

    private func loadStage(_ stage: Int, resetPickups: Bool) {
        let idx = ((stage - 1) % 3 + 3) % 3
        let bp = LevelData.level(index: idx)
        level = bp
        trogg = TroggState(pos: bp.startPos)
        lastSafePos = bp.startPos
        mustReleaseUpBeforeClimb = false
        mustReleaseDownBeforeClimb = false
        activeClimbableIndex = nil
        fireBufferTimer = 0
        statues = bp.statues
        if resetPickups {
            pickups = bp.pickups
            keysCollected = 0
            keysTotal = max(1, bp.pickups.filter { $0.kind == .key }.count)
        }
        hazards.removeAll()
        yoYo.phase = .inactive
        maxLightTimer = max(60.0, 120.0 - Double(max(0, (stage - 1) / 3)) * 10.0)
        lightTimer = maxLightTimer
        isLightsOut = false
        balloonSpawnTimer = 2.6
        daggerSpawnTimer = 3.4
        cameraX = 0
    }

    private func addScore(_ pts: Int) {
        score += pts
        while score >= nextExtraLifeScore {
            if lives < WorldConfig.maxLives {
                lives += 1
                soundEvents.append(.extraLife)
            }
            nextExtraLifeScore += WorldConfig.extraLifeInterval
        }
    }

    private func nextUnit() -> Double {
        rngState = rngState &* 6364136223846793005 &+ 1442695040888963407
        return Double((rngState >> 11) & 0xFFFF) / 65536.0
    }

    // MARK: - Testing & Snapshot Hooks

    public func setTestState(pos: Vec2, facing: Facing = .right, onGround: Bool = true, onLadder: Bool = false) {
        trogg.pos = pos
        trogg.facing = facing
        trogg.onGround = onGround
        trogg.onLadder = onLadder
        activeClimbableIndex = onLadder ? climbableIndexed(nearX: pos.x, y: pos.y, minYPad: 12.0, maxYPad: 16.0, reachX: 24.0)?.index : nil
        mustReleaseUpBeforeClimb = false
        mustReleaseDownBeforeClimb = false
        fireBufferTimer = 0
        trogg.fallStartY = pos.y
        trogg.vel = .zero
        trogg.invulnerableTimer = 0
        lastSafePos = pos
        cameraX = min(max(0, pos.x - WorldConfig.viewportWidth * 0.5),
                      max(0, level.worldWidth - WorldConfig.viewportWidth))
    }

    public func spawnTestHazard(_ kind: HazardKind, pos: Vec2, vel: Vec2) {
        nextHazardId += 1
        hazards.append(MovingHazard(id: nextHazardId, kind: kind, pos: pos, vel: vel))
    }

    public func spawnTestStatue(_ kind: EnemyKind, pos: Vec2, facing: Facing = .left) {
        nextHazardId += 1
        statues.append(EnemyStatue(id: nextHazardId, kind: kind, pos: pos, facing: facing))
    }

    public func forceTimer(_ seconds: Double, lightsOut: Bool? = nil) {
        lightTimer = max(0, seconds)
        if let lo = lightsOut {
            isLightsOut = lo
        } else {
            isLightsOut = seconds <= 0
        }
    }

    public func triggerTestDeath(_ reason: DeathReason = .fatalFall) {
        triggerDeath(reason: reason)
    }

    public func jumpToStage(_ stage: Int, playingImmediately: Bool = true) {
        stageNumber = max(1, stage)
        loadStage(stageNumber, resetPickups: true)
        phase = playingImmediately ? .playing : .levelIntro(timer: 1.8)
    }

    public func forceAddScore(_ pts: Int) {
        addScore(pts)
    }

    public func setTestLives(_ count: Int) {
        lives = max(0, count)
    }

    public func forceHighScoreEntry(score fakeScore: Int) {
        score = fakeScore
        lives = 0
        phase = .highScoreEntry(HighScoreEntryState(score: fakeScore, stage: stageNumber))
    }
}
