import Foundation

public struct Vec2: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double = 0, _ y: Double = 0) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public static func + (lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(lhs.x + rhs.x, lhs.y + rhs.y) }
    public static func - (lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(lhs.x - rhs.x, lhs.y - rhs.y) }
    public static func * (lhs: Vec2, rhs: Double) -> Vec2 { Vec2(lhs.x * rhs, lhs.y * rhs) }
    public static func / (lhs: Vec2, rhs: Double) -> Vec2 { Vec2(lhs.x / rhs, lhs.y / rhs) }

    public var length: Double { hypot(x, y) }
    public var lengthSquared: Double { x * x + y * y }
}

public enum WorldConfig {
    public static let bbcScale: Double = 2.0
    public static let tileSize: Double = 32.0
    public static let cols: Int = 48
    public static let rows: Int = 14
    public static let worldWidth: Double = 1440.0
    public static let worldHeight: Double = 512.0                   // 256 BBC px * 2
    public static let viewportWidth: Double = 640.0                 // 320 BBC px * 2
    public static let viewportHeight: Double = 512.0

    public static let walkSpeed: Double = 158.0
    public static let jumpMoveSpeedX: Double = 185.0
    public static let climbSpeed: Double = 150.0
    public static let slideFallSpeedX: Double = 120.0
    public static let jumpVelocityY: Double = -360.0
    public static let gravity: Double = 880.0
    public static let maxFallSpeed: Double = 520.0
    public static let maxSafeFall: Double = 175.0

    public static let troggHalfWidth: Double = 12.0
    public static let troggHeight: Double = 68.0

    public static let yoYoSpeed: Double = 620.0
    public static let yoYoMinReach: Double = 78.0
    public static let yoYoMaxReach: Double = 260.0
    public static let lightBulbBonusSeconds: Double = 32.0
    public static let extraLifeInterval: Int = 10_000
    public static let maxLives: Int = 5
}

public struct PlatformPiece: Equatable, Sendable {
    public let minX: Double
    public let maxX: Double
    public let topY: Double
    public let bottomY: Double
    public let spriteId: Int
    public let unitCount: Int

    public init(minX: Double, maxX: Double, topY: Double, bottomY: Double, spriteId: Int, unitCount: Int) {
        self.minX = minX
        self.maxX = maxX
        self.topY = topY
        self.bottomY = bottomY
        self.spriteId = spriteId
        self.unitCount = unitCount
    }

    public var width: Double { maxX - minX }
    public var height: Double { bottomY - topY }
    public var centerX: Double { 0.5 * (minX + maxX) }
    public var centerY: Double { 0.5 * (topY + bottomY) }
}

public struct ClimbablePiece: Equatable, Sendable {
    public let centerX: Double
    public let halfWidth: Double
    public let visualTopY: Double
    public let climbTopY: Double
    public let bottomY: Double
    public let spriteId: Int
    public let unitCount: Int

    public init(centerX: Double, halfWidth: Double, visualTopY: Double, climbTopY: Double, bottomY: Double, spriteId: Int, unitCount: Int) {
        self.centerX = centerX
        self.halfWidth = halfWidth
        self.visualTopY = visualTopY
        self.climbTopY = climbTopY
        self.bottomY = bottomY
        self.spriteId = spriteId
        self.unitCount = unitCount
    }
}

public struct LevelBlueprint: Sendable {
    public let index: Int
    public let theme: LevelTheme
    public let worldWidth: Double
    public let platforms: [PlatformPiece]
    public let climbables: [ClimbablePiece]
    public let startPos: Vec2
    public let statues: [EnemyStatue]
    public let pickups: [PickupItem]

    public init(
        index: Int,
        theme: LevelTheme,
        worldWidth: Double,
        platforms: [PlatformPiece],
        climbables: [ClimbablePiece],
        startPos: Vec2,
        statues: [EnemyStatue],
        pickups: [PickupItem]
    ) {
        self.index = index
        self.theme = theme
        self.worldWidth = worldWidth
        self.platforms = platforms
        self.climbables = climbables
        self.startPos = startPos
        self.statues = statues
        self.pickups = pickups
    }

    public func effectiveBottomY(for climbable: ClimbablePiece, maxReachGap: Double = 62.0) -> Double {
        var bestTop: Double?
        for p in platforms {
            if (climbable.centerX + 12.0) >= p.minX && (climbable.centerX - 12.0) <= p.maxX &&
               p.topY >= climbable.bottomY - 6.0 && p.topY <= climbable.bottomY + maxReachGap {
                if bestTop == nil || p.topY < bestTop! {
                    bestTop = p.topY
                }
            }
        }
        return bestTop ?? climbable.bottomY
    }

    public func supportingPlatform(x: Double, y: Double, tol: Double = 6.0, footHalf: Double = 9.0) -> PlatformPiece? {
        var best: PlatformPiece?
        var bestDy = Double.infinity
        for p in platforms {
            let dy = abs(y - p.topY)
            if dy <= tol && (x + footHalf) >= p.minX && (x - footHalf) <= p.maxX && dy < bestDy {
                best = p
                bestDy = dy
            }
        }
        return best
    }

    public func climbable(nearX x: Double, y: Double, minYPad: Double = 10.0, maxYPad: Double = 14.0, reachX: Double = 20.0) -> ClimbablePiece? {
        var best: ClimbablePiece?
        var bestDx = Double.infinity
        for c in climbables {
            let dx = abs(x - c.centerX)
            let effBottom = effectiveBottomY(for: c)
            if dx <= reachX && y >= (c.climbTopY - minYPad) && y <= (effBottom + maxYPad) && dx < bestDx {
                best = c
                bestDx = dx
            }
        }
        return best
    }
}

public enum LevelTheme: Int, CaseIterable, Equatable, Sendable {
    case prehistoricSkies = 0  // Level 1: Electric cyan sky, magenta turf, golden rock & Scrubblies
    case jungleCanopy = 1      // Level 2: Tropical emerald sky, mossy logs, ropes & Poglets
    case citySkyline = 2       // Level 3: Twilight city sky, steel/stone cornices, chains & Hooters

    public var title: String {
        switch self {
        case .prehistoricSkies: return "PREHISTORIC"
        case .jungleCanopy:     return "JUNGLE"
        case .citySkyline:      return "CITY"
        }
    }

    public var climbNoun: String {
        switch self {
        case .prehistoricSkies: return "LADDERS"
        case .jungleCanopy:     return "ROPES"
        case .citySkyline:      return "CHAINS"
        }
    }
}

public enum LoopTwist: Equatable, Sendable {
    case normal
    case upsideDown
    case monochrome
    case flashing
    case upsideDownFlashing

    public static func forLoop(_ loopIndex: Int) -> LoopTwist {
        switch max(0, loopIndex) {
        case 0: return .normal
        case 1: return .upsideDown
        case 2: return .monochrome
        case 3: return .flashing
        default: return .upsideDownFlashing
        }
    }

    public var label: String {
        switch self {
        case .normal:             return "STANDARD"
        case .upsideDown:         return "UPSIDE DOWN"
        case .monochrome:         return "MONOCHROME"
        case .flashing:           return "STROBE FLASH"
        case .upsideDownFlashing: return "INVERTED STROBE"
        }
    }

    public var isUpsideDown: Bool { self == .upsideDown || self == .upsideDownFlashing }
    public var isMonochrome: Bool { self == .monochrome }
    public var isFlashing: Bool { self == .flashing || self == .upsideDownFlashing }
}

public enum Facing: Double, Equatable, Sendable {
    case left = -1.0
    case right = 1.0
}

public enum EnemyKind: Int, CaseIterable, Equatable, Sendable {
    case scrubbly = 0   // Level 1: Giant magenta furry beast with fangs
    case poglet = 1     // Level 2: Giant pig-like creature
    case hooter = 2     // Level 3: Giant big-nosed creature

    public var name: String {
        switch self {
        case .scrubbly: return "Scrubbly"
        case .poglet:   return "Poglet"
        case .hooter:   return "Hooter"
        }
    }

    public var points: Int {
        switch self {
        case .scrubbly: return 150
        case .poglet:   return 200
        case .hooter:   return 250
        }
    }
}

public struct EnemyStatue: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: EnemyKind
    public var pos: Vec2
    public var facing: Facing
    public var alive: Bool = true

    public init(id: Int, kind: EnemyKind, pos: Vec2, facing: Facing = .left, alive: Bool = true) {
        self.id = id; self.kind = kind; self.pos = pos; self.facing = facing; self.alive = alive
    }
}

public enum HazardKind: Equatable, Sendable {
    case balloon
    case dagger

    public var points: Int {
        switch self {
        case .balloon: return 100
        case .dagger:  return 125
        }
    }
}

public struct MovingHazard: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: HazardKind
    public var pos: Vec2
    public var vel: Vec2
    public var age: Double = 0
    public var alive: Bool = true

    public init(id: Int, kind: HazardKind, pos: Vec2, vel: Vec2, age: Double = 0, alive: Bool = true) {
        self.id = id; self.kind = kind; self.pos = pos; self.vel = vel; self.age = age; self.alive = alive
    }
}

public enum PickupKind: Equatable, Sendable {
    case key
    case lightBulb
    case gem

    public var points: Int {
        switch self {
        case .key:       return 500
        case .lightBulb: return 200
        case .gem:       return 150
        }
    }
}

public struct PickupItem: Identifiable, Equatable, Sendable {
    public let id: Int
    public let kind: PickupKind
    public var pos: Vec2
    public var collected: Bool = false

    public init(id: Int, kind: PickupKind, pos: Vec2, collected: Bool = false) {
        self.id = id; self.kind = kind; self.pos = pos; self.collected = collected
    }
}

public enum YoYoPhase: Equatable, Sendable {
    case inactive, extending, retracting
}

public struct YoYoState: Equatable, Sendable {
    public var phase: YoYoPhase = .inactive
    public var origin: Vec2 = .zero
    public var tip: Vec2 = .zero
    public var direction: Facing = .right
    public var extensionDistance: Double = 0

    public var isActive: Bool { phase != .inactive }
}

public enum TroggMotionState: Equatable, Sendable {
    case idle, walking, climbing, jumping, falling, throwing, dying
}

public struct TroggState: Equatable, Sendable {
    public var pos: Vec2
    public var vel: Vec2 = .zero
    public var facing: Facing = .right
    public var motion: TroggMotionState = .idle
    public var onGround: Bool = true
    public var onLadder: Bool = false
    public var fallStartY: Double
    public var walkCycle: Double = 0
    public var climbCycle: Double = 0
    public var invulnerableTimer: Double = 0

    public init(pos: Vec2) {
        self.pos = pos
        self.fallStartY = pos.y
    }
}

public enum DeathReason: Equatable, Sendable {
    case fatalFall
    case abyssFall
    case statue(EnemyKind)
    case balloon
    case dagger
}

public struct HighScoreEntryState: Equatable, Sendable {
    public static let alphabet: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ")
    public var letters: [Int] = [0, 0, 0]
    public var activeSlot: Int = 0
    public let score: Int
    public let stage: Int

    public init(score: Int, stage: Int) {
        self.score = score; self.stage = stage
    }

    public var initialsString: String {
        String(letters.map { Self.alphabet[$0 % Self.alphabet.count] })
    }
}

public enum GamePhase: Equatable, Sendable {
    case title
    case levelIntro(timer: Double)
    case playing
    case dying(timer: Double, reason: DeathReason)
    case levelClear(timer: Double, timeBonus: Int)
    case highScoreEntry(HighScoreEntryState)
    case gameOver
}

public struct InputState: Equatable, Sendable {
    public var left: Bool = false
    public var right: Bool = false
    public var up: Bool = false
    public var down: Bool = false
    public var jumpPressed: Bool = false
    public var jumpHeld: Bool = false
    public var firePressed: Bool = false
    public var fireHeld: Bool = false
    public var moveX: Double? = nil

    public init(
        left: Bool = false, right: Bool = false, up: Bool = false, down: Bool = false,
        jumpPressed: Bool = false, jumpHeld: Bool = false, firePressed: Bool = false, fireHeld: Bool = false,
        moveX: Double? = nil
    ) {
        self.left = left; self.right = right; self.up = up; self.down = down
        self.jumpPressed = jumpPressed; self.jumpHeld = jumpHeld; self.firePressed = firePressed; self.fireHeld = fireHeld
        self.moveX = moveX
    }
}

public enum SoundEvent: Equatable, Sendable {
    case yoYoThrow
    case yoYoHit(points: Int)
    case jump
    case footstep
    case keyPickup
    case bulbPickup
    case gemPickup
    case lightsOut
    case frakDeath
    case levelStart
    case levelClear
    case extraLife
}

public enum HapticEvent: Equatable, Sendable {
    case launchYoYo, hitTarget, pickup, death, levelClear
}

public struct FrakColor: Equatable, Sendable {
    public var r: Float, g: Float, b: Float, a: Float
    public init(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }
}

public struct LevelPalette: Equatable, Sendable {
    public let skyTop: FrakColor
    public let skyBottom: FrakColor
    public let distantSilhouette: FrakColor
    public let midSilhouette: FrakColor
    public let trimAccent: FrakColor
    public let hudAccent: FrakColor

    public static func palette(for theme: LevelTheme) -> LevelPalette {
        switch theme {
        case .prehistoricSkies:
            // Luminous electric BBC Micro cyan sky, warm coastal haze, magenta/gold accents
            return LevelPalette(
                skyTop: FrakColor(0.05, 0.78, 0.94),
                skyBottom: FrakColor(0.32, 0.96, 1.00),
                distantSilhouette: FrakColor(0.03, 0.54, 0.74),
                midSilhouette: FrakColor(0.02, 0.42, 0.60),
                trimAccent: FrakColor(1.00, 0.18, 0.86),
                hudAccent: FrakColor(1.00, 0.88, 0.16)
            )
        case .jungleCanopy:
            // Vibrant BBC Micro emerald-green sky with lush deep rainforest silhouettes
            return LevelPalette(
                skyTop: FrakColor(0.06, 0.76, 0.34),
                skyBottom: FrakColor(0.36, 0.96, 0.54),
                distantSilhouette: FrakColor(0.04, 0.48, 0.22),
                midSilhouette: FrakColor(0.02, 0.34, 0.16),
                trimAccent: FrakColor(0.35, 1.00, 0.48),
                hudAccent: FrakColor(1.00, 0.86, 0.22)
            )
        case .citySkyline:
            // Dramatic BBC Micro crimson-red sky shifting toward warm scarlet skyline haze
            return LevelPalette(
                skyTop: FrakColor(0.76, 0.10, 0.16),
                skyBottom: FrakColor(0.98, 0.30, 0.22),
                distantSilhouette: FrakColor(0.42, 0.06, 0.14),
                midSilhouette: FrakColor(0.26, 0.04, 0.10),
                trimAccent: FrakColor(1.00, 0.82, 0.24),
                hudAccent: FrakColor(0.35, 0.96, 1.00)
            )
        }
    }
}
