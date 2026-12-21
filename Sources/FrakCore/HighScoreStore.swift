import BBCHighScores
import Foundation

public struct HighScoreEntry: BBCHighScoreRecord {
    public var initials: String
    public var score: Int
    public var stage: Int

    public init(initials: String, score: Int, stage: Int) {
        self.initials = initials
        self.score = score
        self.stage = stage
    }
}

/// Deterministic BBC Micro-style absurd high-score phrase generator (e.g. "HAIRY GONKS KISS GREEN BUDDHAS SLOWLY").
public enum HighScorePhrase {
    private static let adjectives = [
        "HAIRY", "SHINY", "DAFT", "FURRY", "COSMIC", "GRUMPY", "SPOTTED", "GLOWING"
    ]
    private static let subjects = [
        "GONKS", "TROGGS", "POGLETS", "SCRUBBLIES", "HOOTERS", "CAVEMEN", "YOYOS", "MAMMOTHS"
    ]
    private static let verbs = [
        "KISS", "BASH", "PAINT", "TICKLE", "BOUNCE", "POLISH", "HUG", "JUGGLE"
    ]
    private static let colours = [
        "GREEN", "PURPLE", "ORANGE", "CYAN", "MAGENTA", "GOLDEN", "SCARLET", "YELLOW"
    ]
    private static let objects = [
        "BUDDHAS", "KIPPERS", "TURNIPS", "KEYS", "DAGGERS", "BALLOONS", "PEBBLES", "BANANAS"
    ]
    private static let adverbs = [
        "SLOWLY", "LOUDLY", "BRAVELY", "DAFTLY", "WILDLY", "QUIETLY", "PROUDLY", "SOFTLY"
    ]

    public static func encode(score: Int) -> String {
        var h = UInt64(bitPattern: Int64(max(0, score))) &* 0x9E3779B97F4A7C15
        func pick(_ arr: [String]) -> String {
            h ^= h >> 30
            h &*= 0xBF58476D1CE4E5B9
            h ^= h >> 27
            h &*= 0x94D049BB133111EB
            return arr[Int(h % UInt64(arr.count))]
        }
        return [
            pick(adjectives), pick(subjects), pick(verbs),
            pick(colours), pick(objects), pick(adverbs)
        ].joined(separator: " ")
    }
}

public final class HighScoreStore {
    public static let maxEntries = 8
    private let store: BBCHighScoreStore<HighScoreEntry>

    public var entries: [HighScoreEntry] { store.entries }

    public static var defaultFileURL: URL {
        BBCHighScoreStore<HighScoreEntry>.defaultURL(appFolder: "Frak")
    }

    private static let seedEntries: [HighScoreEntry] = [
        HighScoreEntry(initials: "OMP", score: 18500, stage: 6),
        HighScoreEntry(initials: "NJP", score: 15200, stage: 5),
        HighScoreEntry(initials: "TRG", score: 12400, stage: 4),
        HighScoreEntry(initials: "AAR", score: 9800, stage: 3),
        HighScoreEntry(initials: "BBC", score: 7600, stage: 3),
        HighScoreEntry(initials: "ELK", score: 5400, stage: 2),
        HighScoreEntry(initials: "YOY", score: 3200, stage: 2),
        HighScoreEntry(initials: "FRK", score: 1800, stage: 1)
    ]

    public init(fileURL: URL? = nil) {
        self.store = BBCHighScoreStore(
            fileURL: fileURL ?? Self.defaultFileURL,
            maxEntries: Self.maxEntries,
            defaultHighest: 0,
            seed: Self.seedEntries,
            sort: {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.stage > $1.stage
            }
        )
    }

    public var topScore: Int { store.highest }

    public func qualifies(score: Int) -> Bool {
        store.qualifies(score)
    }

    public func record(initials: String, score: Int, stage: Int) {
        let clean = String(initials.uppercased().prefix(3)).padding(toLength: 3, withPad: " ", startingAt: 0)
        store.insert(HighScoreEntry(initials: clean, score: score, stage: stage))
    }
}
