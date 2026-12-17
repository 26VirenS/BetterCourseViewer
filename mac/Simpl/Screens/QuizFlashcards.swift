import SwiftUI

// (1.4.14) Flashcards from a finished attempt's feedback (QuizFeedbackPane's Flashcards button): a card for each
// question whose answer the quiz shows — the question on its front; on its back the correct answer, and the worked
// solution where there is one. The cards are made from the feedback on the screen and held only by it, in memory: they
// are never written anywhere (no defaults, nothing kept, nothing sent), and they are gone once the screen closes.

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

/// The flashcards: one card at a time — a click or Space turns it over, ← and → go between them, and once its answer
/// shows, Got It or Still Learning goes on to the next. At the end, how it went, and the ones still being learned
/// studied again. Shuffle deals them in another order. Every bit of it lives in this view's own state.
struct QuizFlashcardsView: View {
    let cards: [QuizFlashcard]
    /// What the cards were made from ("All", "To Review", "Correct").
    let from: String
    let tint: Color
    /// A question's tile pressed in the column at the side: its card shown.
    @Binding var goTo: Int?
    let done: () -> Void

    @State private var deck: [QuizFlashcard] = []
    @State private var at = 0
    @State private var flipped = false
    @State private var forward = true
    @State private var got: Set<Int> = []
    @State private var learning: Set<Int> = []
    @State private var finished = false
    @State private var shuffled = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var card: QuizFlashcard? { deck.indices.contains(at) ? deck[at] : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            progress
            if finished {
                summary
                    .transition(.opacity)
            } else if let c = card {
                cardView(c)
                    .id(c.id)
                    .transition(slide)
                controls
            }
            if finished { Spacer(minLength: 0) }
            Label("Made from this attempt's feedback, only while it is open. Nothing is saved.", systemImage: "lock")
                .font(.sFootnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 860, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.space) { flip(); return .handled }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onAppear {
            deck = cards
            focused = true
            // (how many, never what: the cards' words go nowhere)
            if OpenClock.verbose { NSLog("[Simpl] flashcards: %d card(s) dealt", cards.count) }
            showForShot()
        }
        .onChange(of: goTo) { _, n in
            guard let n else { return }
            goTo = nil
            if let i = deck.firstIndex(where: { $0.id == n }) {
                show(i)
            } else if let c = cards.first(where: { $0.id == n }) {
                // (a card the deck being studied again left out: put back in where it goes)
                deck.append(c)
                show(deck.count - 1)
            }
        }
    }

    // MARK: The head

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Flashcards")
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
            .help(shuffled ? "Put the cards back in order" : "Deal the cards in another order")
            Button("Done", action: done)
                .help("Back to the feedback")
        }
        .controlSize(.large)
    }

    private var countLine: String {
        let only = from == "All" ? "" : " · \(from) only"
        if finished { return "\(deck.count) \(deck.count == 1 ? "card" : "cards")\(only)" }
        var line = "Card \(at + 1) of \(deck.count)\(only)"
        if !got.isEmpty || !learning.isEmpty { line += " · \(got.count) got it · \(learning.count) still learning" }
        return line
    }

    /// How far through the deck: a thin bar in the course's colour.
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
        .accessibilityValue(finished ? "Finished" : "Card \(at + 1) of \(deck.count)")
    }

    // MARK: The card

    private func cardView(_ c: QuizFlashcard) -> some View {
        ZStack {
            // (the card itself turns over, half a turn, and back; its faces fade out and in as it does, the one going
            //  quickly, the one coming once it is past its edge)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.green.opacity(flipped ? 0.07 : 0)))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(flipped ? Color.green.opacity(0.45) : Color.secondary.opacity(0.25), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.1), radius: 14, y: 6)
                .rotation3DEffect(.degrees(flipped && !reduceMotion ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
            if flipped {
                back(c)
                    .transition(faceChange)
            } else {
                front(c)
                    .transition(faceChange)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture { flip() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(flipped ? "Answer to question \(c.row.n)" : "Question \(c.row.n)")
        .accessibilityHint(flipped ? "Turns the card back to the question" : "Turns the card over to its answer")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { flip() }
    }

    private func front(_ c: QuizFlashcard) -> some View {
        face {
            HStack(alignment: .firstTextBaseline) {
                Text("Question \(c.row.n)")
                    .font(.sHeadline)
                    .foregroundStyle(.secondary)
                Spacer()
                verdict(c.row)
            }
            ScrollView {
                RichText(html: c.row.html, size: 18)
                    .allowsHitTesting(false)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
            Text("Click the card or press Space to see the answer")
                .font(.sFootnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func back(_ c: QuizFlashcard) -> some View {
        face {
            HStack(alignment: .firstTextBaseline) {
                Label("Answer", systemImage: "checkmark.circle.fill")
                    .font(.sHeadline)
                    .foregroundStyle(.green)
                Spacer()
                Text("Question \(c.row.n)")
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let a = c.answer { answer(a) }
                    if let s = c.row.solution { solution(s) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
        }
    }

    private func face<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14, content: content)
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func verdict(_ r: QuizFeedback.Row) -> some View {
        let ink: Color = r.verdict == "right" ? .green : (r.verdict == "wrong" ? .red : (r.verdict == "partial" ? .orange : .secondary))
        return Text(r.verdictText)
            .font(.sCaption.weight(.semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(ink.opacity(0.13), in: Capsule())
    }

    @ViewBuilder
    private func answer(_ a: QuizFlashcard.Answer) -> some View {
        switch a {
        case .parts(let parts):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                    if !p.text.isEmpty {
                        Text(p.text)
                            .font(.sTitle3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        RichText(html: p.html, size: 17)
                            .allowsHitTesting(false)
                    }
                }
            }
        case .options(let opts):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(opts) { o in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(o.letter)
                            .font(.sCallout.weight(.bold))
                            .foregroundStyle(.green)
                            .frame(width: 22, alignment: .leading)
                        QuizOptionText(text: o.text, html: o.html)
                    }
                }
            }
        case .pairs(let pairs):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(pairs.enumerated()), id: \.offset) { k, p in
                    if k > 0 { Divider() }
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(p.left)
                            .font(.sBody.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.right")
                            .font(.sCallout.weight(.bold))
                            .foregroundStyle(.green)
                            .accessibilityHidden(true)
                        Text(p.right)
                            .font(.sBody)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 9)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func solution(_ s: QuizFeedback.Solution) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Worked Solution", systemImage: "lightbulb")
                .font(.sHeadline)
            if !s.html.isEmpty {
                RichText(html: s.html, size: 15)
                    .allowsHitTesting(false)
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

    // MARK: The buttons under the card

    private var controls: some View {
        HStack(spacing: 12) {
            Button { step(-1) } label: {
                Label("Previous", systemImage: "chevron.left")
            }
            .disabled(at == 0)
            .help("The card before (←)")
            Spacer(minLength: 12)
            if flipped {
                Button { mark(false) } label: {
                    Label("Still Learning", systemImage: "arrow.counterclockwise")
                }
                .tint(.orange)
                .help("Study this one again at the end")
                Button { mark(true) } label: {
                    Label("Got It", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .help("Go on to the next card")
            } else {
                Button("Show Answer") { flip() }
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                    .help("Turn the card over (Space)")
            }
            Spacer(minLength: 12)
            Button { step(1) } label: {
                HStack(spacing: 6) {
                    Text(at == deck.count - 1 ? "Finish" : "Next")
                    Image(systemName: "chevron.right")
                }
            }
            .help("The next card (→)")
        }
        .controlSize(.large)
    }

    // MARK: The end

    private var summary: some View {
        VStack(spacing: 14) {
            Image(systemName: learning.isEmpty ? "checkmark.seal.fill" : "rectangle.on.rectangle.angled")
                .font(.system(size: 44))
                .foregroundStyle(learning.isEmpty ? .green : tint)
                .accessibilityHidden(true)
            Text(deck.count == 1 ? "You went through the card" : "You went through all \(deck.count) cards")
                .font(.sTitle2)
            Text("\(got.count) got it · \(learning.count) still learning · \(max(0, deck.count - got.count - learning.count)) not marked")
                .font(.sBody)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            HStack(spacing: 12) {
                if !learning.isEmpty {
                    Button("Study \(learning.count) Again") { studyAgain() }
                        .buttonStyle(.borderedProminent)
                        .tint(tint)
                }
                Button("Start Over") { startOver() }
                Button("Done", action: done)
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .padding(.vertical, 24)
        .card(radius: 22)
    }

    // MARK: Moving

    private var springy: Animation? { reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86) }

    /// A card coming in from the side it is gone to, the one before going the other way; under Reduce Motion a fade.
    private var slide: AnyTransition {
        if reduceMotion { return .opacity }
        let edge = 36.0
        return .asymmetric(insertion: .offset(x: forward ? edge : -edge).combined(with: .opacity),
                           removal: .offset(x: forward ? -edge : edge).combined(with: .opacity))
    }

    /// A face of the card: the one going fades at once, the one coming once the card is past its edge.
    private var faceChange: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.16)),
                           removal: .opacity.animation(.easeOut(duration: 0.1)))
    }

    private func flip() {
        guard !finished, card != nil else { return }
        withAnimation(springy) { flipped.toggle() }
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
            flipped = false
        }
    }

    private func mark(_ knew: Bool) {
        guard let c = card else { return }
        if knew {
            got.insert(c.id)
            learning.remove(c.id)
        } else {
            learning.insert(c.id)
            got.remove(c.id)
        }
        step(1)
    }

    private func setShuffled(_ on: Bool) {
        shuffled = on
        let ids = Set(deck.map(\.id))
        let kept = cards.filter { ids.contains($0.id) }
        forward = true
        withAnimation(springy) {
            deck = on ? kept.shuffled() : kept
            at = 0
            flipped = false
            finished = false
        }
    }

    private func studyAgain() {
        let again = cards.filter { learning.contains($0.id) }
        forward = true
        withAnimation(springy) {
            deck = shuffled ? again.shuffled() : again
            got = []
            learning = []
            at = 0
            flipped = false
            finished = false
        }
    }

    private func startOver() {
        forward = true
        withAnimation(springy) {
            deck = shuffled ? cards.shuffled() : cards
            got = []
            learning = []
            at = 0
            flipped = false
            finished = false
        }
    }

    /// The screenshot suite (-SimplQuizFlashcards back): the first card turned over a moment after it shows.
    private func showForShot() {
        guard UserDefaults.standard.string(forKey: "SimplQuizFlashcards") == "back" else { return }
        Shot.began()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            flip()
            NSLog("[Simpl] flashcards: the first card turned over (%@)", flipped ? "its answer" : "its question")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { Shot.ended() }
        }
    }
}
