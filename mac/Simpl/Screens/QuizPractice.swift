import SwiftUI

// (1.4.15) Practice This Quiz (QuizFeedbackPane's button): every question of a finished attempt asked again, right or
// wrong, one at a time, each checked the moment it is answered — from what the feedback knows and no more. Where the
// right answer shows, that is right and the rest wrong; where only the answer given is known to be wrong, that one is
// wrong and the rest can't be told (the engine works it out: quiz.js practiceOf; an answer is judged by
// QuizFeedback.Practice.check, the same way the web judges it). A choice is checked as it is picked; anything else with
// Check. Every answer lives in this view's own state: never written anywhere (no defaults, nothing kept, nothing sent),
// and gone once the screen closes.

struct QuizPracticeView: View {
    let rows: [QuizFeedback.Row]
    let tint: Color
    /// A question's tile pressed in the column at the side: that question shown.
    @Binding var goTo: Int?
    let done: () -> Void

    /// A question's answer so far: a value a slot, what it came to once checked, the first try's result, and whether
    /// its right answer is shown.
    private struct Answer {
        var values: [String]
        var checked: QuizFeedback.Practice.Checked?
        var first: String?
        var shown = false
    }

    @State private var deck: [Int] = []
    @State private var answers: [Int: Answer] = [:]
    @State private var at = 0
    @State private var finished = false
    @State private var shuffled = false
    @State private var forward = true
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The questions there are to practise (every one the feedback has).
    private var items: [QuizFeedback.Row] { rows.filter { $0.practice != nil } }
    private func row(_ n: Int) -> QuizFeedback.Row? { rows.first { $0.n == n } }
    private var current: QuizFeedback.Row? { deck.indices.contains(at) ? row(deck[at]) : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            progress
            if finished {
                summary
                    .transition(.opacity)
                Spacer(minLength: 0)
            } else if let r = current, let p = r.practice {
                ScrollView {
                    question(r, p)
                        .padding(.vertical, 2)
                }
                .scrollIndicators(.automatic)
                .id(r.n)
                .transition(slide)
                controls(r, p)
            }
            Label("Checked against this attempt's feedback, only while it is open. Nothing is saved.", systemImage: "lock")
                .font(.sFootnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 860, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onAppear {
            deck = items.map(\.n)
            focused = true
            // (how many, never what: the questions' words and the answers go nowhere)
            if OpenClock.verbose { NSLog("[Simpl] practice: %d question(s) to practise", deck.count) }
            answerForShot()
        }
        .onChange(of: goTo) { _, n in
            guard let n else { return }
            goTo = nil
            if let i = deck.firstIndex(of: n) {
                show(i)
            } else if items.contains(where: { $0.n == n }) {
                deck.append(n) // (a question the round of missed ones left out: put back in at its end)
                show(deck.count - 1)
            }
        }
    }

    // MARK: The head

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Practice This Quiz")
                    .font(.sTitle2)
                Text(countLine)
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 12)
            Toggle(isOn: Binding(get: { shuffled }, set: { setShuffled($0) })) {
                Label("Shuffle", systemImage: "shuffle")
            }
            .toggleStyle(.button)
            .help(shuffled ? "Put the questions back in order" : "Ask the questions in another order")
            Button("Done", action: done)
                .help("Back to the feedback")
        }
        .controlSize(.large)
    }

    /// How the first tries went, over the questions being practised.
    private var tally: [String: Int] {
        var t: [String: Int] = [:]
        for n in deck { if let f = answers[n]?.first { t[f, default: 0] += 1 } }
        return t
    }

    private var countLine: String {
        if finished { return "\(deck.count) \(deck.count == 1 ? "question" : "questions")" }
        let t = tally
        var line = ["Question \(at + 1) of \(deck.count)"]
        for (k, word) in [("right", "right"), ("partial", "partly right"), ("wrong", "wrong"), ("unknown", "can't tell")] {
            if let n = t[k], n > 0 { line.append("\(n) \(word)") }
        }
        return line.joined(separator: " · ")
    }

    private var progress: some View {
        let share = deck.isEmpty ? 0 : (finished ? 1 : Double(at) / Double(deck.count))
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(tint).frame(width: max(6, g.size.width * share))
            }
        }
        .frame(height: 5)
        .animation(reduceMotion ? nil : Motion.gentle, value: share)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(finished ? "Finished" : "Question \(at + 1) of \(deck.count)")
    }

    // MARK: The question

    private func answer(_ r: QuizFeedback.Row) -> Answer {
        answers[r.n] ?? Answer(values: Array(repeating: "", count: r.practice?.slots.count ?? 0))
    }

    private func question(_ r: QuizFeedback.Row, _ p: QuizFeedback.Practice) -> some View {
        let a = answer(r)
        return VStack(alignment: .leading, spacing: 18) {
            Text("Question \(r.n)")
                .font(.sHeadline)
                .foregroundStyle(.secondary)
            RichText(html: r.html, size: 17)
                .frame(maxWidth: .infinity, alignment: .leading)
            switch p.kind {
            case "open":
                HStack(spacing: 10) {
                    PracticeMark(mark: "unknown", size: 22)
                    Text("Nothing to check here — this one is answered in your own words, and your instructor marks it.")
                        .font(.sBody)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            case "choice", "multi":
                if let s = p.slots.first { options(r, s, a) }
            default:
                slots(r, p, a)
            }
            if let c = a.checked { verdict(c, p) }
            if (a.checked != nil || p.kind == "open"), let s = r.solution { solution(s) }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .card(radius: 22)
    }

    /// A choice's options (or several answers'), a row each, the whole of it the target. Once checked, a pick wears its
    /// mark; with the answer shown, the right ones are pointed out.
    private func options(_ r: QuizFeedback.Row, _ s: QuizFeedback.Practice.Slot, _ a: Answer) -> some View {
        let multi = s.input == "picks"
        let picked = Set(multi ? QuizFeedback.Practice.ids(a.values.first ?? "") : [a.values.first ?? ""])
        let complete = s.marks.count >= (s.choices?.count ?? 0)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(s.choices ?? []) { c in
                let on = picked.contains(c.id)
                let known = s.marks.first(where: { $0.id == c.id })?.mark ?? s.others
                let mark = pickMark(a, on: on, multi: multi, complete: complete, known: known)
                let isAnswer = a.shown && known == "right"
                Button {
                    choose(r, c.id, multi: multi)
                } label: {
                    HStack(alignment: .center, spacing: 14) {
                        PracticeTick(on: on, box: multi, tint: tint)
                        Text(c.letter)
                            .font(.sBody.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 16)
                        QuizOptionText(text: c.text, html: c.html)
                        if isAnswer {
                            Text("Correct Answer")
                                .font(.sCaption.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                        if let mark { PracticeMark(mark: mark, size: 22) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PracticeOptionStyle(state: mark ?? (isAnswer ? "answer" : (on ? "picked" : nil)), tint: tint))
                .disabled(a.checked != nil)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityValue(mark.map(Self.word) ?? "")
            }
        }
    }

    /// The mark an option wears once checked: none unless it was picked; a pick of a several-answers question whose
    /// right options aren't all known wears the answer's, as a whole.
    private func pickMark(_ a: Answer, on: Bool, multi: Bool, complete: Bool, known: String?) -> String? {
        guard let c = a.checked, on else { return nil }
        let whole: String? = c.marks.first ?? nil
        if multi && complete { return known }
        return whole
    }

    /// An item to match, a blank, a box to type in: a row each — a menu of the choices, or a field.
    private func slots(_ r: QuizFeedback.Row, _ p: QuizFeedback.Practice, _ a: Answer) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(p.slots.enumerated()), id: \.offset) { i, s in
                let mark = a.checked.map { $0.marks.indices.contains(i) ? ($0.marks[i] ?? "unknown") : "unknown" }
                let rights = a.shown ? s.marks.filter { $0.mark == "right" } : []
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    if let label = s.label {
                        Group {
                            if !s.html.isEmpty {
                                RichText(html: s.html, size: 15).allowsHitTesting(false)
                            } else {
                                Text(label).font(.sBody.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            field(r, i, s, a, label: s.label ?? "Your answer")
                            if let mark { PracticeMark(mark: mark, size: 22) }
                        }
                        if !rights.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("CORRECT")
                                    .font(.sCaption2.weight(.semibold))
                                Text(rightWords(s, rights))
                                    .font(.sBody.weight(.semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .foregroundStyle(.green)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .frame(maxWidth: s.label == nil ? .infinity : 380, alignment: .leading)
                }
            }
        }
    }

    private func rightWords(_ s: QuizFeedback.Practice.Slot, _ rights: [QuizFeedback.Practice.Mark]) -> String {
        rights.map { m -> String in
            if let c = s.choices?.first(where: { $0.id == m.id }) { return c.text.isEmpty ? "—" : c.text }
            return m.text ?? "—"
        }
        .joined(separator: " / ")
    }

    @ViewBuilder
    private func field(_ r: QuizFeedback.Row, _ i: Int, _ s: QuizFeedback.Practice.Slot, _ a: Answer, label: String) -> some View {
        let value = Binding<String>(
            get: { answer(r).values.indices.contains(i) ? answer(r).values[i] : "" },
            set: { v in
                var x = answer(r)
                guard x.checked == nil, x.values.indices.contains(i) else { return }
                x.values[i] = v
                answers[r.n] = x
            }
        )
        if s.input == "pick" {
            Picker(label, selection: value) {
                Text("Choose…").tag("")
                ForEach(s.choices ?? []) { c in
                    Text(c.text.isEmpty ? "—" : c.text).tag(c.id)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(a.checked != nil)
        } else {
            TextField(s.input == "number" ? "A number" : "Your answer", text: value)
                .textFieldStyle(.roundedBorder)
                .font(.sBody)
                .disabled(a.checked != nil)
                .onSubmit { check(r) }
                .accessibilityLabel(label)
        }
    }

    private static func word(_ m: String) -> String {
        switch m {
        case "right": return "Correct"
        case "wrong": return "Not Quite"
        case "partial": return "Partly Right"
        default: return "Can't Tell"
        }
    }

    private func verdict(_ c: QuizFeedback.Practice.Checked, _ p: QuizFeedback.Practice) -> some View {
        let line: String
        switch c.result {
        case "right": line = p.slots.count > 1 ? "Every part of it is right." : "That's the right answer."
        case "unknown": line = knownLine(p)
        case "partial": line = p.rightKnown ? "Some of it is right. Try again, or show the answer." : "Some of it is right."
        default: line = p.rightKnown ? "Try again, or show the answer." : "Try again — the feedback doesn't show the right answer."
        }
        return HStack(spacing: 12) {
            PracticeMark(mark: c.result, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.word(c.result))
                    .font(.sHeadline)
                    .foregroundStyle(PracticeMark.ink(c.result))
                Text(line)
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 4)))
        .accessibilityElement(children: .combine)
    }

    /// What the feedback knows of a question, in a line, for an answer it can't judge.
    private func knownLine(_ p: QuizFeedback.Practice) -> String {
        guard p.slots.count == 1, let s = p.slots.first else { return "The feedback doesn't show enough to check every part of this answer." }
        if s.input == "picks", p.mineMark != nil { return "The feedback only marks the answer you gave as a whole." }
        let name: (QuizFeedback.Practice.Mark) -> String? = { m in
            if let cs = s.choices { return cs.first(where: { $0.id == m.id })?.letter }
            return m.text.map { "“\($0)”" }
        }
        let rights = s.marks.filter { $0.mark == "right" }.compactMap(name)
        let wrongs = s.marks.filter { $0.mark == "wrong" }.compactMap(name)
        if !rights.isEmpty { return "The feedback only shows that \(rights.joined(separator: " and ")) \(rights.count == 1 ? "is" : "are") right." }
        if !wrongs.isEmpty { return "The feedback only shows that \(wrongs.joined(separator: " and ")) \(wrongs.count == 1 ? "is" : "are") wrong." }
        return "The feedback doesn't show the right answer for this one."
    }

    private func solution(_ s: QuizFeedback.Solution) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Worked Solution", systemImage: "lightbulb")
                .font(.sHeadline)
            if !s.html.isEmpty {
                RichText(html: s.html, size: 15)
            } else {
                Text(s.text)
                    .font(.sBody)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            Capsule().fill(tint.opacity(0.55)).frame(width: 3)
        }
    }

    // MARK: The buttons under the question

    private func ready(_ r: QuizFeedback.Row) -> Bool {
        guard let p = r.practice, !p.slots.isEmpty else { return false }
        let a = answer(r)
        return a.values.count == p.slots.count && a.values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func controls(_ r: QuizFeedback.Row, _ p: QuizFeedback.Practice) -> some View {
        let a = answer(r)
        let last = at == deck.count - 1
        let moved = a.checked != nil || p.kind == "open"
        return HStack(spacing: 12) {
            Button { step(-1) } label: {
                Label("Previous", systemImage: "chevron.left")
            }
            .disabled(at == 0)
            .help("The question before (←)")
            Spacer(minLength: 12)
            if let c = a.checked {
                if c.result != "right" {
                    Button { tryAgain(r) } label: { Label("Try Again", systemImage: "arrow.counterclockwise") }
                        .help("Answer this question again")
                }
                if p.rightKnown, c.result != "right", !a.shown {
                    Button("Show Answer") { showAnswer(r) }
                        .help("Point out the right answer")
                }
            } else if p.kind != "open", p.kind != "choice" {
                Button("Check") { check(r) }
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!ready(r))
                    .help("Check your answer (Return)")
            }
            Spacer(minLength: 12)
            nextButton(last: last, moved: moved)
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private func nextButton(last: Bool, moved: Bool) -> some View {
        let label = HStack(spacing: 6) {
            Text(last ? "Finish" : (moved ? "Next" : "Skip"))
            Image(systemName: "chevron.right")
        }
        if moved {
            Button { step(1) } label: { label }
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .keyboardShortcut(.defaultAction)
                .help(last ? "See how it went (Return)" : "The next question (Return)")
        } else {
            Button { step(1) } label: { label }
                .help(last ? "See how it went" : "The next question (→)")
        }
    }

    // MARK: The end

    private var summary: some View {
        let t = tally
        let missed = deck.filter { n in let f = answers[n]?.first; return f == "wrong" || f == "partial" }
        let checked = t.values.reduce(0, +)
        let right = t["right"] ?? 0, partial = t["partial"] ?? 0, wrong = t["wrong"] ?? 0, unknown = t["unknown"] ?? 0
        var parts: [String] = ["\(right) right"]
        if partial > 0 { parts.append("\(partial) partly right") }
        parts.append("\(wrong) wrong")
        if unknown > 0 { parts.append("\(unknown) can't tell") }
        if deck.count > checked { parts.append("\(deck.count - checked) not checked") }
        return VStack(spacing: 14) {
            Image(systemName: missed.isEmpty ? "checkmark.seal.fill" : "arrow.triangle.2.circlepath")
                .font(.system(size: 44))
                .foregroundStyle(missed.isEmpty ? .green : tint)
                .accessibilityHidden(true)
            Text(deck.count == 1 ? "You went through the question" : "You went through all \(deck.count) questions")
                .font(.sTitle2)
            Text(parts.joined(separator: " · ") + " on the first try")
                .font(.sBody)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            HStack(spacing: 12) {
                if !missed.isEmpty {
                    Button("Practice the \(missed.count) Missed") { restart(missed) }
                        .buttonStyle(.borderedProminent)
                        .tint(tint)
                }
                Button("Practice Again") { restart(items.map(\.n)) }
                Button("Done", action: done)
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .padding(.vertical, 24)
        .card(radius: 22)
    }

    // MARK: Answering

    private var springy: Animation? { reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86) }

    /// A question coming in from the side it is gone to, the one before going the other way; under Reduce Motion a fade.
    private var slide: AnyTransition {
        if reduceMotion { return .opacity }
        let edge = 36.0
        return .asymmetric(insertion: .offset(x: forward ? edge : -edge).combined(with: .opacity),
                           removal: .offset(x: forward ? -edge : edge).combined(with: .opacity))
    }

    private func choose(_ r: QuizFeedback.Row, _ id: String, multi: Bool) {
        var a = answer(r)
        guard a.checked == nil else { return }
        if multi {
            var on = Set(QuizFeedback.Practice.ids(a.values.first ?? ""))
            if on.contains(id) { on.remove(id) } else { on.insert(id) }
            let order = r.practice?.slots.first?.choices?.map(\.id) ?? []
            a.values = [order.filter { on.contains($0) }.joined(separator: ",")]
            answers[r.n] = a
        } else {
            a.values = [id]
            answers[r.n] = a
            check(r) // (one pick, checked as it is made)
        }
    }

    private func check(_ r: QuizFeedback.Row) {
        guard let p = r.practice, ready(r) else { return }
        var a = answer(r)
        guard a.checked == nil else { return }
        let c = p.check(a.values)
        withAnimation(reduceMotion ? nil : Motion.snappy) {
            a.checked = c
            if a.first == nil { a.first = c.result }
            answers[r.n] = a
        }
    }

    private func tryAgain(_ r: QuizFeedback.Row) {
        var a = answer(r)
        withAnimation(reduceMotion ? nil : Motion.snappy) {
            a.checked = nil
            a.shown = false
            if r.practice?.kind == "choice" { a.values = [""] }
            answers[r.n] = a
        }
    }

    private func showAnswer(_ r: QuizFeedback.Row) {
        var a = answer(r)
        withAnimation(reduceMotion ? nil : Motion.snappy) {
            a.shown = true
            answers[r.n] = a
        }
    }

    private func step(_ d: Int) {
        guard !finished, !deck.isEmpty else { return }
        let to = at + d
        if to >= deck.count {
            withAnimation(springy) { finished = true }
            return
        }
        guard to >= 0 else { return }
        show(to)
    }

    private func show(_ i: Int) {
        forward = i >= at
        withAnimation(springy) {
            finished = false
            at = i
        }
    }

    /// A fresh round over `list`: every answer and every mark of it put back to nothing.
    private func restart(_ list: [Int]) {
        forward = true
        withAnimation(springy) {
            for n in list { answers[n] = nil }
            let ordered = items.map(\.n).filter { list.contains($0) }
            deck = shuffled ? ordered.shuffled() : ordered
            at = 0
            finished = false
        }
    }

    private func setShuffled(_ on: Bool) {
        shuffled = on
        let kept = items.map(\.n).filter { deck.contains($0) }
        forward = true
        withAnimation(springy) {
            deck = on ? kept.shuffled() : kept
            at = 0
            finished = false
        }
    }

    /// The screenshot suite (-SimplQuizPractice checked): the first question answered with an option the feedback
    /// knows is wrong, and its right answer shown, a moment after it shows.
    private func answerForShot() {
        guard UserDefaults.standard.string(forKey: "SimplQuizPractice") == "checked" else { return }
        Shot.began()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if let r = current, let s = r.practice?.slots.first, r.practice?.kind == "choice",
               let wrong = s.choices?.first(where: { c in (s.marks.first(where: { $0.id == c.id })?.mark ?? s.others) == "wrong" }) {
                choose(r, wrong.id, multi: false)
                showAnswer(r)
                NSLog("[Simpl] practice: question %d checked (%@)", r.n, answers[r.n]?.checked?.result ?? "not checked")
            } else {
                NSLog("[Simpl] practice: no option known to be wrong on the first question")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { Shot.ended() }
        }
    }
}

/// A mark: a tick (right), a cross (wrong), a dash (partly right), a question mark (can't tell), on a wash of its colour.
private struct PracticeMark: View {
    let mark: String
    let size: CGFloat

    static func ink(_ m: String) -> Color {
        switch m {
        case "right": return .green
        case "wrong": return .red
        case "partial": return .orange
        default: return .secondary
        }
    }

    var body: some View {
        let symbol = mark == "right" ? "checkmark" : (mark == "wrong" ? "xmark" : (mark == "partial" ? "minus" : "questionmark"))
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundStyle(Self.ink(mark))
            .frame(width: size, height: size)
            .background(Self.ink(mark).opacity(0.16), in: Circle())
            .accessibilityHidden(true)
    }
}

/// An option's radio or box: empty, or filled with the colour once picked.
private struct PracticeTick: View {
    let on: Bool
    let box: Bool
    let tint: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: box ? 5 : 9, style: .continuous)
        ZStack {
            shape.fill(on ? tint : Color(nsColor: .controlBackgroundColor))
            shape.strokeBorder(on ? tint : Color.secondary.opacity(0.55), lineWidth: 1)
            if on {
                if box {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                } else {
                    Circle().fill(Color.white).frame(width: 7, height: 7)
                }
            }
        }
        .frame(width: 18, height: 18)
        .animation(Motion.snappy, value: on)
        .accessibilityHidden(true)
    }
}

/// An option's row as a button: a hairline at rest, a soft wash under the pointer; picked, the colour's wash; once
/// checked, the mark's colour (a dashed edge where it can't be told); the right answer pointed out, a green edge.
private struct PracticeOptionStyle: ButtonStyle {
    let state: String?
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        PracticeOptionBody(configuration: configuration, state: state, tint: tint)
    }
}

private struct PracticeOptionBody: View {
    let configuration: ButtonStyleConfiguration
    let state: String?
    let tint: Color
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    private var color: Color? {
        switch state {
        case "right", "answer": return .green
        case "wrong": return .red
        case "partial": return .orange
        case "picked": return tint
        case "unknown": return .secondary
        default: return nil
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let fill: Color = {
            if let c = color, state != "answer" { return c.opacity(configuration.isPressed ? 0.2 : 0.12) }
            if configuration.isPressed { return Color.primary.opacity(0.08) }
            return Color.primary.opacity(hover && enabled ? 0.045 : 0)
        }()
        configuration.label
            .background(shape.fill(fill))
            .overlay(
                shape.strokeBorder(color?.opacity(0.65) ?? Color.secondary.opacity(0.22),
                                   style: StrokeStyle(lineWidth: state == "answer" ? 2 : 1, dash: state == "unknown" ? [5, 4] : []))
            )
            .contentShape(shape)
            .animation(Motion.hover, value: hover)
            .animation(Motion.snappy, value: state)
            .onHover { hover = $0 }
    }
}
