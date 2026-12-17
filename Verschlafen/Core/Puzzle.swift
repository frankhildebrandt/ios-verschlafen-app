import Foundation

enum PuzzleKind: String, CaseIterable, Codable, Sendable {
    case arithmetic, captcha, order, surprise

    var title: String {
        switch self {
        case .arithmetic: "Mathe"
        case .captcha: "Captcha"
        case .order: "Zahlenfolge"
        case .surprise: "Zufall"
        }
    }

    var symbol: String {
        switch self {
        case .arithmetic: "plus.forwardslash.minus"
        case .captcha: "character.textbox"
        case .order: "square.grid.3x3"
        case .surprise: "shuffle"
        }
    }
}

enum Difficulty: String, CaseIterable, Codable, Sendable {
    case easy, medium, tricky

    var title: String {
        switch self {
        case .easy: "Leicht"
        case .medium: "Mittel"
        case .tricky: "Knifflig"
        }
    }
}

struct PuzzleSettings: Equatable, Hashable, Codable, Sendable {
    var kind = PuzzleKind.arithmetic
    var difficulty = Difficulty.medium
    var rounds = 1
}

struct Puzzle: Equatable, Sendable {
    let kind: PuzzleKind
    let prompt: String
    let keys: [String]
    let solution: [String]

    static func make(_ settings: PuzzleSettings) -> Self {
        let difficulty = settings.difficulty
        let actual: PuzzleKind = settings.kind == .surprise
            ? [PuzzleKind.arithmetic, .captcha, .order].randomElement()! : settings.kind
        switch actual {
        case .arithmetic:
            let (expression, answer) = equation(difficulty)
            return Self(
                kind: actual, prompt: expression, keys: (1...9).map(String.init) + ["0"],
                solution: String(answer).map(String.init)
            )
        case .captcha:
            // No O/0 or I/1, even when a glyph is skewed.
            let alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789".map(String.init)
            let keys = Array(alphabet.shuffled().prefix(12))
            let length = difficulty == .easy ? 4 : (difficulty == .medium ? 5 : 6)
            let answer = Array(keys.shuffled().prefix(length))
            return Self(kind: actual, prompt: answer.joined(), keys: keys, solution: answer)
        case .order:
            let count = difficulty == .easy ? 6 : (difficulty == .medium ? 9 : 12)
            let keys = (1...count).map(String.init)
            var shuffle = keys.shuffled()
            if shuffle == keys { shuffle.reverse() }
            return Self(kind: actual, prompt: "1 → \(count)", keys: shuffle, solution: keys)
        case .surprise:
            preconditionFailure("Zufall muss vor der Aufgabenerstellung aufgelöst werden.")
        }
    }

    private static func equation(_ difficulty: Difficulty) -> (String, Int) {
        switch difficulty {
        case .easy:
            let a = Int.random(in: 2...9), b = Int.random(in: 2...9)
            return ("\(a) + \(b)", a + b)
        case .medium:
            let a = Int.random(in: 21...69), b = Int.random(in: 7...19)
            return Bool.random() ? ("\(a) + \(b)", a + b) : ("\(a) − \(b)", a - b)
        case .tricky:
            let a = Int.random(in: 3...12), b = Int.random(in: 4...9), c = Int.random(in: 3...17)
            return ("\(a) × \(b) + \(c)", a * b + c)
        }
    }
}

/// The only route to completion is a correct answer in every round.
struct PuzzleRun: Sendable {
    enum Result { case typing, wrong, nextRound, solved }

    let settings: PuzzleSettings
    private(set) var puzzle: Puzzle
    private(set) var input: [String] = []
    private(set) var round = 1
    private(set) var solved = false

    init(settings: PuzzleSettings) {
        self.settings = settings
        puzzle = .make(settings)
    }

    mutating func erase() {
        guard !solved else { return }
        _ = input.popLast()
    }

    mutating func enter(_ key: String) -> Result {
        guard !solved, puzzle.keys.contains(key) else { return .typing }
        input.append(key)
        if puzzle.kind == .order && key != puzzle.solution[input.count - 1] {
            input.removeAll()
            return .wrong
        }
        guard input.count == puzzle.solution.count else { return .typing }
        guard input == puzzle.solution else {
            input.removeAll()
            return .wrong
        }
        if round < settings.rounds {
            round += 1
            puzzle = .make(settings)
            input.removeAll()
            return .nextRound
        }
        solved = true
        return .solved
    }
}
