import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A Classic Quiz taken in the app, over everything else: the intro (its rules, the access code, Begin), the
/// attempt one question at a time (a numbered strip to move between them, flags, the clock, every kind of
/// question answered in place), the review before handing in, the receipt, and the feedback on a finished
/// attempt. Answers save as they are given; nothing is handed in unless the student says so.
struct QuizScreen: View {
    let launch: QuizLaunch
    @EnvironmentObject private var engine: Engine
    @Environment(\.dismiss) private var dismiss
    @StateObject private var run: QuizRun
    @State private var confirmLeave = false
    @State private var confirmSubmit = false
    @State private var instructions = false
    @State private var now = Date()
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(launch: QuizLaunch) {
        self.launch = launch
        _run = StateObject(wrappedValue: QuizRun(course: launch.course, quiz: launch.quiz))
    }

    private var tint: Color { Color(hex: run.attempt?.color ?? run.intro?.color ?? "#0a84ff") }
    private var inAttempt: Bool { [.taking, .review, .submitting].contains(run.stage) }

    var body: some View {
        NavigationStack {
            content
                .animation(.spring(duration: 0.45, bounce: 0.1), value: run.stage == .review || run.stage == .submitting) // (the last question pulled up: the review rises in)
                .animation(.easeOut(duration: 0.25), value: run.stage) // (every other step — the intro, starting, the attempt, the receipt, the feedback — crossfades, never cuts)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .overlay(alignment: .top) {
                    banner.animation(.spring(response: 0.4, dampingFraction: 0.85), value: run.banner) // (outside the if: it plays on the way in and out)
                }
        }
        .tint(tint)
        .task {
            run.engine = engine
            await run.loadIntro()
            if launch.feedback, let last = run.intro?.last, last.feedback {
                await run.openFeedback(last.attempt)
            } else if launch.begin, run.intro?.canStart == true, run.intro?.needsCode != true {
                await run.begin()
                if let k = launch.startAt { await run.go(to: k) }
                if launch.review { await run.toReview() }
            }
        }
        .onReceive(clock) { t in
            now = t
            run.checkClock(t)
        }
        .confirmationDialog("Leave the quiz?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Save and Exit") {
                Task {
                    await run.flush()
                    dismiss()
                }
            }
            Button("Keep Working", role: .cancel) {}
        } message: {
            Text("Every answer is saved with Canvas. The attempt stays open — come back to it from the quiz\(run.attempt?.timed == true ? "; the clock keeps running" : "").")
        }
        .alert("Submit this attempt?", isPresented: $confirmSubmit) {
            Button("Submit") { Task { await run.submit() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            let blank = run.questions.count - run.answeredCount
            Text(blank > 0 ? "\(blank) \(blank == 1 ? "question is" : "questions are") still blank. Submitting ends the attempt; blank questions are graded as incorrect." : "Submitting ends the attempt.")
        }
        .alert("Some answers were not kept", isPresented: Binding(get: { !run.missing.isEmpty }, set: { if !$0 { run.missing = [] } })) {
            Button("Submit Anyway", role: .destructive) {
                run.missing = []
                Task { await run.submit(force: true) }
            }
            Button("Go Back", role: .cancel) { run.missing = [] }
        } message: {
            Text("Canvas did not keep your \(run.missing.count == 1 ? "answer" : "answers") to \(run.missing.map { "question \($0)" }.joined(separator: ", ")). Go back to answer \(run.missing.count == 1 ? "it" : "them") again, or submit as it is.")
        }
        .alert("Access Code", isPresented: $run.askCode) {
            TextField("Access code", text: $run.code)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save Answer") { Task { await run.codeGiven() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Canvas wants the quiz’s access code to save your answers. It stays with this attempt.")
        }
        .alert("Time is up", isPresented: $run.timeUp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Canvas closes the attempt at the time limit. Check your answers and submit.")
        }
        .sheet(isPresented: $instructions) {
            QuizInstructions(title: run.attempt?.title ?? run.intro?.title ?? "Quiz", html: run.attempt?.html ?? run.intro?.html ?? "")
                .environmentObject(engine)
        }
        .onDisappear { if run.submitted { engine.changed() } }
    }

    private var title: String {
        switch run.stage {
        case .review, .submitting: return "Review"
        case .feedback: return "Feedback"
        default: return run.attempt?.title ?? run.intro?.title ?? launch.title
        }
    }

    @ViewBuilder
    private var content: some View {
        switch run.stage {
        case .intro:
            if let i = run.intro { QuizIntroView(run: run, intro: i, tint: tint) } else { LoadState(error: run.introError) { Task { await run.loadIntro() } } }
        case .starting:
            ProgressView(run.intro?.begin.hasPrefix("Continue") == true ? "Resuming your attempt…" : "Starting your attempt…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .taking:
            QuizTakeView(run: run, tint: tint)
                .transition(.opacity)
        case .review, .submitting:
            QuizReviewView(run: run, tint: tint, held: {
                // the pull-and-hold's end: a blank question is asked about first, otherwise it is handed in
                if run.answeredCount < run.questions.count { confirmSubmit = true } else { Task { await run.submit() } }
            })
            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
        case .receipt:
            QuizReceiptView(run: run, tint: tint) { dismiss() }
        case .feedback:
            QuizFeedbackView(run: run, tint: tint)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if run.stage == .feedback {
                Button { run.leaveFeedback() } label: { Image(systemName: "chevron.backward") }
                    .accessibilityLabel("Back")
            } else {
                Button {
                    if inAttempt { confirmLeave = true } else { dismiss() }
                } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel(inAttempt ? "Save and Exit" : "Close")
            }
        }
        if inAttempt {
            ToolbarItem(placement: .principal) { timer }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { instructions = true } label: { Label("Instructions", systemImage: "book") }
                    if run.stage == .taking {
                        Button { Task { await run.toReview() } } label: { Label("Review Answers", systemImage: "list.bullet.rectangle") }
                    }
                    Button { openCanvas(run.attempt?.takeUrl) } label: { Label("Canvas’s Quiz Page", systemImage: "globe") }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
    }

    /// Time left on a timed attempt (red in its last five minutes), or the time taken so far.
    @ViewBuilder
    private var timer: some View {
        let left = run.remaining(at: now)
        let shown = left ?? run.elapsed(at: now)
        if let shown {
            let low = (left ?? .infinity) < 300
            Label(QuizTime.clock(shown), systemImage: left != nil ? "timer" : "clock")
                .labelStyle(.titleAndIcon) // (a bar's own style draws a label as its icon alone: the time is the point)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(low ? Color.red : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background((low ? Color.red.opacity(0.14) : Color(.tertiarySystemFill)), in: Capsule())
                .accessibilityLabel(left != nil ? "\(QuizTime.clock(shown)) left" : "\(QuizTime.clock(shown)) so far")
        } else {
            Text(run.attempt?.title ?? "").font(.headline).lineLimit(1)
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let b = run.banner {
            Label(b.text, systemImage: b.error ? "exclamationmark.triangle.fill" : "clock.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(b.error ? Color.white : Color.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(b.error ? AnyShapeStyle(Color.red) : AnyShapeStyle(.regularMaterial), in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { run.banner = nil }
        }
    }

    /// Canvas's own quiz page, in the app's web screen (the attempt as it stands; nothing restarts).
    private func openCanvas(_ url: String?) {
        guard let url else { return }
        Task {
            await run.flush()
            dismiss()
            engine.openWebScreen(url, title: run.attempt?.title ?? launch.title)
        }
    }
}

// MARK: - Intro

private struct QuizIntroView: View {
    @ObservedObject var run: QuizRun
    let intro: QuizIntro
    let tint: Color
    @EnvironmentObject private var engine: Engine
    @FocusState private var codeFocused: Bool

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        IconTile(symbol: "checklist", color: tint, size: 26)
                        Text(intro.context ?? "Quiz").font(.subheadline.weight(.semibold)).foregroundStyle(tint).lineLimit(1)
                    }
                    Text(intro.title).font(.title2.weight(.bold))
                    Text(intro.facts.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                    if let note = intro.note, !note.isEmpty {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            if !intro.html.isEmpty {
                Section("Before You Start") { RichText(html: intro.html).padding(.vertical, 4) }
            }
            Section {
                ForEach(intro.rules, id: \.self) { r in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: r.symbol).foregroundStyle(QuizIntroView.tone(r.tint)).frame(width: 22).accessibilityHidden(true)
                        Text(r.text).font(.subheadline)
                    }
                    .padding(.vertical, 2)
                }
            }
            if intro.needsCode {
                Section {
                    TextField("Access code", text: $run.code)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($codeFocused)
                        .submitLabel(.go)
                        .onSubmit { Task { await run.begin() } }
                } header: {
                    Text("Access Code")
                } footer: {
                    Text("Your instructor gives the code. It stays with this attempt.")
                }
            }
            if let why = run.refused {
                Section { Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
            }
            if let lock = intro.lockText, !lock.isEmpty {
                Section { Label(lock, systemImage: "lock.fill").foregroundStyle(.secondary) }
            }
            if let last = intro.last {
                Section("Your Last Attempt") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Attempt \(last.attempt)").font(.body.weight(.semibold))
                            if let s = last.score { Text(s).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
                            else if let why = last.why, !why.isEmpty { Text(why).font(.footnote).foregroundStyle(.secondary) }
                        }
                        Spacer()
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await run.loadIntro() }
        .safeAreaInset(edge: .bottom) { actions }
    }

    /// Just the buttons (1.4): an attempt under way, Continue; a finished one with its feedback and another
    /// attempt left, Take Quiz and See Feedback side by side; with none left, See Feedback alone.
    @ViewBuilder
    private var actions: some View {
        let feedback = intro.last?.feedback == true && !intro.begin.hasPrefix("Continue")
        ActionBar {
            if feedback && intro.canStart {
                ActionButton(title: codeMissing ? "Enter the Code" : (intro.survey ? "Take Survey" : "Take Quiz"), tint: tint) { Task { await run.begin() } }
                    .disabled(codeMissing)
                ActionButton(title: "See Feedback", tint: tint, prominent: false) { openLastFeedback() }
            } else if feedback {
                ActionButton(title: "See Feedback", symbol: "text.bubble.fill", tint: tint) { openLastFeedback() }
            } else {
                ActionButton(title: codeMissing && intro.canStart ? "Enter the Access Code" : intro.begin, tint: tint) { Task { await run.begin() } }
                    .disabled(!intro.canStart || codeMissing)
            }
        }
    }

    private func openLastFeedback() {
        guard let last = intro.last else { return }
        Task { await run.openFeedback(last.attempt) }
    }

    private var codeMissing: Bool { intro.needsCode && run.code.trimmingCharacters(in: .whitespaces).isEmpty }

    static func tone(_ t: String) -> Color {
        switch t {
        case "orange": return .orange
        case "green": return .green
        default: return .secondary
        }
    }
}

// MARK: - Taking

private struct QuizTakeView: View {
    @ObservedObject var run: QuizRun
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var advance: Task<Void, Never>?
    @State private var touching = false

    var body: some View {
        VStack(spacing: 0) {
            QuizStrip(run: run, tint: tint)
            Divider()
            ZStack {
                if let q = run.current {
                    page(q)
                        .id(q.id)
                        .transition(pageTransition)
                } else {
                    ContentUnavailableView("This quiz has no questions.", systemImage: "questionmark.circle")
                }
            }
            .clipped()
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.12), value: run.idx)
        }
        .safeAreaInset(edge: .bottom) { footer }
        .onDisappear { advance?.cancel() }
    }

    /// The page goes the way the student went: on, up and out with the next rising from below; back, the other way.
    private var pageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return run.forward
            ? .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity))
            : .asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .move(edge: .bottom).combined(with: .opacity))
    }

    /// What pulling up past the end of this question does: the next question, or — on the last — the review.
    private var up: PullEdges.Up {
        run.isLast
            ? .init(pull: "Pull up to review your answers", release: "Release to review your answers", symbol: "list.bullet.rectangle")
            : .init(pull: "Pull up for question \(nextNumber)", release: "Release for question \(nextNumber)", symbol: "arrow.up")
    }

    private func page(_ q: QuizQuestion) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                QuestionView(run: run, q: q, total: run.questions.count, tint: tint) { picked(q) }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                Label(up.pull, systemImage: run.isLast ? "list.bullet.rectangle" : "arrow.up")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 34)
                    .padding(.bottom, 28)
                    .accessibilityHidden(true)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .modifier(PullEdges(
            tint: tint,
            up: up,
            down: run.canGoBack ? PullEdges.Up(pull: "Pull down for question \(run.idx)", release: "Release for question \(run.idx)", symbol: "arrow.down") : nil,
            onUp: { if run.isLast { toReview() } else { next() } },
            onDown: back,
            touching: $touching
        ))
        .opacity(run.moving != nil ? 0.5 : 1)
        .animation(.easeOut(duration: 0.2), value: run.moving)
        .allowsHitTesting(run.moving == nil)
        .accessibilityAction(named: run.isLast ? "Review Answers" : "Next Question") { if run.isLast { toReview() } else { next() } }
        .accessibilityAction(named: "Previous Question") { if run.canGoBack { back() } }
    }

    private var nextNumber: Int { min(run.idx + 2, run.questions.count) }

    private func next() {
        advance?.cancel()
        Haptics.tap()
        Task { await run.next() }
    }

    private func back() {
        advance?.cancel()
        Haptics.tap()
        Task { await run.back() }
    }

    private func toReview() {
        advance?.cancel()
        Haptics.tap()
        Task { await run.toReview() }
    }

    /// One answer picked on a one-answer question: a beat to see it marked, then on to the next by itself.
    private func picked(_ q: QuizQuestion) {
        guard q.kind == "choice", !run.isLast else { return }
        advance?.cancel()
        advance = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled, run.current?.id == q.id, !touching else { return }
            await run.next()
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("\(run.answeredCount) of \(run.questions.count) answered")
                .contentTransition(.numericText(value: Double(run.answeredCount)))
                .animation(.snappy(duration: 0.25), value: run.answeredCount)
            if !run.saveWord.isEmpty { Text("· \(run.saveWord)") }
            Spacer()
            if run.moving != nil { ProgressView().controlSize(.small) }
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

/// Pulling a scroll view past either end to act (1.4): the scroll view's own rubber band is the resistance — the
/// finger travels two or three times as far as the page — and a badge rises from that edge with a ring filling to
/// the line. Let go past it: `onUp` / `onDown`. An `Up` that `hold`s acts only once the pull is held past the line
/// for `holdTime` (the ring fills a second time) — handing a quiz in.
struct PullEdges: ViewModifier {
    struct Up {
        var pull: String
        var release: String
        var symbol: String
        var hold = false
    }

    let tint: Color
    let up: Up?
    var down: Up? = nil
    let onUp: () -> Void
    var onDown: () -> Void = {}
    @Binding var touching: Bool
    @State private var pull = Pull()
    @State private var hold: CGFloat = 0
    @State private var holdTask: Task<Void, Never>?

    struct Pull: Equatable {
        var up: CGFloat = 0
        var down: CGFloat = 0
    }

    static let line: CGFloat = 54 // (1.8.1, build 55: 70 took too hard a pull)
    static let holdTime = 1.8 // (1.4.6: 0.9s, then 1.8s, then 2.4s; 1.8.1, build 55: 1.8s again — still a hold, never an accident, but not a wait)

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always)
            .onScrollGeometryChange(for: Pull.self) { g in
                let top = -g.contentInsets.top
                let bottom = max(top, g.contentSize.height - g.containerSize.height + g.contentInsets.bottom)
                return Pull(up: max(0, g.contentOffset.y - bottom), down: max(0, top - g.contentOffset.y))
            } action: { _, p in
                pulled(p)
            }
            .onScrollPhaseChange { old, new in
                if new == .interacting { touching = true }
                if old == .interacting && new != .interacting { released() }
            }
            .overlay(alignment: .bottom) {
                if let up, pull.up > 2 { badge(up, amount: pull.up, edge: .bottom) }
            }
            .overlay(alignment: .top) {
                if let down, pull.down > 2 { badge(down, amount: pull.down, edge: .top) }
            }
            .onDisappear { holdTask?.cancel() }
    }

    private func pulled(_ p: Pull) {
        let was = pull
        pull = p
        guard touching else { return }
        if let up, p.up >= Self.line && was.up < Self.line {
            Haptics.play(up.hold ? "medium" : "select")
            if up.hold { startHold() }
        } else if p.up < Self.line && was.up >= Self.line {
            cancelHold()
        }
        if down != nil && p.down >= Self.line && was.down < Self.line { Haptics.select() }
    }

    private func released() {
        touching = false
        let p = pull
        if let up, !up.hold, p.up >= Self.line { onUp() }
        else if down != nil, p.down >= Self.line { onDown() }
        cancelHold() // (a hold let go before it is done does nothing)
    }

    private func startHold() {
        guard holdTask == nil else { return }
        withAnimation(.linear(duration: Self.holdTime)) { hold = 1 }
        holdTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(Self.holdTime * 1_000_000_000))
            guard !Task.isCancelled else { return }
            holdTask = nil
            Haptics.success()
            onUp()
            withAnimation(.spring(duration: 0.3)) { hold = 0 }
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
        if hold > 0 { withAnimation(.spring(duration: 0.3, bounce: 0)) { hold = 0 } }
    }

    private func badge(_ u: Up, amount: CGFloat, edge: VerticalEdge) -> some View {
        let p = min(amount / Self.line, 1)
        let past = p >= 1
        let words = past ? (u.hold && hold >= 1 ? "Submitting…" : u.release) : u.pull
        return HStack(spacing: 10) {
            ZStack {
                Circle().stroke(tint.opacity(0.22), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: u.hold && past ? max(hold, 0.02) : p)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: u.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
                    .scaleEffect(past ? 1.15 : 1)
            }
            .frame(width: 26, height: 26)
            Text(words).font(.subheadline.weight(.semibold)).contentTransition(.opacity)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .modifier(GlassCapsule())
        .opacity(min(1, amount / 18))
        .scaleEffect(0.92 + 0.08 * p)
        .padding(edge == .bottom ? .bottom : .top, 10)
        .animation(.snappy(duration: 0.2), value: past)
        .allowsHitTesting(false)
    }
}

/// Every question as a numbered circle: answered (filled), flagged (an orange flag), the one on screen
/// (ringed), one that is sealed (no going back) dimmed. Pressing one goes to it.
private struct QuizStrip: View {
    @ObservedObject var run: QuizRun
    let tint: Color

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(run.questions.enumerated()), id: \.element.id) { k, q in
                        pill(q, k).id(k)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .onAppear { proxy.scrollTo(run.idx, anchor: .center) }
            .onChange(of: run.idx) { withAnimation { proxy.scrollTo(run.idx, anchor: .center) } }
        }
    }

    private func pill(_ q: QuizQuestion, _ k: Int) -> some View {
        let current = k == run.idx
        let sealed = run.attempt?.noBack == true && k < run.idx
        let done = q.isAnswered && q.kind != "info"
        return Button { Task { await run.go(to: k) } } label: {
            ZStack(alignment: .topTrailing) {
                Text("\(k + 1)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .frame(width: 36, height: 36)
                    .foregroundStyle(done ? Color.white : (current ? tint : Color.primary))
                    .background(Circle().fill(done ? tint : Color(.tertiarySystemFill)))
                    .overlay(Circle().strokeBorder(current ? (done ? Color.primary.opacity(0.6) : tint) : .clear, lineWidth: 2.5))
                if q.flagged {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(Circle().fill(.orange))
                        .offset(x: 4, y: -4)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
                if run.moving == k {
                    ProgressView().controlSize(.small).frame(width: 36, height: 36)
                }
            }
            .opacity(sealed ? 0.35 : 1)
        }
        .buttonStyle(.plain)
        .disabled(sealed || current || run.moving != nil)
        .accessibilityLabel("Question \(k + 1)\(done ? ", answered" : "")\(q.flagged ? ", flagged" : "")")
    }
}

/// One question: its number and points, the flag, its words (Canvas's own, pictures and formulas
/// included), and its answer in the shape its kind takes.
private struct QuestionView: View {
    @ObservedObject var run: QuizRun
    let q: QuizQuestion
    let total: Int
    let tint: Color
    /// One answer picked on a one-answer question (the page moves on by itself).
    var picked: () -> Void = {}
    @EnvironmentObject private var engine: Engine
    @State private var importing = false
    @State private var photos: [PhotosPickerItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Question \(q.n)").font(.title3.weight(.bold))
                    Text(ofLine).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if q.kind != "info" && q.kind != "pending" {
                    Button { Task { await run.flag(q.id) } } label: {
                        Label(q.flagged ? "Flagged" : "Flag", systemImage: q.flagged ? "flag.fill" : "flag")
                            .contentTransition(.symbolEffect(.replace))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(q.flagged ? Color.orange : Color.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background((q.flagged ? Color.orange.opacity(0.15) : Color(.tertiarySystemFill)), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(q.flagged ? "Flagged for review" : "Flag for review")
                }
            }
            if q.kind == "pending" {
                ProgressView("Loading the question…").frame(maxWidth: .infinity, minHeight: 120)
            } else {
                RichText(html: q.html)
                answer
                if !q.hint.isEmpty {
                    Label(q.hint, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var ofLine: String {
        guard let p = q.points else { return "of \(total)" }
        return "of \(total) · \(CourseGradesView.num(p)) \(p == 1 ? "point" : "points")"
    }

    @ViewBuilder
    private var answer: some View {
        switch q.kind {
        case "choice", "multi": options
        case "text": line(numeric: false)
        case "number": line(numeric: true)
        case "essay": essay
        case "match": matching
        case "drops", "blanks": blanks
        case "file": file
        case "info": EmptyView()
        default: elsewhere
        }
    }

    // a choice: one option (a circle) or several (a square), each a full-width row that marks itself as picked
    private var options: some View {
        let multi = q.kind == "multi"
        return VStack(spacing: 10) {
            ForEach(q.options) { o in
                let on = multi ? q.picks.contains(o.id) : q.pick == o.id
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        run.set(q.id) { x in
                            if multi {
                                if let i = x.picks.firstIndex(of: o.id) { x.picks.remove(at: i) } else { x.picks.append(o.id) }
                            } else {
                                x.pick = o.id
                            }
                        }
                    }
                    if !multi { picked() }
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        Group {
                            if multi {
                                Text(o.letter).frame(width: 30, height: 30).innerFill(on ? tint : Color(.tertiarySystemFill), radius: 8, minimum: 8)
                            } else {
                                Text(o.letter).frame(width: 30, height: 30).background(on ? tint : Color(.tertiarySystemFill), in: Circle())
                            }
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(on ? Color.white : Color.secondary)
                        OptionLabel(text: o.text, html: o.html)
                        Spacer(minLength: 0)
                        Image(systemName: on ? (multi ? "checkmark.square.fill" : "checkmark.circle.fill") : (multi ? "square" : "circle"))
                            .font(.title3)
                            .foregroundStyle(on ? tint : Color(.tertiaryLabel))
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.bounce, value: on)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .containerShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) // (the letter's square is concentric with the row)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(on ? tint.opacity(0.12) : Color(.secondarySystemBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? tint : .clear, lineWidth: 1.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            if multi { Text("Pick every answer that applies.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }

    private func line(numeric: Bool) -> some View {
        TextField(numeric ? "Number" : "Your answer", text: Binding(get: { q.text }, set: { v in run.set(q.id, typed: true) { $0.text = v } }))
            .keyboardType(numeric ? .numbersAndPunctuation : .default)
            .textInputAutocapitalization(numeric ? .never : .sentences)
            .autocorrectionDisabled(numeric)
            .font(.body.monospacedDigit())
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))
    }

    private var essay: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Your answer…", text: Binding(get: { q.text }, set: { v in run.set(q.id, typed: true) { $0.text = v } }), axis: .vertical)
                .lineLimit(8...30)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))
            Text("A blank line starts a new paragraph; lines starting with • or 1. become a list.").font(.caption).foregroundStyle(.secondary)
        }
    }

    // matching: each value with the list of matches beside it
    private var matching: some View {
        VStack(spacing: 10) {
            ForEach(q.options) { o in
                VStack(alignment: .leading, spacing: 8) {
                    OptionLabel(text: o.text, html: o.html)
                    Menu {
                        Button("None") { run.set(q.id) { $0.map[o.id] = nil } }
                        ForEach(q.matches) { m in
                            Button { run.set(q.id) { $0.map[o.id] = m.id } } label: {
                                if q.map[o.id] == m.id { Label(m.text, systemImage: "checkmark") } else { Text(m.text) }
                            }
                        }
                    } label: {
                        pickLabel(matchName(q.map[o.id]))
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemBackground)))
            }
        }
    }

    // one field per blank, numbered as its mark in the question's words: a list to pick from, or a line to type
    private var blanks: some View {
        VStack(spacing: 10) {
            ForEach(q.blanks) { b in
                HStack(spacing: 12) {
                    Text("\(b.n)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(tint)
                        .frame(minWidth: 28, minHeight: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.16)))
                    if q.kind == "drops" {
                        Menu {
                            Button("None") { run.set(q.id) { $0.map[b.id] = nil } }
                            ForEach(b.options) { c in
                                Button { run.set(q.id) { $0.map[b.id] = c.id } } label: {
                                    if q.map[b.id] == c.id { Label(c.text, systemImage: "checkmark") } else { Text(c.text) }
                                }
                            }
                        } label: {
                            pickLabel(choiceName(q.map[b.id], in: b), placeholder: "Select…") // (never the blank's own name: it is often its answer)
                        }
                    } else {
                        TextField("Your answer", text: Binding(get: { q.map[b.id] ?? "" }, set: { v in run.set(q.id, typed: true) { $0.map[b.id] = v } }))
                            .textInputAutocapitalization(.never)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.secondarySystemBackground)))
                    }
                }
            }
        }
    }

    private func matchName(_ id: String?) -> String? {
        guard let id else { return nil }
        return q.matches.first(where: { $0.id == id })?.text
    }

    private func choiceName(_ id: String?, in b: QuizQuestion.Blank) -> String? {
        guard let id else { return nil }
        return b.options.first(where: { $0.id == id })?.text
    }

    private func pickLabel(_ chosen: String?, placeholder: String = "Choose…") -> some View {
        HStack {
            Text(chosen ?? placeholder)
                .foregroundStyle(chosen == nil ? Color.secondary : Color.primary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(chosen == nil ? Color(.tertiarySystemFill) : tint.opacity(0.12)))
    }

    // a file: chosen from Files or Photos, uploaded to the student's own quiz files, replaced or removed
    private var file: some View {
        VStack(alignment: .leading, spacing: 10) {
            if run.uploading == q.id {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Uploading…").foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))
            } else if let f = q.files.first {
                HStack(spacing: 10) {
                    Image(systemName: "doc.fill").foregroundStyle(tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.name).lineLimit(1)
                        Text("Handed in with this attempt when you submit.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove", role: .destructive) { run.set(q.id) { $0.files = [] } }
                        .buttonStyle(.borderless)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))
            }
            HStack(spacing: 10) {
                Button { importing = true } label: {
                    Label(q.files.isEmpty ? "Choose File" : "Replace", systemImage: "folder").frame(maxWidth: .infinity, minHeight: 40)
                }
                .glassButton()
                PhotosPicker(selection: $photos, maxSelectionCount: 1, matching: .any(of: [.images, .videos])) {
                    Label("Photo", systemImage: "photo").frame(maxWidth: .infinity, minHeight: 40)
                }
                .glassButton()
            }
            .disabled(run.uploading != nil)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let u = urls.first else { return }
            // (build 56) read through the file's coordinator, which brings a sheet that is only in OneDrive or iCloud
            // down first (PickedFile.read)
            Task {
                guard let picked = await PickedFile.read(u) else {
                    run.say("\(u.lastPathComponent) could not be read. If it is in OneDrive or iCloud, open it there once, then choose it again.", error: true)
                    return
                }
                await run.upload(q.id, picked)
            }
        }
        .onChange(of: photos) {
            guard let item = photos.first else { return }
            photos = []
            Task {
                guard let d = try? await item.loadTransferable(type: Data.self) else { run.say("The photo could not be read.", error: true); return }
                let ut = item.supportedContentTypes.first(where: { $0.preferredFilenameExtension != nil }) ?? .jpeg
                await run.upload(q.id, PickedFile(name: "Photo.\(ut.preferredFilenameExtension ?? "jpg")", type: ut.preferredMIMEType ?? "image/jpeg", data: d))
            }
        }
    }

    // a kind Canvas adds that the app does not know yet: Canvas's own page answers it, on the same attempt
    private var elsewhere: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("This kind of question is answered on Canvas’s quiz page. Your other answers are already saved there.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button {
                Task {
                    await run.flush()
                    engine.openWebScreen(run.attempt?.takeUrl ?? "", title: run.attempt?.title ?? "Quiz") // (it closes the quiz first)
                }
            } label: {
                Label("Answer on Canvas", systemImage: "globe").frame(maxWidth: .infinity, minHeight: 44)
            }
            .glassProminentButton()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemBackground)))
    }
}

/// An option's words, or Canvas's own content where it has none (a formula is an equation picture): a press
/// on it is the row's.
private struct OptionLabel: View {
    let text: String
    let html: String

    var body: some View {
        if !html.isEmpty && (text.isEmpty || html.contains("<img")) {
            RichText(html: html).allowsHitTesting(false)
        } else {
            Text(text.isEmpty ? "—" : text).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Review

private struct QuizReviewView: View {
    @ObservedObject var run: QuizRun
    let tint: Color
    /// Pulled up and held at the foot of the list, the only way to hand it in (1.4.6: no buttons): the hold was
    /// the asking (a blank question is still raised). A question is changed by tapping it.
    let held: () -> Void
    @State private var touching = false

    var body: some View {
        let blank = run.questions.count - run.answeredCount
        let noBack = run.attempt?.noBack == true
        List {
            Section {
                ForEach(Array(run.questions.enumerated()), id: \.element.id) { k, q in
                    Button { Task { await run.keepWorking(at: k) } } label: { row(q) }
                        .buttonStyle(.plain)
                        .disabled(noBack)
                }
            } header: {
                Text("\(run.answeredCount) of \(run.questions.count) answered · \(blank == 0 ? "nothing left blank" : "\(blank) left blank")")
            } footer: {
                Text(noBack ? "This quiz seals each question once you leave it." : "Tap a question to change it. Submitting ends the attempt; blank questions are graded as incorrect.")
            }
            Section {
                Group {
                    if run.stage == .submitting {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Submitting…")
                        }
                    } else {
                        Label("Pull up and hold to submit", systemImage: "paperplane")
                    }
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .accessibilityHidden(run.stage != .submitting)
            }
        }
        .listStyle(.insetGrouped)
        .modifier(PullEdges(
            tint: tint,
            up: run.stage == .submitting ? nil : PullEdges.Up(pull: "Pull up and hold to submit", release: "Keep holding to submit", symbol: "paperplane.fill", hold: true),
            onUp: held,
            touching: $touching
        ))
        .accessibilityAction(named: "Submit Quiz") { if run.stage != .submitting { held() } } // (VoiceOver cannot pull and hold)
    }

    private func row(_ q: QuizQuestion) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(q.n)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .frame(width: 30, height: 30)
                .foregroundStyle(q.isAnswered ? Color.white : Color.secondary)
                .background(Circle().fill(q.isAnswered ? tint : Color(.tertiarySystemFill)))
            VStack(alignment: .leading, spacing: 3) {
                Text(q.plain).font(.subheadline).lineLimit(2)
                if q.kind == "info" {
                    Text("Information only").font(.footnote).foregroundStyle(.secondary)
                } else if let s = q.summary {
                    Text(s).font(.footnote.weight(.medium)).foregroundStyle(tint).lineLimit(2)
                } else {
                    Text("Not answered").font(.footnote.weight(.semibold)).foregroundStyle(.red)
                }
            }
            .separatorAtText()
            Spacer(minLength: 4)
            if q.flagged { Image(systemName: "flag.fill").foregroundStyle(.orange).font(.footnote) }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Receipt

private struct QuizReceiptView: View {
    @ObservedObject var run: QuizRun
    let tint: Color
    let done: () -> Void
    /// Up: the tick bounces and the rest arrives after it, once (the app's one moment of handing in).
    @State private var shown = false

    var body: some View {
        let r = run.receipt
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce, value: shown)
                    .arrive(0, shown)
                    .padding(.top, 28)
                Text(r?.title ?? "Attempt Submitted").font(.title.weight(.bold))
                    .arrive(1, shown)
                if let lead = r?.lead, !lead.isEmpty {
                    Text(lead).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 12)
                        .arrive(2, shown)
                }
                VStack(spacing: 0) {
                    fact("Questions answered", r?.answered ?? "")
                    if let s = r?.score {
                        Divider().padding(.leading, 16)
                        fact("Score", s)
                    }
                    if let t = r?.takingPart {
                        Divider().padding(.leading, 16)
                        fact("For taking part", t)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemBackground)))
                .arrive(3, shown)
            }
            .padding(.horizontal, 20)
        }
        .onAppear { shown = true }
        .safeAreaInset(edge: .bottom) {
            ActionBar {
                ActionButton(title: "Done", tint: tint, prominent: r?.feedback != true, action: done)
                if r?.feedback == true {
                    ActionButton(title: "See Feedback", tint: tint) { Task { await run.openFeedback(r?.attempt) } }
                }
            }
        }
    }

    private func fact(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).font(.body.weight(.semibold).monospacedDigit())
        }
        .padding(16)
    }
}

// MARK: - Feedback

/// A finished attempt question by question: the score as a ring, a filter (all, to review, correct), the
/// instructor's comments, and each question with what you answered, the correct answer where the quiz shows
/// it, every option, and the worked solution.
private struct QuizFeedbackView: View {
    @ObservedObject var run: QuizRun
    let tint: Color
    @State private var filter = 0
    /// (build 87) Practice This Quiz, in place of the list: every question asked again, right or wrong, each checked as
    /// it is answered. The answers are this screen's alone: never written anywhere, gone when it closes. (The screenshots
    /// open it with -SimplQuizPractice front|checked; that is read, never written.)
    @State private var practising = UserDefaults.standard.string(forKey: "SimplQuizPractice") != nil

    /// The questions there are to practise: every one the engine read for it, whatever the filter shows.
    private func practiceCount(_ fb: QuizFeedback) -> Int { (fb.rows ?? []).filter { $0.practice != nil }.count }

    private func passes(_ r: QuizFeedback.Row) -> Bool {
        filter == 0 || (filter == 1 && (r.verdict == "wrong" || r.verdict == "partial")) || (filter == 2 && r.verdict == "right")
    }

    var body: some View {
        if let fb = run.feedback {
            if let why = fb.hidden {
                ContentUnavailableView {
                    Label("Results not released", systemImage: "eye.slash")
                } description: {
                    Text(why)
                }
            } else if practising, practiceCount(fb) > 0 {
                PhonePractice(rows: fb.rows ?? [], tint: tint) {
                    withAnimation(.snappy) { practising = false }
                }
                .id(fb.attempt ?? 1)
                .transition(.opacity)
            } else {
                list(fb)
                    .transition(.opacity)
            }
        } else {
            LoadState(error: run.feedbackError) { Task { await run.openFeedback(run.feedback?.attempt) } }
        }
    }

    private func list(_ fb: QuizFeedback) -> some View {
        let rows = fb.rows ?? []
        let shown = rows.filter(passes)
        let color = Color(hex: fb.color)
        let practice = practiceCount(fb)
        return List {
            Section {
                HStack(spacing: 18) {
                    ZStack {
                        Ring(value: fb.pct, color: color, lineWidth: 8)
                        Text(fb.pct.map { "\(Int($0.rounded()))%" } ?? "—").font(.headline.weight(.bold)).foregroundStyle(color)
                    }
                    .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(fb.score ?? "—") / \(fb.possible ?? "—")").font(.title2.weight(.bold).monospacedDigit())
                        Text("Attempt \(fb.attempt ?? 1)").font(.subheadline.weight(.semibold))
                        if let s = fb.summary { Text(s).font(.footnote).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                if let atts = fb.attempts, atts.count > 1 {
                    Picker("Attempt", selection: Binding(get: { fb.attempt ?? 1 }, set: { a in Task { await run.openFeedback(a) } })) {
                        ForEach(atts, id: \.self) { Text("Attempt \($0)").tag($0) }
                    }
                }
            }
            if fb.released == true {
                Section {
                    Picker("Show", selection: $filter.animation(.snappy)) {
                        Text("All \(rows.count)").tag(0)
                        Text("To Review \(rows.filter { $0.verdict == "wrong" || $0.verdict == "partial" }.count)").tag(1)
                        Text("Correct \(rows.filter { $0.verdict == "right" }.count)").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            } else {
                Section { Label("Canvas has not released the question results for this attempt yet — your score and the questions are shown as they stand.", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary) }
            }
            if practice > 0 {
                Section {
                    Button {
                        Haptics.tap()
                        withAnimation(.snappy) { practising = true }
                    } label: {
                        Label("Practice This Quiz", systemImage: "play.circle")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityHint("Asks \(practice == 1 ? "the question" : "all \(practice) questions") again, each checked as you answer it")
                } footer: {
                    Text("\(practice) \(practice == 1 ? "question" : "questions"), right or wrong, each checked as you go. Nothing is saved.")
                }
            }
            if let cs = fb.comments, !cs.isEmpty {
                Section("Instructor Comments") {
                    ForEach(cs, id: \.self) { c in
                        HStack(alignment: .top, spacing: 10) {
                            PersonAvatar(name: c.author, size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.author).font(.subheadline.weight(.semibold))
                                Text(c.text).font(.subheadline)
                            }
                        }
                    }
                }
            }
            if shown.isEmpty {
                Section { Text(filter == 2 ? "No question in this attempt was answered correctly." : "Nothing to review — every question was answered correctly.").foregroundStyle(.secondary) }
            }
            ForEach(shown) { r in
                Section { FeedbackCard(row: r, tint: tint) }
            }
        }
        .listStyle(.insetGrouped)
    }
}

private struct FeedbackCard: View {
    let row: QuizFeedback.Row
    let tint: Color
    @State private var showOptions = false

    private var ink: Color {
        switch row.verdict {
        case "right": return .green
        case "wrong": return .red
        case "partial": return .orange
        default: return .secondary
        }
    }

    private var mark: String {
        switch row.verdict {
        case "right": return "checkmark.circle.fill"
        case "wrong": return "xmark.circle.fill"
        case "partial": return "minus.circle.fill"
        default: return "questionmark.circle.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: mark).foregroundStyle(ink).font(.title3)
                Text("Question \(row.n)").font(.headline)
                Text(row.verdictText).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                Spacer()
                if !row.score.isEmpty { Text(row.score).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(ink) }
            }
            RichText(html: row.html)
            if let m = row.match {
                matchTable(m)
            } else {
                answerBox("Your Answer", row.yours, tinted: row.verdict != "none", color: ink, empty: "No answer")
                if !row.right.isEmpty { answerBox("Correct Answer", row.right, tinted: true, color: .green, empty: "—") }
            }
            if let opts = row.options, !opts.isEmpty {
                DisclosureGroup(isExpanded: $showOptions) {
                    VStack(spacing: 8) {
                        ForEach(opts) { o in
                            HStack(spacing: 10) {
                                Text(o.letter).font(.caption.weight(.bold)).frame(width: 24, height: 24)
                                    .background(Circle().fill(Color(.tertiarySystemFill)))
                                OptionLabel(text: o.text, html: o.html)
                                Spacer(minLength: 0)
                                if o.mine { tag("Yours", tint) }
                                if o.right { tag("Correct", .green) }
                            }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text(showOptions ? "Hide the Options" : "Show All \(opts.count) Options").font(.subheadline.weight(.semibold))
                }
            }
            if let s = row.solution {
                VStack(alignment: .leading, spacing: 6) {
                    Text("WORKED SOLUTION").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if !s.html.isEmpty { RichText(html: s.html) } else { Text(s.text).font(.subheadline) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .innerFill(Color(.tertiarySystemFill), radius: 12, minimum: 10)
            } else if row.noSolution {
                Text("Your instructor left no worked solution for this question.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func tag(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2.weight(.semibold)).foregroundStyle(c).padding(.horizontal, 6).padding(.vertical, 2).background(c.opacity(0.14), in: Capsule())
    }

    private func answerBox(_ label: String, _ parts: [QuizFeedback.Part], tinted: Bool, color: Color, empty: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if parts.isEmpty {
                Text(empty).italic().font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                    if !p.text.isEmpty {
                        Text(p.text).font(.subheadline.weight(row.essay ? .regular : .semibold)).foregroundStyle(tinted && !row.essay ? color : Color.primary)
                    } else if !p.html.isEmpty {
                        RichText(html: p.html)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .innerFill(tinted && !row.essay ? color.opacity(0.12) : Color(.tertiarySystemFill), radius: 12, minimum: 10)
    }

    private func matchTable(_ m: QuizFeedback.MatchTable) -> some View {
        VStack(spacing: 8) {
            ForEach(Array(m.rows.enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.left).font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) {
                        Image(systemName: r.ok == true ? "checkmark" : r.ok == false ? "xmark" : "arrow.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(r.ok == true ? Color.green : r.ok == false ? Color.red : Color.secondary)
                        Text(r.mine ?? "No match set").font(.subheadline).foregroundStyle(r.mine == nil ? Color.secondary : Color.primary)
                    }
                    if m.showRight, let right = r.right, r.ok != true {
                        Text("Correct: \(right)").font(.footnote.weight(.medium)).foregroundStyle(.green)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .innerFill(r.ok == true ? Color.green.opacity(0.1) : r.ok == false ? Color.red.opacity(0.1) : Color(.tertiarySystemFill), radius: 10, minimum: 8)
            }
        }
    }
}

/// (build 87) Practice This Quiz (the Mac's QuizPractice.swift, 1.4.15; the web's 2.99.167): every question of a finished
/// attempt asked again, right or wrong, one at a time, each checked the moment it is answered — from what the feedback
/// knows and no more. Where the right answer shows, that is right and the rest wrong; where only the answer given is known
/// to be wrong, that one is wrong and the rest can't be told (the engine works it out: quiz.js practiceOf; an answer is
/// judged by QuizFeedback.Practice.check, as the web and the Mac judge it). A choice is checked as it is tapped; anything
/// else with Check. Every answer is this view's own state: never written anywhere, gone once the screen closes.
private struct PhonePractice: View {
    let rows: [QuizFeedback.Row]
    let tint: Color
    let done: () -> Void

    /// A question's answer so far: a value a slot, what it came to once checked, the first try's result, and whether its
    /// right answer is shown.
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
    @FocusState private var typing: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The questions there are to practise (every one the feedback has).
    private var items: [QuizFeedback.Row] { rows.filter { $0.practice != nil } }
    private func row(_ n: Int) -> QuizFeedback.Row? { rows.first { $0.n == n } }
    private var current: QuizFeedback.Row? { deck.indices.contains(at) ? row(deck[at]) : nil }

    var body: some View {
        VStack(spacing: 14) {
            header
            progress
            if finished {
                summary
                    .transition(.opacity)
                Spacer(minLength: 0)
            } else if let r = current, let p = r.practice {
                ScrollView {
                    question(r, p)
                        .padding(.bottom, 4)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .id(r.n)
                .transition(slide)
                controls(r, p)
            }
            Label("Checked against this attempt\u{2019}s feedback, only while it is open. Nothing is saved.", systemImage: "lock")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .onAppear {
            deck = items.map(\.n)
            // (how many, never what: the questions' words and the answers go nowhere)
            NSLog("[Simpl] practice: %d question(s) to practise", deck.count)
            answerForShot()
        }
    }

    // MARK: The head

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Practice This Quiz")
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(countLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 8)
            Button { setShuffled(!shuffled) } label: {
                Image(systemName: "shuffle")
            }
            .buttonStyle(.bordered)
            .tint(shuffled ? tint : .secondary)
            .accessibilityLabel("Shuffle")
            .accessibilityValue(shuffled ? "On" : "Off")
            .accessibilityHint(shuffled ? "Puts the questions back in order" : "Asks the questions in another order")
            Button("Done", action: done)
                .buttonStyle(.bordered)
                .fontWeight(.semibold)
                .accessibilityHint("Back to the feedback")
        }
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
        for (k, word) in [("right", "right"), ("partial", "partly right"), ("wrong", "wrong"), ("unknown", "can\u{2019}t tell")] {
            if let n = t[k], n > 0 { line.append("\(n) \(word)") }
        }
        return line.joined(separator: " · ")
    }

    private var progress: some View {
        let share = deck.isEmpty ? 0 : (finished ? 1 : Double(at) / Double(deck.count))
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(tint).frame(width: max(5, g.size.width * share))
            }
        }
        .frame(height: 5)
        .animation(reduceMotion ? nil : .smooth, value: share)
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
        return VStack(alignment: .leading, spacing: 16) {
            Text("Question \(r.n)")
                .font(.headline)
                .foregroundStyle(.secondary)
            RichText(html: r.html)
                .frame(maxWidth: .infinity, alignment: .leading)
            switch p.kind {
            case "open":
                HStack(spacing: 10) {
                    PhonePracticeMark(mark: "unknown", size: 24)
                    Text("Nothing to check here — this one is answered in your own words, and your instructor marks it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .innerFill(Color(.tertiarySystemFill), radius: 12, minimum: 10)
            case "choice", "multi":
                if let s = p.slots.first { options(r, s, a) }
            default:
                slots(r, p, a)
            }
            if let c = a.checked { verdict(c, p) }
            if a.checked != nil || p.kind == "open", let s = r.solution { solution(s) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// A choice's options (or several answers'), a row each, the whole row the target. Once checked, a pick wears its
    /// mark; with the answer shown, the right ones are pointed out.
    private func options(_ r: QuizFeedback.Row, _ s: QuizFeedback.Practice.Slot, _ a: Answer) -> some View {
        let multi = s.input == "picks"
        let picked = Set(multi ? QuizFeedback.Practice.ids(a.values.first ?? "") : [a.values.first ?? ""])
        let complete = s.marks.count >= (s.choices?.count ?? 0)
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(s.choices ?? []) { c in
                let on = picked.contains(c.id)
                let known = s.marks.first(where: { $0.id == c.id })?.mark ?? s.others
                let mark = pickMark(a, on: on, multi: multi, complete: complete, known: known)
                let isAnswer = a.shown && known == "right"
                Button {
                    choose(r, c.id, multi: multi)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        PhonePracticeTick(on: on, box: multi, tint: tint)
                        Text(c.letter)
                            .font(.callout.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 16)
                        OptionLabel(text: c.text, html: c.html)
                        if isAnswer {
                            Text("Correct")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                        if let mark { PhonePracticeMark(mark: mark, size: 24) }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PhonePracticeRowStyle(state: mark ?? (isAnswer ? "answer" : (on ? "picked" : nil)), tint: tint))
                .disabled(a.checked != nil)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityValue(mark.map(Self.word) ?? (isAnswer ? "Correct answer" : ""))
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

    /// An item to match, a blank, a box to type in: its words, and under them a menu of the choices or a field.
    private func slots(_ r: QuizFeedback.Row, _ p: QuizFeedback.Practice, _ a: Answer) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(p.slots.enumerated()), id: \.offset) { i, s in
                let mark = a.checked.map { $0.marks.indices.contains(i) ? ($0.marks[i] ?? "unknown") : "unknown" }
                let rights = a.shown ? s.marks.filter { $0.mark == "right" } : []
                VStack(alignment: .leading, spacing: 6) {
                    if let label = s.label {
                        if !s.html.isEmpty {
                            RichText(html: s.html).allowsHitTesting(false)
                        } else {
                            Text(label).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack(spacing: 10) {
                        field(r, i, s, a, last: i == p.slots.count - 1)
                        if let mark { PhonePracticeMark(mark: mark, size: 24) }
                    }
                    if !rights.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("CORRECT").font(.caption2.weight(.semibold))
                            Text(rightWords(s, rights))
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(.green)
                        .accessibilityElement(children: .combine)
                    }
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
    private func field(_ r: QuizFeedback.Row, _ i: Int, _ s: QuizFeedback.Practice.Slot, _ a: Answer, last: Bool) -> some View {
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
            Picker(s.label ?? "Your answer", selection: value) {
                Text("Choose…").tag("")
                ForEach(s.choices ?? []) { c in
                    Text(c.text.isEmpty ? "—" : c.text).tag(c.id)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(tint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
            .innerFill(Color(.tertiarySystemFill), radius: 10, minimum: 8)
            .disabled(a.checked != nil)
        } else {
            TextField(s.input == "number" ? "A number" : "Your answer", text: value)
                .textFieldStyle(.roundedBorder)
                .keyboardType(s.input == "number" ? .numbersAndPunctuation : .default)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(last ? .done : .next)
                .focused($typing, equals: i)
                .disabled(a.checked != nil)
                .onSubmit {
                    if last { check(r) } else { typing = i + 1 }
                }
                .accessibilityLabel(s.label ?? "Your answer")
        }
    }

    private static func word(_ m: String) -> String {
        switch m {
        case "right": return "Correct"
        case "wrong": return "Not Quite"
        case "partial": return "Partly Right"
        default: return "Can\u{2019}t Tell"
        }
    }

    private func verdict(_ c: QuizFeedback.Practice.Checked, _ p: QuizFeedback.Practice) -> some View {
        let line: String
        switch c.result {
        case "right": line = p.slots.count > 1 ? "Every part of it is right." : "That\u{2019}s the right answer."
        case "unknown": line = knownLine(p)
        case "partial": line = p.rightKnown ? "Some of it is right. Try again, or show the answer." : "Some of it is right."
        default: line = p.rightKnown ? "Try again, or show the answer." : "Try again — the feedback doesn\u{2019}t show the right answer."
        }
        return HStack(spacing: 12) {
            PhonePracticeMark(mark: c.result, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.word(c.result))
                    .font(.headline)
                    .foregroundStyle(PhonePracticeMark.ink(c.result))
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .innerFill(Color(.tertiarySystemFill), radius: 14, minimum: 10)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 4)))
        .accessibilityElement(children: .combine)
    }

    /// What the feedback knows of a question, in a line, for an answer it can't judge.
    private func knownLine(_ p: QuizFeedback.Practice) -> String {
        guard p.slots.count == 1, let s = p.slots.first else { return "The feedback doesn\u{2019}t show enough to check every part of this answer." }
        if s.input == "picks", p.mineMark != nil { return "The feedback only marks the answer you gave as a whole." }
        let name: (QuizFeedback.Practice.Mark) -> String? = { m in
            if let cs = s.choices { return cs.first(where: { $0.id == m.id })?.letter }
            return m.text.map { "\u{201C}\($0)\u{201D}" }
        }
        let rights = s.marks.filter { $0.mark == "right" }.compactMap(name)
        let wrongs = s.marks.filter { $0.mark == "wrong" }.compactMap(name)
        if !rights.isEmpty { return "The feedback only shows that \(rights.joined(separator: " and ")) \(rights.count == 1 ? "is" : "are") right." }
        if !wrongs.isEmpty { return "The feedback only shows that \(wrongs.joined(separator: " and ")) \(wrongs.count == 1 ? "is" : "are") wrong." }
        return "The feedback doesn\u{2019}t show the right answer for this one."
    }

    private func solution(_ s: QuizFeedback.Solution) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("WORKED SOLUTION").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if !s.html.isEmpty { RichText(html: s.html) } else { Text(s.text).font(.subheadline) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .innerFill(Color(.tertiarySystemFill), radius: 12, minimum: 10)
    }

    // MARK: The buttons under the question

    private func ready(_ r: QuizFeedback.Row) -> Bool {
        guard let p = r.practice, !p.slots.isEmpty else { return false }
        let a = answer(r)
        return a.values.count == p.slots.count && a.values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// The one before; Check, or Try Again and Show Answer once checked; Next (Finish on the last question) — written
    /// out once the question is answered and there is room, else an arrow (Skip).
    private func controls(_ r: QuizFeedback.Row, _ p: QuizFeedback.Practice) -> some View {
        let a = answer(r)
        let last = at == deck.count - 1
        let moved = a.checked != nil || p.kind == "open"
        let again = a.checked.map { $0.result != "right" } ?? false
        let canShow = again && p.rightKnown && !a.shown
        let checking = a.checked == nil && p.kind != "open" && p.kind != "choice"
        let nextWords = moved && !canShow
        return HStack(spacing: 10) {
            Button { step(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 22, height: 22)
            }
            .buttonStyle(.bordered)
            .disabled(at == 0)
            .accessibilityLabel("Previous question")
            if checking {
                Button { check(r) } label: { Text("Check").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                    .disabled(!ready(r))
            }
            if again {
                Button { tryAgain(r) } label: { Text("Try Again").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
            }
            if canShow {
                Button { showAnswer(r) } label: { Text("Show Answer").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .tint(.green)
            }
            if nextWords {
                Button { step(1) } label: {
                    HStack(spacing: 6) {
                        Text(last ? "Finish" : "Next")
                        Image(systemName: "chevron.right")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(tint)
            } else {
                if !checking && !again { Spacer(minLength: 0) }
                Button { step(1) } label: {
                    Image(systemName: "chevron.right").frame(width: 22, height: 22)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(last ? "Finish" : (moved ? "Next question" : "Skip this question"))
            }
        }
        .controlSize(.large)
        .fontWeight(.semibold)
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
        if unknown > 0 { parts.append("\(unknown) can\u{2019}t tell") }
        if deck.count > checked { parts.append("\(deck.count - checked) not checked") }
        return VStack(spacing: 12) {
            Image(systemName: missed.isEmpty ? "checkmark.seal.fill" : "arrow.triangle.2.circlepath")
                .font(.system(size: 44))
                .foregroundStyle(missed.isEmpty ? .green : tint)
                .accessibilityHidden(true)
            Text(deck.count == 1 ? "You went through the question" : "You went through all \(deck.count) questions")
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
            Text(parts.joined(separator: " · ") + " on the first try")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.center)
            VStack(spacing: 10) {
                if !missed.isEmpty {
                    Button { restart(missed) } label: { Text("Practice the \(missed.count) Missed").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .tint(tint)
                }
                Button { restart(items.map(\.n)) } label: { Text("Practice Again").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button { done() } label: { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .fontWeight(.semibold)
            .padding(.top, 6)
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: Answering

    private var springy: Animation { reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86) }
    private var snappy: Animation? { reduceMotion ? nil : .snappy }

    /// A question coming in from the side it is gone to, the one before going the other way; under Reduce Motion a fade.
    private var slide: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .offset(x: forward ? 60 : -60).combined(with: .opacity),
                           removal: .offset(x: forward ? -60 : 60).combined(with: .opacity))
    }

    private func choose(_ r: QuizFeedback.Row, _ id: String, multi: Bool) {
        var a = answer(r)
        guard a.checked == nil else { return }
        if multi {
            Haptics.select()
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
        typing = nil
        switch c.result {
        case "right": Haptics.success()
        case "wrong": Haptics.error()
        default: Haptics.select()
        }
        withAnimation(snappy) {
            a.checked = c
            if a.first == nil { a.first = c.result }
            answers[r.n] = a
        }
    }

    private func tryAgain(_ r: QuizFeedback.Row) {
        var a = answer(r)
        Haptics.tap()
        withAnimation(snappy) {
            a.checked = nil
            a.shown = false
            if r.practice?.kind == "choice" { a.values = [""] }
            answers[r.n] = a
        }
    }

    private func showAnswer(_ r: QuizFeedback.Row) {
        var a = answer(r)
        Haptics.tap()
        withAnimation(snappy) {
            a.shown = true
            answers[r.n] = a
        }
    }

    private func step(_ d: Int) {
        guard !finished, !deck.isEmpty else { return }
        typing = nil
        let to = at + d
        if to >= deck.count {
            withAnimation(springy) { finished = true }
            return
        }
        guard to >= 0 else { return }
        forward = to >= at
        withAnimation(springy) {
            finished = false
            at = to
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

    /// The screenshots (-SimplQuizPractice checked): the first question answered with an option the feedback knows is
    /// wrong, and its right answer shown, a moment after it shows. (Read, never written.)
    private func answerForShot() {
        guard UserDefaults.standard.string(forKey: "SimplQuizPractice") == "checked" else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if let r = current, let s = r.practice?.slots.first, r.practice?.kind == "choice",
               let wrong = s.choices?.first(where: { c in (s.marks.first(where: { $0.id == c.id })?.mark ?? s.others) == "wrong" }) {
                choose(r, wrong.id, multi: false)
                showAnswer(r)
                NSLog("[Simpl] practice: question %d checked (%@)", r.n, answers[r.n]?.checked?.result ?? "not checked")
            } else {
                NSLog("[Simpl] practice: no option known to be wrong on the first question")
            }
        }
    }
}

/// A mark: a tick (right), a cross (wrong), a dash (partly right), a question mark (can't tell), on a wash of its colour.
private struct PhonePracticeMark: View {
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
private struct PhonePracticeTick: View {
    let on: Bool
    let box: Bool
    let tint: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: box ? 6 : 11, style: .continuous)
        ZStack {
            shape.fill(on ? tint : Color(.systemBackground))
            shape.strokeBorder(on ? tint : Color.secondary.opacity(0.5), lineWidth: 1.5)
            if on {
                if box {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                } else {
                    Circle().fill(Color.white).frame(width: 8, height: 8)
                }
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

/// An option's row as a button: a hairline at rest, a soft wash while pressed; picked, the colour's wash; once checked,
/// the mark's colour (a dashed edge where it can't be told); the right answer pointed out, a green edge.
private struct PhonePracticeRowStyle: ButtonStyle {
    let state: String?
    let tint: Color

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

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let fill: Color = {
            if let c = color, state != "answer" { return c.opacity(configuration.isPressed ? 0.22 : 0.13) }
            return configuration.isPressed ? Color(.tertiarySystemFill) : Color.clear
        }()
        return configuration.label
            .foregroundStyle(Color.primary)
            .background(shape.fill(fill))
            .overlay(
                shape.strokeBorder(color?.opacity(0.65) ?? Color.secondary.opacity(0.25),
                                   style: StrokeStyle(lineWidth: state == "answer" ? 2 : 1, dash: state == "unknown" ? [5, 4] : []))
            )
            .contentShape(shape)
            .animation(.snappy, value: state)
    }
}

/// The quiz's instructions, a press away the whole way through an attempt.
private struct QuizInstructions: View {
    let title: String
    let html: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if html.isEmpty { Text("This quiz came with no instructions.").foregroundStyle(.secondary) } else { RichText(html: html) }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Instructions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
