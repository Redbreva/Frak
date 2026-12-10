import XCTest
@testable import FrakCore

final class FrakEngineTests: XCTestCase {

    func testExact1984LevelsHaveExpectedCountsAndGroundedEntities() {
        let expectedKinds: [EnemyKind] = [.scrubbly, .poglet, .hooter]
        let expectedKeys = [3, 4, 4]
        let expectedStatues = [7, 8, 10]

        for levelIdx in 0..<3 {
            let bp = LevelData.level(index: levelIdx)
            let keys = bp.pickups.filter { $0.kind == .key }
            let bulbs = bp.pickups.filter { $0.kind == .lightBulb }
            XCTAssertEqual(keys.count, expectedKeys[levelIdx], "Level \(levelIdx + 1) key count")
            XCTAssertGreaterThanOrEqual(bulbs.count, 1, "Level \(levelIdx + 1) must have at least one bulb")
            XCTAssertEqual(bp.statues.count, expectedStatues[levelIdx], "Level \(levelIdx + 1) statue count")
            XCTAssertTrue(bp.statues.allSatisfy { $0.kind == expectedKinds[levelIdx] })

            XCTAssertNotNil(
                bp.supportingPlatform(x: bp.startPos.x, y: bp.startPos.y, tol: 4.0),
                "Start position in level \(levelIdx + 1) must stand solidly on a platform"
            )

            for s in bp.statues {
                let onPlat = bp.supportingPlatform(x: s.pos.x, y: s.pos.y, tol: 8.0, footHalf: 18.0) != nil
                let onClimb = bp.climbables.contains { c in
                    abs(c.centerX - s.pos.x) <= 20.0 && s.pos.y >= c.climbTopY && s.pos.y <= c.bottomY + 68.0
                }
                XCTAssertTrue(
                    onPlat || onClimb,
                    "Statue \(s.kind) at (\(s.pos.x), \(s.pos.y)) in level \(levelIdx + 1) must rest on a platform or cling to a climbable"
                )
            }
        }
    }

    func testTroggStartPositionIsGroundedAndSurvivesIdleOnAllLevels() {
        let store = HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-start.json"))
        let startEngine = FrakEngine(highScoreStore: store)
        startEngine.startNewGame()
        for _ in 0..<300 {
            startEngine.update(dt: 1.0 / 60.0, input: InputState())
        }
        XCTAssertEqual(startEngine.phase, .playing)
        XCTAssertEqual(startEngine.lives, 3)
        XCTAssertTrue(startEngine.trogg.onGround)
        XCTAssertLessThan(abs(startEngine.trogg.pos.y - startEngine.level.startPos.y), 1.0)

        for stage in 1...3 {
            let engine = FrakEngine(highScoreStore: store)
            engine.jumpToStage(stage, playingImmediately: true)
            for _ in 0..<180 {
                engine.update(dt: 1.0 / 60.0, input: InputState())
            }
            XCTAssertEqual(engine.phase, .playing)
            XCTAssertEqual(engine.lives, 3)
            XCTAssertTrue(engine.trogg.onGround)
            XCTAssertLessThan(abs(engine.trogg.pos.y - engine.level.startPos.y), 1.0)
        }
    }

    func testWalkJumpAndSmoothAutoTopOutClimbAndSidewaysStep() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t1.json")))
        engine.jumpToStage(1, playingImmediately: true)

        // Start on Level 1 start platform [64..96], bottom ladder [centerX=84, climbTopY=262, bottomY=402]
        let startX = engine.trogg.pos.x
        for _ in 0..<4 {
            engine.update(dt: 1.0 / 60.0, input: InputState(right: true))
        }
        XCTAssertGreaterThan(engine.trogg.pos.x, startX + 5)
        XCTAssertEqual(engine.trogg.facing, .right)

        // Grab ladder near x=84, y=402 and hold Up continuously until Trogg auto-tops-out onto y=262!
        engine.setTestState(pos: Vec2(84.0, 416.0))
        for _ in 0..<120 {
            engine.update(dt: 1.0 / 60.0, input: InputState(up: true))
            if !engine.trogg.onLadder && engine.trogg.onGround && engine.trogg.pos.y < 300 {
                break
            }
        }
        XCTAssertFalse(engine.trogg.onLadder, "Holding Up to top of ladder should step Trogg smoothly off ladder")
        XCTAssertTrue(engine.trogg.onGround, "Trogg should stand grounded on upper deck after topping out")
        XCTAssertEqual(engine.trogg.pos.y, 262.0, accuracy: 0.5)

        // Continue holding Up for 60 more frames (1.0s): Trogg MUST remain grounded at y=262 and NOT grab the upper ladder!
        for _ in 0..<60 {
            engine.update(dt: 1.0 / 60.0, input: InputState(up: true))
        }
        XCTAssertFalse(engine.trogg.onLadder, "Continuing to hold Up after topping out must not overshoot onto upper ladder")
        XCTAssertTrue(engine.trogg.onGround)
        XCTAssertEqual(engine.trogg.pos.y, 262.0, accuracy: 0.5)

        // Immediately walk sideways rightward with zero extra Up taps!
        let toppedX = engine.trogg.pos.x
        for _ in 0..<15 {
            engine.update(dt: 1.0 / 60.0, input: InputState(right: true))
        }
        XCTAssertTrue(engine.trogg.onGround)
        XCTAssertGreaterThan(engine.trogg.pos.x, toppedX + 25.0)

        // Jumping up from x=1348, y=418 while holding Up catches the genuinely high dangling ladder (gap=74u)
        engine.setTestState(pos: Vec2(1348.0, 418.0))
        engine.update(dt: 1.0 / 60.0, input: InputState(up: true, jumpPressed: true, jumpHeld: true))
        for _ in 0..<30 {
            engine.update(dt: 1.0 / 60.0, input: InputState(up: true, jumpHeld: true))
            if engine.trogg.onLadder { break }
        }
        XCTAssertTrue(engine.trogg.onLadder, "Jumping up into genuinely high dangling ladder while holding Up should grab it")
        XCTAssertLessThanOrEqual(engine.trogg.pos.y, 346.0)

        // Jump test on wide deck [72..232, topY=262]
        engine.setTestState(pos: Vec2(140.0, 262.0))
        engine.update(dt: 1.0 / 60.0, input: InputState(jumpPressed: true, jumpHeld: true))
        XCTAssertFalse(engine.trogg.onGround)
        XCTAssertLessThan(engine.trogg.vel.y, 0)
    }

    func testLevel1UpperLadderClimbsWithUpAndDescendsCleanlyWithoutGlitch() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-upper.json")))
        engine.jumpToStage(1, playingImmediately: true)

        // Upper ladder at cx=84 has bottomY=220 and platform [72..232, topY=262] below (gap=42u).
        // Pressing Up alone (no jump) must grab the upper ladder without teleporting and climb smoothly to topY=136.
        engine.setTestState(pos: Vec2(84.0, 262.0))
        engine.update(dt: 1.0 / 60.0, input: InputState(up: true))
        XCTAssertTrue(engine.trogg.onLadder, "Simple Up should grab Level 1 upper ladder without needing a jump")
        XCTAssertEqual(engine.trogg.pos.y, 262.0, accuracy: 0.5, "Grabbing upper ladder should not teleport Trogg upward")
        engine.update(dt: 1.0 / 60.0, input: InputState(up: true))
        XCTAssertEqual(engine.trogg.pos.y, 262.0 - WorldConfig.climbSpeed / 60.0, accuracy: 0.5, "Next frame should climb smoothly upward")

        for _ in 0..<120 {
            engine.update(dt: 1.0 / 60.0, input: InputState(up: true))
            if !engine.trogg.onLadder && engine.trogg.onGround && engine.trogg.pos.y < 150 {
                break
            }
        }
        XCTAssertFalse(engine.trogg.onLadder)
        XCTAssertTrue(engine.trogg.onGround)
        XCTAssertEqual(engine.trogg.pos.y, 136.0, accuracy: 0.5)

        // Release Up briefly, then hold Down continuously to climb down the upper ladder to y=262.
        engine.update(dt: 1.0 / 60.0, input: InputState())
        var landedCount = 0
        for _ in 0..<180 {
            engine.update(dt: 1.0 / 60.0, input: InputState(down: true))
            if !engine.trogg.onLadder && engine.trogg.onGround && abs(engine.trogg.pos.y - 262.0) < 0.5 {
                landedCount += 1
            }
        }
        XCTAssertGreaterThanOrEqual(landedCount, 30, "Climbing down upper ladder while holding Down must land smoothly on y=262 and stay grounded")
        XCTAssertFalse(engine.trogg.onLadder, "Holding Down after reaching bottom must not immediately fall/re-grab lower ladder")
        XCTAssertTrue(engine.trogg.onGround)
        XCTAssertEqual(engine.trogg.pos.y, 262.0, accuracy: 0.5)
    }

    func testDanglingLadderDescentDropsCleanlyWithoutRegrabGlitch() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-dangle.json")))
        engine.jumpToStage(1, playingImmediately: true)

        // Level 1 cx=1348 upper-mid ladder: top=260, bottom=344, floor=418 (gap=74u > 62u maxReachGap -> dangling)
        engine.setTestState(pos: Vec2(1348.0, 260.0))
        var detachedAtLeastOnce = false
        var regrabbedInMidAir = false
        for _ in 0..<150 {
            engine.update(dt: 1.0 / 60.0, input: InputState(down: true))
            if !engine.trogg.onLadder && !engine.trogg.onGround {
                detachedAtLeastOnce = true
            } else if detachedAtLeastOnce && engine.trogg.onLadder {
                regrabbedInMidAir = true
            }
            if engine.trogg.onGround && abs(engine.trogg.pos.y - 418.0) < 0.5 {
                break
            }
        }
        XCTAssertTrue(detachedAtLeastOnce, "Climbing down dangling ladder should detach at bottomY")
        XCTAssertFalse(regrabbedInMidAir, "Holding Down after dropping off dangling ladder must never oscillate/re-grab in mid-air")
        XCTAssertTrue(engine.trogg.onGround)
        XCTAssertEqual(engine.trogg.pos.y, 418.0, accuracy: 0.5)
    }

    func testLevel3StartChainClimbsWithSimpleUp() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-l3chain.json")))
        engine.jumpToStage(3, playingImmediately: true)

        // Level 3 start platform topY=396, chain at cx=56 bottomY=340 (gap=56u <= 62u)
        engine.setTestState(pos: Vec2(56.0, 396.0))
        engine.update(dt: 1.0 / 60.0, input: InputState(up: true))
        XCTAssertTrue(engine.trogg.onLadder, "Simple Up should climb Level 3 start chain cleanly")
    }

    func testRespawnAfterWalkingOffLedgeLandsSafelyAndDoesNotReFall() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-respawn.json")))
        engine.jumpToStage(1, playingImmediately: true)
        // Walk from middle of a platform [72..232, topY=262] off the right cliff into fatal abyss
        engine.setTestState(pos: Vec2(215.0, 262.0), facing: .right)
        for _ in 0..<180 {
            let inp = engine.trogg.onGround ? InputState(right: true) : InputState()
            engine.update(dt: 1.0 / 60.0, input: inp)
            if case .dying = engine.phase { break }
        }
        guard case .dying = engine.phase else {
            return XCTFail("Walking off edge into abyss should trigger death")
        }

        // Wait out death timer (~1.9s) and then hold ZERO input for 2 more seconds on respawn
        for _ in 0..<125 {
            engine.update(dt: 1.0 / 60.0, input: InputState())
        }
        XCTAssertEqual(engine.phase, .playing)
        XCTAssertEqual(engine.lives, 2)
        for _ in 0..<120 {
            engine.update(dt: 1.0 / 60.0, input: InputState())
        }
        XCTAssertEqual(engine.phase, .playing, "Respawned Trogg must not fall immediately")
        XCTAssertEqual(engine.lives, 2, "Respawned Trogg must not lose another life")
        XCTAssertTrue(engine.trogg.onGround)
        XCTAssertNotNil(engine.level.supportingPlatform(x: engine.trogg.pos.x, y: engine.trogg.pos.y, tol: 2.0, footHalf: 4.0))
    }

    func testSteppingOffLedgeTriggersDiagonalSlideFall() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t2.json")))
        engine.jumpToStage(1, playingImmediately: true)
        // Right edge of start platform [64..96, topY=416]
        engine.setTestState(pos: Vec2(96.0, 416.0), facing: .right)
        for _ in 0..<6 {
            engine.update(dt: 1.0 / 60.0, input: InputState(right: true))
        }
        XCTAssertFalse(engine.trogg.onGround)
        XCTAssertGreaterThan(engine.trogg.vel.x, 90)
        XCTAssertGreaterThan(engine.trogg.vel.y, 0)
    }

    func testSafeVsFatalFallHeight() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t3.json")))
        engine.jumpToStage(1, playingImmediately: true)

        // Safe fall: 130u (< maxSafeFall 175u) onto unobstructed platform [952..1016, topY=416] at x=964
        engine.setTestState(pos: Vec2(964.0, 416.0 - 130.0), facing: .right, onGround: false)
        for _ in 0..<60 {
            engine.update(dt: 1.0 / 60.0, input: InputState())
        }
        XCTAssertEqual(engine.phase, .playing)
        XCTAssertEqual(engine.lives, 3)

        // Fatal fall: 240u (> maxSafeFall 175u) onto [952..1016, topY=416] at x=964
        engine.setTestState(pos: Vec2(964.0, 416.0 - 240.0), facing: .right, onGround: false)
        for _ in 0..<90 {
            engine.update(dt: 1.0 / 60.0, input: InputState())
            if case .dying = engine.phase { break }
        }
        if case let .dying(_, reason) = engine.phase {
            XCTAssertEqual(reason, .fatalFall)
            XCTAssertEqual(engine.lives, 2)
            XCTAssertTrue(engine.drainSoundEvents().contains(.frakDeath))
        } else {
            XCTFail("Expected fatal fall death state with FRAK! speech bubble")
        }
    }

    func testYoYoHoldToExtendAndDestroysStatue() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t4.json")))
        engine.jumpToStage(1, playingImmediately: true)
        engine.setTestState(pos: Vec2(100.0, 262.0), facing: .right)
        engine.spawnTestStatue(.scrubbly, pos: Vec2(210.0, 262.0))

        engine.update(dt: 1.0 / 60.0, input: InputState(firePressed: true, fireHeld: true))
        XCTAssertTrue(engine.yoYo.isActive)

        for _ in 0..<30 {
            engine.update(dt: 1.0 / 60.0, input: InputState(fireHeld: true))
        }
        XCTAssertGreaterThanOrEqual(engine.score, 150)
        XCTAssertFalse(engine.statues.last?.alive ?? true)
    }

    func testLightsOutDisablesHazardSwattingAndLightBulbRestoresLight() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t5.json")))
        engine.jumpToStage(1, playingImmediately: true)
        engine.setTestState(pos: Vec2(100.0, 262.0), facing: .right)

        engine.forceTimer(0, lightsOut: true)
        XCTAssertTrue(engine.isLightsOut)

        engine.spawnTestHazard(.balloon, pos: Vec2(180.0, 224.0), vel: .zero)
        engine.update(dt: 1.0 / 60.0, input: InputState(firePressed: true, fireHeld: true))
        for _ in 0..<25 {
            engine.update(dt: 1.0 / 60.0, input: InputState(fireHeld: true))
        }
        XCTAssertEqual(engine.hazards.count, 1)

        engine.forceTimer(0.1, lightsOut: false)
        engine.update(dt: 0.2)
        XCTAssertTrue(engine.isLightsOut)
        XCTAssertTrue(engine.drainSoundEvents().contains(.lightsOut))

        // Level 1 bulb at (500.0, 121.0) on [320..512, topY=136]
        engine.setTestState(pos: Vec2(500.0, 136.0))
        engine.update(dt: 1.0 / 60.0, input: InputState())
        XCTAssertFalse(engine.isLightsOut)
        XCTAssertGreaterThan(engine.lightTimer, 20)
        XCTAssertTrue(engine.drainSoundEvents().contains(.bulbPickup))

        engine.setTestState(pos: Vec2(100.0, 262.0), facing: .right)
        engine.update(dt: 1.0 / 60.0, input: InputState(firePressed: true, fireHeld: true))
        for _ in 0..<25 {
            engine.update(dt: 1.0 / 60.0, input: InputState(fireHeld: true))
        }
        XCTAssertTrue(engine.hazards.isEmpty)
    }

    func testAllKeysCompletesLevelAndLoopsAfterStageThreeWithTwists() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t6.json")))
        engine.jumpToStage(1, playingImmediately: true)
        XCTAssertEqual(engine.loopTwist, .normal)

        let keys = engine.pickups.filter { $0.kind == .key }
        XCTAssertEqual(keys.count, 3)
        for k in keys {
            engine.setTestState(pos: Vec2(k.pos.x, k.pos.y + 18))
            engine.update(dt: 1.0 / 60.0, input: InputState())
        }
        guard case .levelClear = engine.phase else {
            return XCTFail("Collecting final key should trigger levelClear")
        }

        for _ in 0..<150 { engine.update(dt: 1.0 / 60.0) }
        XCTAssertEqual(engine.stageNumber, 2)
        XCTAssertEqual(engine.level.theme, .jungleCanopy)

        engine.jumpToStage(4)
        XCTAssertEqual(engine.levelIndex, 0)
        XCTAssertEqual(engine.loopTwist, .upsideDown)

        engine.jumpToStage(7)
        XCTAssertEqual(engine.levelIndex, 0)
        XCTAssertEqual(engine.loopTwist, .monochrome)

        engine.jumpToStage(10)
        XCTAssertEqual(engine.levelIndex, 0)
        XCTAssertEqual(engine.loopTwist, .flashing)
    }

    func testBalloonOrDaggerContactKillsTrogg() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t7.json")))
        engine.jumpToStage(1, playingImmediately: true)
        engine.setTestState(pos: Vec2(82.0, 416.0))
        engine.spawnTestHazard(.dagger, pos: Vec2(82.0, 382.0), vel: .zero)
        engine.update(dt: 1.0 / 60.0, input: InputState())
        if case let .dying(_, reason) = engine.phase {
            XCTAssertEqual(reason, .dagger)
        } else {
            XCTFail("Expected dagger contact death")
        }
    }

    func testExtraLifeHighScorePersistenceAndSecretPhrase() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("frak-hs-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = HighScoreStore(fileURL: url)
        let engine = FrakEngine(highScoreStore: store)
        engine.startNewGame()
        engine.forceAddScore(WorldConfig.extraLifeInterval)
        XCTAssertEqual(engine.lives, 4)

        engine.forceHighScoreEntry(score: 21_500)
        engine.highScoreTypeChar("Z")
        engine.highScoreTypeChar("A")
        engine.highScoreTypeChar("P")
        engine.highScoreCommit()

        let reloaded = HighScoreStore(fileURL: url)
        XCTAssertEqual(reloaded.entries.first?.initials, "ZAP")
        XCTAssertEqual(reloaded.entries.first?.score, 21_500)

        let phraseA = HighScorePhrase.encode(score: 21_500)
        let phraseB = HighScorePhrase.encode(score: 21_500)
        let phraseC = HighScorePhrase.encode(score: 21_600)
        XCTAssertEqual(phraseA, phraseB)
        XCTAssertEqual(phraseA.split(separator: " ").count, 6)
        XCTAssertNotEqual(phraseA, phraseC)
    }

    func testGameOverWhenLivesDepletedAndResetsCleanly() {
        let store = HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t9.json"))
        let engine = FrakEngine(highScoreStore: store)
        engine.jumpToStage(1, playingImmediately: true)
        engine.setTestLives(1)
        engine.triggerTestDeath(.statue(.scrubbly))
        XCTAssertEqual(engine.lives, 0)

        for _ in 0..<130 {
            engine.update(dt: 1.0 / 60.0)
        }
        XCTAssertEqual(engine.phase, .gameOver)

        engine.startNewGame()
        XCTAssertEqual(engine.lives, 3)
        XCTAssertEqual(engine.score, 0)
        XCTAssertEqual(engine.stageNumber, 1)
    }

    func testQuickTapFireExtendsYoYoToMinimumReach() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-tap.json")))
        engine.jumpToStage(1, playingImmediately: true)
        engine.setTestState(pos: Vec2(100.0, 262.0), facing: .right)

        // Single tap: firePressed on frame 1, then released (fireHeld = false)
        engine.update(dt: 1.0 / 60.0, input: InputState(firePressed: true, fireHeld: false))
        XCTAssertTrue(engine.yoYo.isActive)

        var maxDist = engine.yoYo.extensionDistance
        for _ in 0..<20 {
            engine.update(dt: 1.0 / 60.0, input: InputState())
            maxDist = max(maxDist, engine.yoYo.extensionDistance)
            if !engine.yoYo.isActive { break }
        }
        XCTAssertGreaterThanOrEqual(maxDist, WorldConfig.yoYoMinReach, "Quick Square/fire tap must reach yoYoMinReach before retracting")
    }

    func testFireInputBufferTriggersImmediatelyWhenRetractFinishes() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-buf.json")))
        engine.jumpToStage(1, playingImmediately: true)
        engine.setTestState(pos: Vec2(100.0, 262.0), facing: .right)

        // Launch first quick yo-yo
        engine.update(dt: 1.0 / 60.0, input: InputState(firePressed: true, fireHeld: false))
        // Step until retracting and almost finished (~3 frames left)
        for _ in 0..<18 {
            engine.update(dt: 1.0 / 60.0, input: InputState())
            if engine.yoYo.phase == .retracting && engine.yoYo.extensionDistance <= 35.0 { break }
        }
        XCTAssertEqual(engine.yoYo.phase, .retracting)

        // Press fire slightly early while yo-yo finishes retracting
        engine.update(dt: 1.0 / 60.0, input: InputState(firePressed: true, fireHeld: false))
        var relaunched = false
        for _ in 0..<8 {
            engine.update(dt: 1.0 / 60.0, input: InputState())
            if engine.yoYo.phase == .extending {
                relaunched = true
                break
            }
        }
        XCTAssertTrue(relaunched, "Buffered fire press right before retraction finishes should launch the next yo-yo immediately")
    }

    func testHorizontalMovementStopsImmediatelyOnReleaseAndSupportsAnalogPrecision() {
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-move.json")))
        engine.jumpToStage(1, playingImmediately: true)
        // Wide deck [72..232, topY=262]
        engine.setTestState(pos: Vec2(120.0, 262.0), facing: .right)

        // Walk right for several frames, then release movement input completely
        for _ in 0..<6 {
            engine.update(dt: 1.0 / 60.0, input: InputState(right: true))
        }
        let stoppedX = engine.trogg.pos.x
        for _ in 0..<10 {
            engine.update(dt: 1.0 / 60.0, input: InputState())
        }
        XCTAssertEqual(engine.trogg.pos.x, stoppedX, accuracy: 0.0001, "Releasing horizontal movement must stop Trogg with zero drift")
        XCTAssertEqual(engine.trogg.vel.x, 0.0, accuracy: 0.0001)

        // Analog gentle tilt (moveX: 0.4) moves at 40% of walkSpeed
        let dt = 1.0 / 60.0
        engine.update(dt: dt, input: InputState(right: true, moveX: 0.4))
        let expectedDelta = WorldConfig.walkSpeed * 0.4 * dt
        XCTAssertEqual(engine.trogg.pos.x - stoppedX, expectedDelta, accuracy: 0.01)
    }

    func testAbandonGoesToInitialsOnlyWhenTheScoreMakesTheTable() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("frak-t-abandon-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let engine = FrakEngine(highScoreStore: HighScoreStore(fileURL: url))
        XCTAssertFalse(engine.abandonToHighScoreEntry(), "Nothing to abandon on the title page")

        engine.startNewGame()
        engine.jumpToStage(1, playingImmediately: true)
        XCTAssertFalse(engine.abandonToHighScoreEntry(), "A score of nothing never makes the table")

        engine.forceAddScore(1_250)
        XCTAssertFalse(engine.abandonToHighScoreEntry(), "1,250 is under the table's lowest seeded score")
        engine.startNewGame()
        engine.jumpToStage(1, playingImmediately: true)
        engine.forceAddScore(21_250)
        engine.togglePause()
        XCTAssertTrue(engine.abandonToHighScoreEntry())
        XCTAssertFalse(engine.isPaused)
        guard case let .highScoreEntry(state) = engine.phase else { return XCTFail("Expected the initials") }
        XCTAssertEqual(state.score, 21_250)
        XCTAssertEqual(state.stage, 1)
        XCTAssertFalse(engine.abandonToHighScoreEntry(), "Already at the initials")
    }
}
