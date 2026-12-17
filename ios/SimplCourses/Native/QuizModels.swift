import Foundation

/// A quiz to open in the app's own quiz screen (a Classic Quiz), over everything else.
struct QuizLaunch: Identifiable {
    let id = UUID()
    let course: String
    let quiz: String
    let title: String
    /// Straight to the attempt (the simulator suite's way in), not the intro, and on to this question.
    var begin = false
    var startAt: Int? = nil
    /// Straight to the last attempt's feedback (a swipe on the quiz in a list).
    var feedback = false
    /// Straight to the attempt's review (the simulator suite's way in).
    var review = false
}

/// A quiz before an attempt: what it is, its rules, and whether (and how) it can be begun (`quizIntro`).
struct QuizIntro: Decodable {
    struct Rule: Decodable, Hashable {
        var symbol: String
        var tint: String
        var text: String
    }

    struct Last: Decodable {
        var attempt: Int
        var score: String?
        var feedback: Bool
        var why: String?
    }

    /// (Mac 1.3.32) A finished attempt: its score when Canvas shows results (else why not), when it was handed in, and
    /// whether it is the one Canvas keeps.
    struct Attempt: Decodable, Hashable {
        var attempt: Int
        var score: String?
        var when: String?
        var why: String?
        var kept: Bool?
    }

    var title: String
    var context: String?
    var color: String?
    var facts: [String]
    var html: String
    var rules: [Rule]
    var needsCode: Bool
    var code: String?
    var canStart: Bool
    var survey: Bool
    var timed: Bool
    var timeLimit: Int?
    var oneAtATime: Bool
    var noBack: Bool
    var begin: String
    var note: String?
    var lockText: String?
    var last: Last?
    var attempts: [Attempt]?
    var keptNote: String?
    var takeUrl: String
    /// (2.99.33) The attempts from the quiz's own limit — the one New Attempt follows — in the assignment's words ("1 of
    /// 2 attempts used"), how many are left (nil: no limit), and the assignment's one-line facts with them.
    var attemptsText: String?
    var attemptsLeft: Int?
    var factsLine: String?
}

/// Begin's answer: the attempt, or why it did not begin (an access code wanted or refused, a network refused).
struct QuizBeginAnswer: Decodable {
    var attempt: QuizAttempt?
    var needsCode: Bool?
    var refused: String?
}

/// The attempt as the page holds it: every question with its answer so far, the clock, and how it moves.
struct QuizAttempt: Decodable {
    var title: String
    var context: String?
    var color: String?
    var attempt: Int
    var paged: Bool
    var noBack: Bool
    var survey: Bool
    var html: String
    var timed: Bool
    var endAt: String?
    var startedAt: String?
    var idx: Int
    var canPrev: Bool
    /// A one-at-a-time attempt: whether Canvas's page says this is its last question (nil otherwise: the list says).
    var last: Bool?
    var questions: [QuizQuestion]
    var takeUrl: String
}

/// One question, as picked so far. `kind`: choice, multi, text, number, essay, match, drops, blanks, file,
/// info (words only), pending (not read from Canvas's page yet), other (a kind Canvas's own page answers).
struct QuizQuestion: Decodable, Identifiable, Equatable {
    struct Option: Decodable, Identifiable, Hashable {
        var id: String
        var letter: String
        var text: String
        var html: String
    }

    struct Choice: Decodable, Identifiable, Hashable {
        var id: String
        var text: String
    }

    struct Blank: Decodable, Identifiable, Hashable {
        var id: String
        var n: Int
        var label: String
        var options: [Choice]
        /// (2.99.33) The words either side of it in the question ("the ___ of"), to label its menu or field.
        var around: String?
    }

    struct File: Decodable, Identifiable, Hashable {
        var id: String
        var name: String
    }

    var id: String
    var n: Int
    var kind: String
    var type: String
    var name: String
    var html: String
    var plain: String
    var points: Double?
    var flagged: Bool
    var answered: Bool
    var loaded: Bool
    var options: [Option]
    var matches: [Choice]
    var blanks: [Blank]
    var hint: String
    var pick: String?
    var picks: [String]
    var text: String
    var map: [String: String]
    var files: [File]

    /// Whether every part of it is answered, as the page counts it (a blank kind: every blank; matching: every row).
    var isAnswered: Bool {
        switch kind {
        case "info": return true
        case "pending": return answered
        case "choice": return pick != nil
        case "multi": return !picks.isEmpty
        case "text", "number", "essay": return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case "match": return !map.isEmpty && map.count >= options.count
        case "drops", "blanks": return !blanks.isEmpty && blanks.allSatisfy { !(map[$0.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        case "file": return !files.isEmpty
        default: return answered
        }
    }

    /// The answer as the call takes it.
    var value: [String: Any] {
        switch kind {
        case "choice": return pick.map { ["pick": $0] } ?? [:]
        case "multi": return ["picks": picks]
        case "text", "number", "essay": return ["text": text]
        case "match", "drops", "blanks": return ["map": map]
        case "file": return ["files": files.map { ["id": $0.id, "name": $0.name] }]
        default: return [:]
        }
    }

    /// The answer in a line, for the review.
    var summary: String? {
        guard isAnswered else { return nil }
        switch kind {
        case "info": return nil
        case "choice":
            let o = options.first { $0.id == pick }
            return o.map { $0.text.isEmpty ? "Option \($0.letter)" : $0.text } ?? "Answered"
        case "multi":
            return options.filter { picks.contains($0.id) }.map { $0.text.isEmpty ? "Option \($0.letter)" : $0.text }.joined(separator: ", ")
        case "text", "number", "essay":
            return text.replacingOccurrences(of: "\n", with: " ")
        case "match":
            var pairs: [String] = []
            for o in options {
                guard let m = map[o.id], let name = matches.first(where: { $0.id == m })?.text else { continue }
                pairs.append("\(o.text.isEmpty ? o.letter : o.text) → \(name)")
            }
            return pairs.joined(separator: ", ")
        case "drops":
            var picked: [String] = []
            for b in blanks {
                guard let v = map[b.id], let t = b.options.first(where: { $0.id == v })?.text else { continue }
                picked.append(t)
            }
            return picked.joined(separator: ", ")
        case "blanks":
            return blanks.compactMap { map[$0.id] }.joined(separator: ", ")
        case "file":
            return files.map(\.name).joined(separator: ", ")
        default:
            return "Answered"
        }
    }
}

/// What a save, a flag or an upload says back.
struct QuizSaved: Decodable {
    var ok: Bool?
    var needsCode: Bool?
    var done: Bool?
    var answered: Int?
    var total: Int?
    var file: QuizQuestion.File?
    var flagged: Bool?
}

/// Submit's answer: the receipt, or the questions Canvas did not keep (`missing`, by number).
struct QuizReceipt: Decodable {
    var ok: Bool?
    var missing: [Int]?
    var survey: Bool?
    var title: String?
    var attempt: Int?
    var lead: String?
    var answered: String?
    var score: String?
    var takingPart: String?
    var feedback: Bool?
}

/// A finished attempt question by question, or why its results are kept back (`hidden`).
struct QuizFeedback: Decodable {
    struct Part: Decodable, Hashable {
        var text: String
        var html: String
        var block: Bool
    }

    struct MatchRow: Decodable, Hashable {
        var left: String
        var mine: String?
        var right: String?
        var ok: Bool?
    }

    struct MatchTable: Decodable, Hashable {
        var showRight: Bool
        var rows: [MatchRow]
    }

    struct Opt: Decodable, Identifiable, Hashable {
        var id: String
        var letter: String
        var text: String
        var html: String
        var mine: Bool
        var right: Bool
    }

    struct Solution: Decodable, Hashable {
        var html: String
        var text: String
    }

    struct Row: Decodable, Identifiable {
        var n: Int
        var verdict: String
        var verdictText: String
        var score: String
        var html: String
        var yours: [Part]
        var essay: Bool
        var right: [Part]
        var match: MatchTable?
        var options: [Opt]?
        var solution: Solution?
        var noSolution: Bool
        /// (Mac 1.4.15) The question to practise again (Practice, below).
        var practice: Practice?
        var id: Int { n }
    }

    struct Comment: Decodable, Hashable {
        var author: String
        var text: String
    }

    var hidden: String?
    var title: String?
    var color: String?
    var attempt: Int?
    var attempts: [Int]?
    var score: String?
    var possible: String?
    var pct: Double?
    /// (2.99.33) The percentage as shown ("81.3%"), its whole percent for the ring (81) and its band ("A"…"F") for the
    /// ring's colour, all from the one shown figure.
    var pctText: String?
    var pctWhole: Int?
    var band: String?
    var summary: String?
    var released: Bool?
    var comments: [Comment]?
    var rows: [Row]?
}

// MARK: - Practice

// (Mac 1.4.15, web 2.99.167) A finished attempt's questions asked again, each checked the moment it is answered — from
// what the feedback knows and no more. The engine works out what is known (quiz.js practiceOf): where the right answer
// shows (or the answer given was marked right), that is right and every other option wrong; where only the answer given
// is known to be wrong, that one is wrong and the rest can't be told; a question with one right answer among its options
// gives the last one away once every other is wrong. An answer is judged here just as quiz.js practiceCheck judges it.
// Nothing of it is kept: it lives in the screen's state while the feedback is open.
extension QuizFeedback {
    struct Practice: Decodable, Hashable {
        struct Choice: Decodable, Hashable, Identifiable {
            var id: String
            var letter: String
            var text: String
            var html: String
        }

        /// One thing known: an option (`id`) or an answer in words or figures (`text`, with `lo`…`hi` for a figure) is
        /// "right", "wrong" or "partial".
        struct Mark: Decodable, Hashable {
            var id: String?
            var text: String?
            var lo: Double?
            var hi: Double?
            var mark: String
        }

        /// A thing to answer: the question itself, an item to match, a blank. `input` is "pick" (one of `choices`),
        /// "picks" (any of them), "text" or "number". Anything not in `marks` is `others` ("wrong"), or can't be told (nil).
        struct Slot: Decodable, Hashable {
            var label: String?
            var html: String
            var input: String
            var choices: [Choice]?
            var marks: [Mark]
            var others: String?
            /// The attempt's own answer here (an option's id, ids joined by commas, or words), for that answer given again.
            var mine: String?
        }

        /// What an answer comes to: the question's result ("right", "wrong", "partial", "unknown") and each slot's mark.
        struct Checked: Hashable {
            var result: String
            var marks: [String?]
        }

        /// "choice", "multi", "match", "dropdowns", "blanks", "text", "number" or "open" (nothing to check against).
        var kind: String
        var slots: [Slot]
        /// How the attempt's own answer was marked.
        var mineMark: String?
        /// Whether a right answer is known for every slot (Show Answer).
        var rightKnown: Bool

        /// An answer checked: `values` a slot each — an option's id, the ids ticked joined by commas, or the words typed.
        func check(_ values: [String]) -> Checked {
            let marks = slots.indices.map { i in Self.mark(slots[i], i < values.count ? values[i] : "") }
            let known = marks.compactMap { $0 }
            let result: String
            if !marks.isEmpty, known.count == marks.count {
                result = known.allSatisfy { $0 == "right" } ? "right" : (known.allSatisfy { $0 == "wrong" } ? "wrong" : "partial")
            } else if let m = mineMark, slots.indices.allSatisfy({ i in Self.same(slots[i], i < values.count ? values[i] : "") }) {
                result = m // (the attempt's own answer, as it was marked)
            } else if known.contains(where: { $0 == "wrong" || $0 == "partial" }) {
                result = known.contains(where: { $0 == "right" || $0 == "partial" }) ? "partial" : "wrong"
            } else {
                result = "unknown"
            }
            return Checked(result: result, marks: marks)
        }

        static func ids(_ v: String) -> [String] { v.split(separator: ",").map(String.init).filter { !$0.isEmpty } }

        /// A number as typed or as Canvas writes one ("1,250", "−3.15"), or nil.
        static func number(_ t: String) -> Double? {
            let s = t.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{2212}", with: "-").replacingOccurrences(of: ",", with: "")
            guard s.range(of: #"^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$"#, options: .regularExpression) != nil else { return nil }
            return Double(s)
        }

        private static func words(_ s: String) -> String {
            s.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        }

        private static func nearly(_ n: Double, _ lo: Double, _ hi: Double) -> Bool {
            let eps = 1e-9 * max(1, abs(lo), abs(hi))
            return n >= lo - eps && n <= hi + eps
        }

        /// What is known of one slot's answer: "right", "wrong", "partial", or nil where it can't be told.
        static func mark(_ s: Slot, _ v: String) -> String? {
            if s.input == "picks" {
                guard let cs = s.choices, !cs.isEmpty, s.marks.count >= cs.count else { return nil }
                let picked = Set(ids(v))
                let right = Set(s.marks.filter { $0.mark == "right" }.compactMap(\.id))
                let hits = picked.intersection(right).count
                if hits == right.count, picked.count == right.count { return "right" }
                return hits > 0 ? "partial" : "wrong"
            }
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return nil }
            if s.input == "pick" { return s.marks.first { $0.id == t }?.mark ?? s.others }
            let n = number(t)
            let hit = s.marks.first { m in
                if let lo = m.lo, let hi = m.hi { return n.map { nearly($0, lo, hi) } ?? false }
                return words(m.text ?? "") == words(t)
            }
            return hit?.mark ?? s.others
        }

        /// An answer to the slot the same as the attempt's own.
        static func same(_ s: Slot, _ v: String) -> Bool {
            if s.input == "picks" { return ids(v).sorted().joined(separator: ",") == (s.mine ?? "") }
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let mine = s.mine else { return t.isEmpty }
            guard !t.isEmpty else { return false }
            if s.input == "pick" { return t == mine }
            if s.input == "number", let a = number(t), let b = number(mine) { return nearly(a, b, b) }
            return words(t) == words(mine)
        }
    }
}

enum QuizTime {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain = ISO8601DateFormatter()

    static func date(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return withFraction.date(from: s) ?? plain.date(from: s)
    }

    /// 1:05:09, 4:07, 0:09.
    static func clock(_ seconds: TimeInterval) -> String {
        let s = seconds.isFinite ? max(0, Int(min(seconds, 359_999).rounded())) : 0
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

// MARK: - Flashcards

// (Mac 1.4.14, iPhone build 86) A finished attempt's feedback studied as flashcards. The cards are made from the
// feedback on the screen and held only by that screen's state: never written anywhere, gone once it closes.

/// A question as a flashcard: its words, and what its back shows.
struct QuizFlashcard: Identifiable {
    struct Pair: Hashable {
        let left: String
        let right: String
    }

    /// The correct answer, as the feedback gives it.
    enum Answer {
        /// The right answer's words (or the student's own, where it was marked right and the quiz shows no other).
        case parts([QuizFeedback.Part])
        /// A choice question's right options.
        case options([QuizFeedback.Opt])
        /// A matching question's pairs (those whose right match is known).
        case pairs([Pair])
    }

    let row: QuizFeedback.Row
    let answer: Answer?
    var id: Int { row.n }

    /// The questions of `rows` that make a card: those with an answer or a worked solution to show — not an essay, nor
    /// one whose answer the quiz keeps back.
    static func deck(_ rows: [QuizFeedback.Row]) -> [QuizFlashcard] {
        rows.compactMap { r in
            guard !r.essay else { return nil }
            let a = answer(of: r)
            guard a != nil || r.solution != nil else { return nil }
            return QuizFlashcard(row: r, answer: a)
        }
    }

    private static func answer(of r: QuizFeedback.Row) -> Answer? {
        if let m = r.match {
            let pairs = m.rows.compactMap { p -> Pair? in
                let right = (m.showRight ? p.right : nil) ?? (p.ok == true ? p.mine : nil)
                return right.map { Pair(left: p.left, right: $0) }
            }
            return pairs.isEmpty ? nil : .pairs(pairs)
        }
        if let opts = r.options?.filter(\.right), !opts.isEmpty { return .options(opts) }
        let right = r.right.filter { !$0.text.isEmpty || !$0.html.isEmpty }
        if !right.isEmpty { return .parts(right) }
        let yours = r.yours.filter { !$0.text.isEmpty || !$0.html.isEmpty }
        if r.verdict == "right", !yours.isEmpty { return .parts(yours) }
        return nil
    }
}
