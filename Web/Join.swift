import AppleShims
import FrakCore

/// What the page and the tests ask of this game (see BBCGameKit/Web/Sources/Game/WebMain.swift).
extension WebGame {
    /// True while initials are being typed, when the number keys are letters of a name and not function keys.
    var isTyping: Bool { if case .highScoreEntry = scene.engine.phase { return true }; return false }

    /// This game's name for it.
    func toggleFullScreen() { toggleFullscreen() }

    func testState(_ which: Int32) -> Double {
        let e = scene.engine
        switch which {
        case 0: return Double(e.score)
        case 1: return Double(e.lives)
        case 2: return Double(e.stageNumber)
        case 3: return Double(e.statues.count + e.hazards.count)
        case 4:
            switch e.phase {
            case .title: return 0
            case .highScoreEntry: return 2
            case .gameOver: return 3
            default: return 1
            }
        case 6: return e.isPaused ? 1 : 0
        default: return e.trogg.pos.x
        }
    }

    /// 0 adds points, 1 loses the last Trogg, 2 puts a monster on each side of him, 3 goes to that stage, 4 sends a balloon and a dagger,
    /// 5 puts the light out, 6 stands him at the left of the longest ledge,
    /// 7 puts the light back on, 8 has him fall.
    func testSet(_ which: Int32, _ value: Int) {
        let e = scene.engine, at = e.trogg.pos
        switch which {
        case 0: e.forceAddScore(value)
        case 1: e.setTestLives(1); e.triggerTestDeath(.fatalFall)
        case 2: for dx in [-70.0, 70] { e.spawnTestStatue(.scrubbly, pos: Vec2(at.x + dx, at.y)) }
        case 3: e.jumpToStage(max(1, value), playingImmediately: true)
        case 4:
            e.spawnTestHazard(.balloon, pos: Vec2(at.x + 150, at.y), vel: Vec2(0, -82))
            e.spawnTestHazard(.dagger, pos: Vec2(at.x - 150, 60), vel: Vec2(92, 118))
        case 5: e.forceTimer(0, lightsOut: true)
        case 7: e.forceTimer(60, lightsOut: false)
        case 8: e.triggerTestDeath(.fatalFall)
        default:
            guard let ledge = e.level.platforms.max(by: { $0.maxX - $0.minX < $1.maxX - $1.minX }) else { return }
            e.jumpToStage(e.stageNumber, playingImmediately: true)
            e.setTestState(pos: Vec2(ledge.minX + 24, ledge.topY))
        }
    }
}

extension FrameData {
    var playField: SIMD4<Float> { composite.arenaUV }
    var twist: SIMD4<Float> { composite.twist }
}

extension InputManager {
    func keyDown(_ code: UInt16, characters: String?) { keyDown(code, characters: characters, isPlaying: true) }
    /// The mouse never plays this game.
    func mouseButton(_ which: Int, down: Bool) {}
}
