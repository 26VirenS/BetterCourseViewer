import AppKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// One assignment, as a page of its own (1.2: sections on the page itself, one card deep): its kind, its course and
/// where your work stands over its name; then the instructions, what you handed in and the comments on the left, and on
/// the right the one thing to do next — Hand In, Take Quiz, Open Discussion, Open Tool — in glass, with the grade and
/// the facts: due, points, when it is open, how it is handed in, the attempts. The rubric is one button on the grade
/// card (a row under the name before there is a grade) that brings the rubric ring up over the window (1.2.2,
/// RubricPopup.swift). (1.3.78) A narrow window shows one column in the order it is read: the next step with the facts
/// in a line under it, the grade once there is one, then the instructions — the rubric a row under the name. A file
/// handed in or attached opens in Quick Look with a click (or previews in the page); files dropped on the page open
/// Hand In with them already in it; arriving from a piece of work's Hand In or See Feedback does that at once.
struct AssignmentView: View {
    let course: String
    let id: String
    @EnvironmentObject private var engine: Engine
    @StateObject private var model = Loader<AssignmentData>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var handIn = false
    @State private var commenting = false
    /// What was dropped on the page (files, or a web address): Hand In opens with it in.
    @State private var dropped: [URL] = []
    @State private var dropTargeted = false
    /// A part of the page to bring into view ("work" after a hand-in; "grade" or "comments" for feedback), and
    /// the one lit up for a moment once it is there.
    @State private var jump: String?
    @State private var lit: String?
    /// Counts the hand-ins made here: each one bounces the Submitted seal once it is in view.
    @State private var handedIn = 0
    /// (1.3.8) The feedback popup: the work in Canvas's viewer, the comments beside it.
    @State private var review: SubmissionReview.Target?
    /// (1.3.8) How tall the heading is: the fixed right column starts level with the left one's first card.
    @State private var headerHeight: CGFloat = 90
    /// (1.3.5) A quiz taken: its intro (`quizIntro`), for whether its feedback can be seen and another attempt begun.
    /// (1.3.78) Any quiz's: its attempts as the quiz counts them, so the facts and New Attempt say the same.
    @State private var quizIntro: QuizIntro?
    /// (1.3.78) The quiz's intro could not be had: New Attempt goes by the assignment's own count, never left waiting.
    @State private var quizIntroFailed = false
    /// (1.3.78) One column, scrolled on: the page's own next step is out of sight, so its copy fades into the toolbar —
    /// never both on one screen.
    @State private var stepOutOfSight = false

    var body: some View {
        Group {
            if let d = model.data {
                ScrollViewReader { proxy in
                    page(d)
                        // (initial: an arrival's feedback is asked for in the same update that first draws the page)
                        .onChange(of: jump, initial: true) { _, target in scroll(proxy, to: target) }
                }
            } else {
                LoadState(error: model.error) { Task { await load() } }
            }
        }
        .openTimed("Assignment", ready: model.data != nil, live: model.data != nil && !model.kept, source: model.source)
        // (1.4.3: in a tab of its own, its name told to the tab and these in a bar at its top)
        .screenChrome(title: model.data?.title ?? "Assignment", subtitle: model.data?.context ?? "") {
            NeighbourButtons(ctx: "courses/\(course)", type: "Assignment", id: id) // (a quiz's too: the next opens as a page, not a quiz)
            if stepOutOfSight, let d = model.data, let next = nextStep(d) {
                Button { act(d, next) } label: {
                    Label(next.title, systemImage: next.symbol)
                }
                .help(next.help)
                .transition(.opacity)
            }
            CanvasMenu(url: canvasURL, title: model.data?.title ?? "Assignment")
        }
        // (1.4.3) its feedback asked for while its tab was open already: shown now
        .onChange(of: engine.arrival) { _, _ in if let d = model.data { arrived(d) } }
        .task(id: engine.dataVersion) { await load() }
        // (1.3.80: checked every ten minutes while on show — never while Hand In or the feedback is up over it)
        .liveChecks(model, pace: .course)
        // (1.3.79) Hand In and the feedback are popups over the window that never block it: the page, and every other
        // screen, stay usable under them, and they stay up as the window goes elsewhere, until they are closed
        .floatingPopup("handin:\(owner)", title: "Hand In", isPresented: $handIn, onDismiss: { dropped = [] }) {
            if let d = model.data {
                HandInSheet(assignment: d, dropped: dropped) { await handedInHere() }
            }
        }
        .floatingPopup("feedback:\(owner)", title: "Feedback", item: $review, layout: .large, tab: true, group: tabGroup) { t in // (1.4.2: its files, in a tab)
            if let d = model.data {
                SubmissionReview(assignment: d, picked: t.file)
            }
        }
    }

    /// Which assignment this is, to the rubric ring over the window.
    private var owner: String { "\(course)/\(id)" }

    /// (1.4.3) Its Feedback and Rubric tabs' group: kept together after its own tab.
    private var tabGroup: AppTabs.Group {
        AppTabs.Group(id: owner, title: model.data?.title ?? "Assignment", route: .assignment(course: course, id: id))
    }

    private var canvasURL: String { model.data?.canvasUrl ?? "/courses/\(course)/assignments/\(id)?bcv=native" }

    // MARK: - The page

    /// (1.3.8) On a wide window the page scrolls in its left column and the right one — what to do, the grade, the facts
    /// — stays put beside it, its top level with the left column's first card (as To Do's side column does). (1.3.78) On
    /// a narrow one, one column that scrolls in the order it is read: the next step with the facts in a line under it
    /// (not a card of them), the grade once there is one, then the instructions, the work and the comments.
    private func page(_ d: AssignmentData) -> some View {
        GeometryReader { g in
            let pad: CGFloat = g.size.width < 700 ? 22 : 40
            let room = max(0, min(1480, g.size.width - pad * 2))
            if room >= AssignmentColumns.twoFrom {
                widePage(d, room: room, pad: pad)
                    .onAppear { stepOutOfSight = false } // (the step stays in sight beside the page)
            } else {
                Page(spacing: 28) {
                    header(d, wide: false)
                    narrowSide(d)
                    mainColumn(d)
                }
            }
        }
        .overlay { dropOverlay(d) }
        .dropDestination(for: URL.self) { urls, _ in
            dropOnPage(urls, d)
        } isTargeted: { on in
            withAnimation(Motion.snappy) { dropTargeted = on }
        }
    }

    private func widePage(_ d: AssignmentData, room: CGFloat, pad: CGFloat) -> some View {
        let side = AssignmentColumns.sideWidth(room)
        return HStack(alignment: .top, spacing: AssignmentColumns.gap) {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    header(d, wide: true)
                        .background {
                            GeometryReader { h in Color.clear.preference(key: AssignmentHeaderKey.self, value: h.size.height) }
                        }
                    mainColumn(d)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 26)
                .padding(.bottom, 40)
            }
            .environment(\.pageWidth, room - side - AssignmentColumns.gap)
            PinnedSide(top: 26 + headerHeight + 32) {
                sideColumn(d)
            }
            .frame(width: side)
        }
        .padding(.horizontal, pad)
        .frame(maxWidth: 1480 + pad * 2)
        .frame(maxWidth: .infinity)
        .background(PageGround())
        .onPreferenceChange(AssignmentHeaderKey.self) { h in
            if abs(h - headerHeight) > 0.5 { headerHeight = h }
        }
    }

    /// The kind, the course, where the work stands, and the name. (1.3.78) The rubric's row under the name in one
    /// column, and in two only until there is a grade card to hold it — never in both places.
    private func header(_ d: AssignmentData, wide: Bool) -> some View {
        let color = courseTint(d)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconTile(symbol: Glyph.item(d.kind ?? "assignment"), color: color, size: 28)
                Text(d.kind ?? "Assignment")
                    .font(.sHeadline)
                    .foregroundStyle(color)
                if let c = d.context, !c.isEmpty {
                    Button {
                        engine.go(.home("courses/\(course)"))
                    } label: {
                        CourseChip(text: c, color: d.color)
                    }
                    .buttonStyle(.plain)
                    .help("Open \(c)")
                }
                if let s = d.status, !s.word.isEmpty {
                    StatusChip(text: s.word, tone: s.kind)
                        .transition(.opacity)
                }
            }
            ScreenHeading(title: d.title)
            if !d.rubric.isEmpty && !(wide && d.grade != nil) {
                RubricSummaryRow(data: d) { openRubric(d) }
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - The rubric

    /// Marked and posted, the rubric is the feedback.
    private func rubricMarked(_ d: AssignmentData) -> Bool {
        !d.rubric.isEmpty && RubricModel(rows: d.rubric).graded
    }

    /// The rubric ring up over the window (RubricPopup.swift).
    private func openRubric(_ d: AssignmentData, open k: Int? = nil, view: String? = nil) {
        RubricPopup.shared.show(RubricPopup.Item(data: d, owner: owner, open: k, view: view), engine: engine)
    }

    /// The screenshot suite's way to the ring: "" opens it, ":2" opened on the second criterion, ":grid" as the grid.
    private func openRubricShot(_ shot: String, _ d: AssignmentData) {
        if shot == ":grid" {
            openRubric(d, view: "grid")
        } else if let k = Int(shot.dropFirst()), k >= 1, k <= d.rubric.count {
            openRubric(d, open: k - 1, view: "ring")
        } else {
            openRubric(d)
        }
    }

    // MARK: - The left: what was handed in, what was said, what to read

    private func mainColumn(_ d: AssignmentData) -> some View {
        VStack(alignment: .leading, spacing: 32) {
            // (1.3.118) what was handed in and what was said first, the instructions after them
            workSection(d)
            commentsSection(d)
            if !d.html.isEmpty {
                PageSection(title: "Instructions") {
                    RichText(html: d.html, size: 15, placeholder: true) // (its words at once, natively, while the page draws them)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// What you handed in: when, the text, the web address, the files (a click opens one in Quick Look; Preview shows
    /// it here).
    @ViewBuilder
    private func workSection(_ d: AssignmentData) -> some View {
        let files = d.submission?.files ?? []
        let link = d.submission?.url ?? ""
        let text = d.submission?.text ?? ""
        let submitted = d.submitted ?? ""
        if !submitted.isEmpty || !files.isEmpty || !link.isEmpty || !text.isEmpty {
            PageSection(title: "Your Work") {
                VStack(alignment: .leading, spacing: 0) {
                    if !submitted.isEmpty {
                        Label(submitted, systemImage: "checkmark.circle.fill")
                            .font(.sBody.weight(.semibold))
                            .foregroundStyle(.green)
                            .symbolEffect(.bounce, value: handedIn)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    }
                    if !text.isEmpty {
                        if !submitted.isEmpty { RowDivider(inset: 10) }
                        Text(text)
                            .font(.sBody)
                            .textSelection(.enabled)
                            .lineLimit(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                    }
                    if !link.isEmpty {
                        if !submitted.isEmpty || !text.isEmpty { RowDivider(inset: 54) }
                        RowLink { visit(link) } label: {
                            InfoRow(title: link, sub: "Website", symbol: "link", tint: .blue)
                        }
                        .help("Open \(link)")
                        .contextMenu {
                            Button("Open") { visit(link) }
                            Button("Copy Link") { copyToPasteboard(link) }
                        }
                    }
                    ForEach(Array(files.enumerated()), id: \.element.id) { i, f in
                        if i > 0 || !submitted.isEmpty || !text.isEmpty || !link.isEmpty { RowDivider(inset: 54) }
                        AttachmentRow(file: f) { review = SubmissionReview.Target(file: f) }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
            .id("work")
        }
    }

    /// The comments on your work, each with its files, and a box to write one.
    private func commentsSection(_ d: AssignmentData) -> some View {
        PageSection(title: "Comments", trailing: d.comments.isEmpty ? nil : "\(d.comments.count)", accessory: {
            if !commenting {
                Button {
                    withAnimation(Motion.gentle) { commenting = true }
                } label: {
                    Label("Add a Comment", systemImage: "text.bubble")
                }
                .glassButton()
                .help("Write a comment for your teacher")
            }
        }) {
            VStack(alignment: .leading, spacing: 0) {
                if d.comments.isEmpty && !commenting {
                    EmptyNote(text: "No comments yet.", symbol: "text.bubble")
                        .padding(.horizontal, 10)
                }
                ForEach(Array(d.comments.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { RowDivider(inset: 56) }
                    commentRow(c)
                }
                if commenting {
                    CommentComposer { text in
                        try await sendComment(text)
                    } cancel: {
                        withAnimation(Motion.gentle) { commenting = false }
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, d.comments.isEmpty ? 4 : 12)
                    .padding(.bottom, 4)
                    .transition(entering)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        .overlay { litFrame("comments", d).padding(-10) }
        .id("comments")
    }

    private func commentRow(_ c: CommentRow) -> some View {
        HStack(alignment: .top, spacing: 12) {
            PersonAvatar(name: c.author, avatar: c.avatar, size: 34)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(c.author)
                        .font(.sBody.weight(.semibold))
                        .lineLimit(1)
                    if let a = c.attempt, a > 0 {
                        Text("Attempt \(a)")
                            .font(.sCaption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 6)
                    if let w = c.when, !w.isEmpty {
                        Text(w)
                            .font(.sCaption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if !c.text.isEmpty {
                    Text(c.text)
                        .font(.sBody)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(c.attachments ?? []) { f in
                    Button { engine.openFile(f.url, name: f.name) } label: {
                        HStack(spacing: 6) {
                            FileIcon(name: f.name, size: 18)
                            Text(f.name).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.sCallout)
                    .help("Open \(f.name) in Quick Look")
                    .contextMenu { FileMenuItems(engine: engine, url: f.url, name: f.name) }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .contextMenu {
            if !c.text.isEmpty {
                Button("Copy Comment") { copyToPasteboard(c.text) }
            }
        }
    }

    // MARK: - The right: the next step, the grade, the facts

    private func sideColumn(_ d: AssignmentData) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            actionPanel(d)
            if let g = d.grade {
                gradeCard(g, d, wide: true)
            } else if d.held == true {
                heldNote
            }
            factsCard(d)
            moreCard(d)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// (1.3.78) One column's top: the next step with the facts in a line under it, then the grade once there is one.
    /// The step watched as the page scrolls: once it is out of sight, its copy is in the toolbar.
    private func narrowSide(_ d: AssignmentData) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                actionPanel(d)
                    .modifier(SightWatch { inSight in
                        guard stepOutOfSight == inSight else { return }
                        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.2)) { stepOutOfSight = !inSight }
                    })
                factsLine(d)
            }
            if let g = d.grade {
                gradeCard(g, d, wide: false)
            } else if d.held == true {
                heldNote
            }
            moreCard(d)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// (1.3.78) The facts in a line, for one column: due, points and the attempts — the quiz's own, once its intro is
    /// in, so the line and New Attempt say the same — and when it opens or closes under it.
    @ViewBuilder
    private func factsLine(_ d: AssignmentData) -> some View {
        let line = quizIntro?.factsLine ?? d.factsLine ?? ""
        let available = d.available ?? ""
        if !line.isEmpty || !available.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if !line.isEmpty {
                    Label(line, systemImage: "calendar")
                        .contentTransition(.opacity)
                }
                if !available.isEmpty {
                    Label(available, systemImage: "clock")
                }
            }
            .font(.sCallout)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .animation(Motion.snappy, value: line)
        }
    }

    /// The one thing to do next, in glass in the course's colour and as wide as the column, with why it cannot be
    /// handed in here when it cannot; with nothing to do here, that reason and Canvas's own page.
    @ViewBuilder
    private func actionPanel(_ d: AssignmentData) -> some View {
        let why = d.why ?? ""
        let steps = nextSteps(d)
        if !steps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                // (1.3.5) a quiz taken with an attempt left: See Feedback and New Attempt side by side, the new one lit;
                // (1.3.78) New Attempt held in its place, waiting, until the quiz says whether one is left
                HStack(spacing: 10) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        Button { act(d, step) } label: {
                            StepLabel(step: step)
                                .font(.sHeadline)
                                .frame(maxWidth: .infinity)
                        }
                        .glassButton(prominent: i == steps.count - 1)
                        .controlSize(.extraLarge)
                        .tint(courseTint(d))
                        .disabled(step.pending)
                        .help(step.pending ? "Checking whether another attempt is left" : step.help)
                    }
                    // (1.3.228) a tool's step: beside it, a round glass button that opens the tool in the browser instead
                    // (1.3.241: the tool's own page, in a tab of the window)
                    if opensInBrowser(d) {
                        Button { Task { await openInBrowser(d) } } label: {
                            Image(systemName: "globe")
                                .font(.sHeadline)
                                .frame(width: 22, height: 22)
                        }
                        .glassButton()
                        .buttonBorderShape(.circle)
                        .controlSize(.extraLarge)
                        .tint(courseTint(d))
                        .help("Open the tool's own page in a tab")
                        .accessibilityLabel("Open the Tool's Page")
                    }
                }
                .animation(Motion.snappy, value: steps.map(\.title))
                if takesDrops(d) {
                    Text(d.types.contains("online_upload") ? "Or drop files on this page." : "Or drop a link on this page.")
                        .font(.sCallout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                if !why.isEmpty { whyNote(why) }
            }
        } else if !why.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                whyNote(why)
                // (1.3.8) work handed in: its feedback, in the popup; nothing handed in, nothing to press
                if hasWork(d) {
                    Button {
                        review = SubmissionReview.Target(file: d.submission?.files?.first)
                    } label: {
                        Label("See Feedback", systemImage: "text.bubble")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .controlSize(.large)
                    .help("Your work, with your teacher's marks and comments")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    /// Something handed in (or graded) to look back at.
    private func hasWork(_ d: AssignmentData) -> Bool {
        !(d.submitted ?? "").isEmpty || d.grade != nil || !(d.submission?.files ?? []).isEmpty
            || !(d.submission?.text ?? "").isEmpty || !(d.submission?.url ?? "").isEmpty
    }

    private func whyNote(_ why: String) -> some View {
        Label(why, systemImage: "info.circle")
            .font(.sCallout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The grade: its ring and letter, the points, the percentage, what lateness took, the class's numbers, and the way
    /// to the rubric.
    /// (1.3.9) What the ring holds: the letter (or the percentage); a complete / incomplete grade as a tick or a cross,
    /// and any other word on one line, made small enough to fit — never broken across lines.
    @ViewBuilder
    private func ringMark(_ g: GradeInfo, _ color: Color) -> some View {
        let word = (g.letter ?? "").trimmingCharacters(in: .whitespaces)
        switch word.lowercased() {
        case "complete", "pass":
            Image(systemName: "checkmark")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(color)
                .accessibilityLabel(word.capitalized)
        case "incomplete", "fail":
            Image(systemName: "xmark")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.secondary)
                .accessibilityLabel(word.capitalized)
        default:
            // (1.3.78: the whole percent of the figure shown beside it, as the engine rounds it — never 81 by 81.3%)
            Text(word.isEmpty ? (g.pctWhole.map { "\($0)%" } ?? "") : word)
                .font(.sTitle3.weight(.bold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(10)
        }
    }

    /// (1.3.78) The ring's and the letter's colour: the grade's band (an F red, an A green, whatever the course's own
    /// colour), so the colour says how it went; a pass green; a grade with no band the course's colour.
    private func gradeTone(_ g: GradeInfo, _ d: AssignmentData) -> Color {
        if let c = GradeBand.color(g.band) { return c }
        switch (g.letter ?? "").trimmingCharacters(in: .whitespaces).lowercased() {
        case "complete", "pass": return .green
        case "incomplete", "fail": return .secondary
        default: return courseTint(d)
        }
    }

    private func gradeCard(_ g: GradeInfo, _ d: AssignmentData, wide: Bool) -> some View {
        let color = courseTint(d)
        let tone = gradeTone(g, d)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Grade")
                .font(.sHeadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                ZStack {
                    Ring(value: g.pctWhole.map(Double.init) ?? g.pct, color: tone, lineWidth: 7, key: "assignment:\(course)/\(id)")
                    ringMark(g, tone)
                }
                .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 3) {
                    scoreText(g)
                    if let pct = g.pctText, !pct.isEmpty {
                        Text(pct)
                            .font(.sBody)
                            .foregroundStyle(.secondary)
                    }
                    if let late = g.late, !late.isEmpty {
                        Text(late)
                            .font(.sCallout.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if let st = d.stats, !st.isEmpty {
                Label(st, systemImage: "person.3")
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let cs = d.classStats { ClassBoxPlot(stats: cs, tint: color) } // (1.3.10: the web's box plot)
            if wide && !d.rubric.isEmpty { rubricJump(d) } // (1.3.78: one column keeps it under the name)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .overlay { litFrame("grade", d) }
        .id("grade")
    }

    @ViewBuilder
    private func scoreText(_ g: GradeInfo) -> some View {
        if let s = g.score, let p = g.possible, p > 0 {
            Text("\(AssignmentView.num(s)) / \(AssignmentView.num(p))")
                .font(.sTitle2.monospacedDigit())
                .contentTransition(.numericText(value: s))
        } else {
            Text(g.text)
                .font(.sTitle2)
        }
    }

    /// The grade's way to the rubric that explains it: the ring in miniature, its score; the ring comes up over the window.
    private func rubricJump(_ d: AssignmentData) -> some View {
        Button { openRubric(d) } label: {
            HStack(spacing: 10) {
                RubricMiniRing(model: RubricModel(rows: d.rubric), size: 26)
                Text(d.rubricTitle ?? "Rubric")
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let s = d.rubricScore, !s.isEmpty {
                    Text(s)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.sCaption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.sCallout.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .glassButton()
        .controlSize(.large)
        .help("See how this was marked, criterion by criterion")
    }

    private var heldNote: some View {
        Label("Graded, but your teacher has not released the grade yet.", systemImage: "eye.slash")
            .font(.sBody)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
    }

    /// The facts, one to a line: when it is due, what it is worth, when it opens and closes, how it is handed in, the
    /// attempts used.
    private func factsCard(_ d: AssignmentData) -> some View {
        let color = courseTint(d)
        let lines = facts(d)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, f in
                if i > 0 { RowDivider(inset: 56) }
                factLine(f.symbol, f.label, f.value, color)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func facts(_ d: AssignmentData) -> [(symbol: String, label: String, value: String)] {
        var out: [(symbol: String, label: String, value: String)] = []
        let due = d.due ?? ""
        out.append((symbol: "calendar", label: "Due", value: due.isEmpty ? "No due date" : due))
        if let p = d.points, !p.isEmpty { out.append((symbol: "star", label: "Points", value: p)) }
        if let a = d.available, !a.isEmpty { out.append((symbol: "clock", label: "Available", value: a)) }
        if let t = d.typesText, !t.isEmpty { out.append((symbol: "tray.and.arrow.up", label: "Handed In As", value: t)) }
        // (1.3.78) a quiz's attempts as the quiz counts them, once its intro is in: the same count New Attempt follows
        if let at = quizIntro?.attemptsText ?? d.attemptsText, !at.isEmpty { out.append((symbol: "arrow.counterclockwise", label: "Attempts", value: at)) }
        return out
    }

    /// (1.3.215) More Details, under the facts: what Canvas says of the assignment that the page shows nowhere else — the
    /// group it counts toward, peer reviews, the file types it takes, a similarity check, what its instructions hold that
    /// no page here draws (the engine's `extras`, courseDetail.extraFacts). Its rows are the facts' own; one with somewhere
    /// to go opens it: the school's own page in a window of its own, another site in Simpl's browser.
    @ViewBuilder
    private func moreCard(_ d: AssignmentData) -> some View {
        let rows = d.extras ?? []
        if !rows.isEmpty {
            let color = courseTint(d)
            VStack(alignment: .leading, spacing: 0) {
                Text("More Details")
                    .font(.sCallout.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    if i > 0 { RowDivider(inset: 56) }
                    if let url = r.url, !url.isEmpty {
                        Button { openExtra(url, r.label) } label: { moreLine(r, color, link: url) }
                            .buttonStyle(.plain)
                            .help(url.hasPrefix("/") ? "Open on \(d.context ?? "the school's site")" : url)
                    } else {
                        moreLine(r, color, link: nil)
                    }
                }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .onAppear {
                // (for the picture suite: what the panel says, row by row)
                if UserDefaults.standard.string(forKey: "SimplShotFile") != nil { NSLog("SimplMore %@", rows.map { "\($0.kind)=\($0.value)" }.joined(separator: " | ")) }
            }
        }
    }

    private func moreLine(_ r: ExtraFact, _ color: Color, link: String?) -> some View {
        HStack(alignment: .center, spacing: 12) {
            IconTile(symbol: Self.moreSymbol(r.kind), color: color, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.label.uppercased())
                    .font(.sCaption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Text(r.value)
                    .font(.sBody)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let link {
                Image(systemName: link.hasPrefix("/") ? "chevron.right" : "arrow.up.right")
                    .font(.sCaption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(link == nil ? [] : .isLink)
    }

    /// A More Details row's address: the school's own page for a path, Simpl's browser for another site.
    private func openExtra(_ url: String, _ label: String) {
        if url.hasPrefix("/") { engine.openWebScreen(url, title: label) } else { visit(url) }
    }

    /// Each kind of More Details row's symbol (the web's icons, extension/content/app/screens/course-detail.js MORE_ICON).
    static func moreSymbol(_ kind: String) -> String {
        switch kind {
        case "group": return "chart.pie"
        case "grading": return "checkmark.seal"
        case "team": return "person.3"
        case "peer": return "arrow.left.arrow.right"
        case "files": return "doc"
        case "lockdown": return "lock.shield"
        case "similarity": return "doc.text.magnifyingglass"
        case "anonymous": return "eye.slash"
        case "moderated": return "checkmark.shield"
        case "period": return "clock.badge.checkmark"
        case "annotate": return "pencil.and.outline"
        case "tool": return "globe"
        case "link": return "link"
        case "embed": return "chevron.left.forwardslash.chevron.right"
        case "media": return "play.rectangle"
        default: return "info.circle"
        }
    }

    private func factLine(_ symbol: String, _ label: String, _ value: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(symbol: symbol, color: color, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(label.uppercased())
                    .font(.sCaption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.sBody)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .animation(Motion.snappy, value: value)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Light

    /// While files are dragged over the page: where they go.
    @ViewBuilder
    private func dropOverlay(_ d: AssignmentData) -> some View {
        if dropTargeted && takesDrops(d) {
            let color = courseTint(d)
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(color.opacity(0.06))
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(color, style: StrokeStyle(lineWidth: 2.5, dash: [9, 6]))
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.up.fill")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(color)
                    Text(d.resubmit == true ? "Drop to Hand In Again" : "Drop to Hand In")
                        .font(.sTitle3)
                    Text(d.title)
                        .font(.sCallout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 22)
                .glassCard(radius: 18)
            }
            .padding(14)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    /// A part's edge in the course's colour, for a moment, when the page has just gone to it (the feedback asked for).
    private func litFrame(_ part: String, _ d: AssignmentData) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(courseTint(d), lineWidth: 2)
            .opacity(lit == part ? 1 : 0)
            .allowsHitTesting(false)
    }

    private var entering: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top))
    }

    private func courseTint(_ d: AssignmentData) -> Color {
        guard let c = d.color, !c.isEmpty else { return Theme.accent }
        return Color(hex: c)
    }

    private static func num(_ v: Double) -> String {
        if !v.isFinite { return "—" }
        if v == v.rounded() && abs(v) < 1e15 { return String(Int(v)) }
        return String(format: "%g", v)
    }

    // MARK: - Doing

    /// The one thing to do next (the lit one, where there are two): see that, `nextSteps`. Never one still waiting.
    private func nextStep(_ d: AssignmentData) -> NextStep? { nextSteps(d).last { !$0.pending } }

    /// What to do next: hand in (again), take the quiz, open the discussion or the tool. A quiz taken (1.3.5): See
    /// Feedback where its results can be seen, and New Attempt beside it while an attempt is left — as the quiz's own
    /// screen puts them; New Attempt alone where its results are hidden. (1.3.78) Before the quiz's intro is in, New
    /// Attempt is held in its place, waiting, wherever one may be left — the buttons never re-flow when it answers.
    private func nextSteps(_ d: AssignmentData) -> [NextStep] {
        if let q = d.quizId, quizTaken(d) {
            let underWay = quizIntro?.begin.hasPrefix("Continue") == true
            if underWay { return [NextStep(title: "Continue Quiz", symbol: "questionmark.square", help: "Go back to the attempt under way", again: true)] }
            // (before the intro is in: its feedback, as the quiz was taken)
            let feedback = quizIntro.map { $0.last?.feedback == true } ?? true
            let mayRetake = AssignmentView.mayRetake(d, key: "\(course)/\(q)")
            let again = quizIntro.map(\.canStart) ?? (quizIntroFailed && mayRetake)
            let waiting = quizIntro == nil && !quizIntroFailed && mayRetake
            var out: [NextStep] = []
            if feedback { out.append(NextStep(title: "See Feedback", symbol: "text.bubble", help: "See your last attempt’s results", short: "Feedback", feedback: true)) }
            if again || waiting { out.append(NextStep(title: "New Attempt", symbol: "arrow.counterclockwise", help: "Take this quiz again", short: "Retake", again: true, pending: waiting)) }
            if !out.isEmpty { return out }
        }
        // (1.3.10) handed in, and it may be handed in again: what was handed in (its feedback, once there is any) beside
        // Hand In Again, as a quiz's See Feedback stands beside New Attempt
        if d.canSubmit, d.resubmit == true, hasWork(d) {
            let marked = d.grade != nil || !d.comments.isEmpty
            let look = marked
                ? NextStep(title: "See Feedback", symbol: "text.bubble", help: "Your work, with your teacher's marks and comments", short: "Feedback", feedback: true)
                : NextStep(title: "View Submission", symbol: "doc.text.magnifyingglass", help: "What you handed in", short: "Submission", feedback: true)
            if let again = nextStepOne(d) { return [look, again] }
        }
        return nextStepOne(d).map { [$0] } ?? []
    }

    /// A quiz with an attempt in: handed in, or graded.
    private func quizTaken(_ d: AssignmentData) -> Bool {
        !(d.submitted ?? "").isEmpty || d.grade != nil
    }

    /// (1.3.5) A taken quiz's intro, read once the page is: whether its feedback shows and another attempt may begin.
    /// (1.3.78) Any quiz's, for its attempts as the quiz counts them (the facts' Attempts and the one-column line).
    private func loadQuizIntro(_ d: AssignmentData) async {
        guard let q = d.quizId else { return }
        if let i = try? await engine.call("quizIntro", ["course": course, "quiz": q], as: QuizIntro.self) {
            AssignmentView.retakes["\(course)/\(q)"] = i.canStart && !i.begin.hasPrefix("Continue")
            withAnimation(Motion.snappy) {
                quizIntro = i
                quizIntroFailed = false
            }
        } else if quizIntro == nil {
            withAnimation(Motion.snappy) { quizIntroFailed = true }
        }
    }

    /// (1.3.78) Whether a taken quiz may have another attempt, before its intro answers: what its intro said the last
    /// time it was open here, else the assignment's own count ("1 of 2 attempts used"; none given: no limit it knows).
    @MainActor private static var retakes: [String: Bool] = [:]

    @MainActor private static func mayRetake(_ d: AssignmentData, key: String) -> Bool {
        if let known = retakes[key] { return known }
        let words = (d.attemptsText ?? "").split(separator: " ")
        guard words.count >= 3, words[1] == "of", let used = Int(words[0]), let allowed = Int(words[2]) else { return true }
        return used < allowed
    }

    private func nextStepOne(_ d: AssignmentData) -> NextStep? {
        if d.canSubmit {
            return d.resubmit == true
                ? NextStep(title: "Hand In Again", symbol: "tray.and.arrow.up.fill", help: "Hand in this assignment again", short: "Hand In")
                : NextStep(title: "Hand In", symbol: "tray.and.arrow.up.fill", help: "Hand in this assignment")
        }
        if d.quizUrl != nil { return NextStep(title: "Take Quiz", symbol: "questionmark.square", help: "Take this quiz") }
        if d.discussionUrl != nil {
            return NextStep(title: "Open Discussion", symbol: "bubble.left.and.bubble.right.fill", help: "Open this assignment’s discussion")
        }
        if d.toolUrl != nil {
            return d.ltiQuiz == true
                ? NextStep(title: "Take Quiz", symbol: "questionmark.square", help: "Open this quiz in a window of its own")
                : NextStep(title: "Open Tool", symbol: "puzzlepiece.extension.fill", help: "Open this assignment’s tool in a window of its own")
        }
        return nil
    }

    /// (1.3.228) Whether the step is a tool's (Open Tool, or a New Quizzes quiz's Take Quiz), so the browser can open it too.
    private func opensInBrowser(_ d: AssignmentData) -> Bool {
        d.toolUrl != nil && !d.canSubmit && d.quizUrl == nil && d.discussionUrl == nil && d.quizId == nil
    }

    /// (1.3.228) The tool opened in the default browser: Canvas's one-time launch address (signs the tool in, no Canvas
    /// sign-in needed there); should Canvas give none, the assignment's own page, which launches it after a sign-in.
    /// (1.3.241) In a tab of the window now, with the app's session.
    private func openInBrowser(_ d: AssignmentData) async {
        let a = try? await engine.call("toolLaunch", ["course": course, "assignment": id], as: LaunchAnswer.self)
        guard let u = a.flatMap({ URL(string: $0.url) }) ?? engine.absolute("/courses/\(course)/assignments/\(id)") else { return }
        NSLog("[Simpl] tool's page opened in a tab (%@)", a?.sessionless == true ? "one-time launch" : "the assignment's page")
        engine.openBrowser(u, title: d.title)
    }

    private func act(_ d: AssignmentData, _ step: NextStep? = nil) {
        if step?.pending == true { return } // (1.3.78: New Attempt waiting on the quiz's word)
        if let step, step.feedback, d.quizId == nil { // (1.3.10: work handed in, looked at in the popup)
            review = SubmissionReview.Target(file: d.submission?.files?.first)
        } else if let step, let q = d.quizId, step.feedback || step.again {
            engine.openQuiz(QuizLaunch(course: course, quiz: q, title: d.title, begin: step.again, feedback: step.feedback))
        } else if let step = nextStep(d), step.feedback || step.again {
            act(d, step)
        } else if d.canSubmit {
            if handIn { engine.popups.raise("handin:\(owner)") } else { handIn = true } // (1.3.79: up already: brought forward)
        } else if let q = d.quizId {
            engine.openQuiz(QuizLaunch(course: course, quiz: q, title: d.title))
        } else if let q = d.quizUrl {
            engine.go(q, title: d.title)
        } else if let u = d.discussionUrl {
            engine.go(u, title: d.title)
        } else if d.toolUrl != nil {
            engine.openAssignmentTool(d, course: course, id: id)
        }
    }

    /// Arrived from a piece of work's own action: its Hand In done at once, or its feedback shown (a quiz's in the quiz
    /// screen; a marked rubric's ring over the window; else the page goes to the grade or the comments, and lights it).
    private func arrived(_ d: AssignmentData) {
        guard let a = engine.arrival, a.id == id else { return }
        engine.arrival = nil
        if a.feedback {
            if let q = d.quizId {
                engine.openQuiz(QuizLaunch(course: course, quiz: q, title: d.title, feedback: true))
            } else if d.grade != nil && rubricMarked(d) {
                openRubric(d)
            } else if let f = d.submission?.files?.first { // (1.3.8) a file handed in: it and its comments, in the popup
                review = SubmissionReview.Target(file: f)
            } else if d.grade != nil {
                jump = "grade"
            } else if !d.comments.isEmpty {
                jump = "comments"
            }
        } else if nextStep(d) != nil {
            act(d)
        }
    }

    /// Whether something dropped on the page can be handed in: files, or a web address, as the assignment takes them.
    private func takesDrops(_ d: AssignmentData) -> Bool {
        d.canSubmit && (d.types.contains("online_upload") || d.types.contains("online_url"))
    }

    private func dropOnPage(_ urls: [URL], _ d: AssignmentData) -> Bool {
        guard takesDrops(d), !urls.isEmpty, !handIn else { return false }
        dropped = urls
        handIn = true
        return true
    }

    /// The sheet away first, then the work arrives where it can be seen: the page goes to it and its seal bounces.
    private func handedInHere() async {
        try? await Task.sleep(nanoseconds: 350_000_000)
        await reload()
        jump = "work"
        try? await Task.sleep(nanoseconds: 300_000_000)
        handedIn += 1
        engine.changed()
    }

    private func sendComment(_ text: String) async throws {
        _ = try await engine.call("commentOn", ["course": course, "id": id, "text": text], as: OK.self)
        withAnimation(Motion.gentle) { commenting = false }
        await reload()
    }

    /// A web address handed in: the app's own screen when it is one of the school's, else the browser.
    private func visit(_ link: String) {
        if let u = URL(string: link) { engine.openLink(u) }
    }

    private func scroll(_ proxy: ScrollViewProxy, to target: String?) {
        guard let target else { return }
        jump = nil
        Task {
            try? await Task.sleep(nanoseconds: 60_000_000) // (what it goes to laid out first)
            withAnimation(reduceMotion ? nil : Motion.gentle) { proxy.scrollTo(target, anchor: .top) }
            guard target != "work" else { return } // (the work has its seal's bounce)
            withAnimation(Motion.gentle) { lit = target }
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation(Motion.gentle) { lit = nil }
        }
    }

    private func load() async {
        await model.load(engine, "assignment", ["course": course, "id": id])
        if model.data?.canSubmit == true, LaunchOpen.take("handin") != nil { handIn = true }
        if let d = model.data, !d.rubric.isEmpty, let shot = LaunchOpen.take("rubric") { openRubricShot(shot, d) }
        if let d = model.data { arrived(d) }
        // (the screenshot suite: -SimplOpen feedback opens the feedback popup)
        if let d = model.data, hasWork(d), LaunchOpen.take("feedback") != nil { review = SubmissionReview.Target(file: d.submission?.files?.first) }
        if let d = model.data { await loadQuizIntro(d) }
        // (the screenshot suite: what the page has, to the console)
        if UserDefaults.standard.string(forKey: "SimplShotFile") != nil, let d = model.data {
            NSLog("SimplAssignment %@: files %d, comments %d, steps %@, review %d, handIn %d, error %@", id, d.submission?.files?.count ?? 0, d.comments.count,
                  nextSteps(d).map(\.title).joined(separator: "+"), review == nil ? 0 : 1, handIn ? 1 : 0, model.error ?? "-")
        }
    }

    private func reload() async {
        await model.load(engine, "assignment", ["course": course, "id": id], animated: true)
    }
}

/// An assignment's next step, as its button says it: the words, the symbol, the tooltip.
/// (1.3.15) A next step's symbol and words. The symbol sits in a box of its own, centred on the words, so two steps
/// with symbols of different shapes (a document, a tray) stand level. A title too long for its half of the column is
/// said shorter, then without its symbol, rather than cut off ("View Submis…").
private struct StepLabel: View {
    let step: NextStep

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(step.title, symbol: true)
            if let s = step.short { row(s, symbol: true) }
            row(step.short ?? step.title, symbol: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(step.title)
    }

    private func row(_ words: String, symbol: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            if symbol {
                // (1.3.78: a step still waiting shows it turning in the symbol's place)
                Group {
                    if step.pending {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: step.symbol)
                            .imageScale(.medium)
                    }
                }
                .frame(width: 22, height: 22)
            }
            Text(words).lineLimit(1).fixedSize()
        }
    }
}

private struct NextStep {
    let title: String
    let symbol: String
    let help: String
    /// (1.3.15) Its words when the whole title will not fit beside another step ("Submission" for "View Submission").
    var short: String?
    /// (1.3.5) A quiz's: its last attempt's feedback, or a new attempt begun (or the one under way gone back to).
    var feedback = false
    var again = false
    /// (1.3.78) Held in its place, not to be pressed yet: New Attempt while the quiz is asked whether one is left.
    var pending = false
}

/// (1.3.78) Says whether a view is in sight in the scroll view it is in (macOS 15 and later; before that it says
/// nothing, and the toolbar keeps to itself).
private struct SightWatch: ViewModifier {
    let changed: (Bool) -> Void

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollVisibilityChange(threshold: 0.2) { changed($0) }
        } else {
            content
        }
    }
}

/// The page's heading's height (the fixed right column's start).
private struct AssignmentHeaderKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The assignment's page in two columns on a wide window — what to read and what was said on the left, the next step,
/// the grade and the facts on the right (a little wider as the window grows) — and in one column on a narrow one.
private enum AssignmentColumns {
    static let gap: CGFloat = 28
    /// The narrowest the page's column may be and still hold the two side by side.
    static let twoFrom: CGFloat = 780

    /// The right column's width for the page's room.
    static func sideWidth(_ width: CGFloat) -> CGFloat { min(400, max(290, ((width - gap) * 0.32).rounded())) }
}

/// A file handed in, as a row of Your Work: a click — or Preview — opens it with its feedback in the popup (Canvas's
/// viewer, the teacher's marks on it, the comments beside); its menu has the rest (Quick Look, its app, Download, Copy Link).
private struct AttachmentRow: View {
    let file: Attachment
    let review: () -> Void
    @EnvironmentObject private var engine: Engine

    var body: some View {
        HStack(spacing: 8) {
            RowLink(action: review) {
                HStack(spacing: 12) {
                    FileIcon(name: file.name, size: 32)
                    Text(file.name)
                        .font(.sBody)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Spacer(minLength: 6)
                }
            }
            .help("Open \(file.name) with its feedback")
            Button(action: review) {
                Label("Preview", systemImage: "eye")
            }
            .glassButton()
            .help("\(file.name) with your teacher's marks and comments")
            .padding(.trailing, 4)
        }
        .contextMenu { FileMenuItems(engine: engine, url: file.url, name: file.name) }
    }
}

/// Writing a comment for the teacher, in the comments' own card: the box takes the keys at once, ⌘Return sends,
/// Escape puts it away. It stays until the words are sent, and says so if they could not be.
private struct CommentComposer: View {
    let send: (String) async throws -> Void
    let cancel: () -> Void
    @State private var text = ""
    @State private var sending = false
    @State private var error: String?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.sBody)
                    .scrollContentBackground(.hidden)
                    .focused($focused)
                    .disabled(sending)
                if text.isEmpty {
                    Text("Write a comment for your teacher")
                        .font(.sBody)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 110)
            .padding(10)
            .background(Theme.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) // (1.2: a well, not a box in the card)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(focused ? 0.6 : 0), lineWidth: 2)
            }
            .animation(Motion.hover, value: focused)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.sCallout)
                    .foregroundStyle(.red)
                    .transition(.opacity)
            }
            HStack(spacing: 8) {
                Text("⌘↩ to send · esc to cancel")
                    .font(.sCaption)
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 8)
                Button("Cancel", action: cancel)
                    .glassButton()
                    .keyboardShortcut(.cancelAction)
                    .disabled(sending)
                Button(action: go) {
                    if sending {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Send")
                    }
                }
                .glassButton(prominent: true)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(sending || empty)
            }
        }
        .task {
            try? await Task.sleep(nanoseconds: 50_000_000) // (in the window first, then the box takes the keys)
            focused = true
        }
    }

    private func go() {
        guard !empty, !sending else { return }
        sending = true
        withAnimation(errorMotion) { error = nil }
        Task {
            do {
                try await send(text)
            } catch {
                withAnimation(errorMotion) { self.error = error.localizedDescription }
            }
            sending = false
        }
    }

    /// (1.3.76) Why it could not be sent fades in and out, the buttons under it moving on the snappy spring, as the
    /// Inbox's reply bar has it; under Reduce Motion a short ease.
    private var errorMotion: Animation { reduceMotion ? .easeInOut(duration: 0.15) : Motion.snappy }
}

/// Hand In, as a sheet over the assignment: the kinds it takes from here (text, a web address, files — chosen in an
/// Open panel or from Photos, or dropped on the sheet), a note for the teacher, and Submit. The assignment's own file
/// types are checked before anything is sent; while it goes, the sheet says so, and says why if it could not.
/// (1.2.13) What the hand-in can take converted, and a file converted (native-app.js convertInfo, convertFile).
private struct ConvertInfo: Decodable {
    var exts: [String]
    var line: String
}

private struct Converted: Decodable {
    var converted: Bool
    var name: String?
    var type: String?
    var data: String?
}

private struct HandInSheet: View {
    let assignment: AssignmentData
    let dropped: [URL]
    let done: () async -> Void
    @EnvironmentObject private var engine: Engine
    /// (1.3.79) Its popup over the window (never blocking it: Shell/FloatingPopup.swift), which Cancel and a hand-in
    /// sent close.
    @Environment(\.popup) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var type: String
    @State private var text = ""
    @State private var url = ""
    @State private var files: [PickedFile] = []
    /// (1.3.144) The files going as one .zip (HandInZip): Submit as ZIP pressed — beside Submit where there are two or more,
    /// or a file of a type the assignment takes only zipped (`mustZip`), where it is the one way to hand them in.
    @State private var zipping = false
    @State private var note = ""
    @State private var importing = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var sending = false
    @State private var error: String?
    @State private var targeted = false
    /// (1.2.13) What else the hand-in takes, converted (the web's converter): the extensions and the line saying so.
    @State private var convertible = ConvertInfo(exts: [], line: "")
    /// Files being converted to a type the assignment takes, by name.
    @State private var converting: [String] = []
    /// (1.3.2) A chosen file looked at in a pane at the sheet's right, the sheet widening for it (HandInPreview.swift).
    @ObservedObject private var preview = HandInPreview.shared
    /// (1.3.78) Send from Phone: its session (the server on this Mac's Wi-Fi and what the phone sent), whether its
    /// panel is up over the form, and the point it grows from — the button that opened it (PhoneHandIn.swift).
    @StateObject private var phone = PhoneSession()
    @State private var phoneOpen = false
    @State private var phoneAnchor = UnitPoint(x: 0.5, y: 0.8)

    private static let limit = 50 * 1024 * 1024 // (read whole into memory and handed to the page: kept to a sane size)

    init(assignment: AssignmentData, dropped: [URL], done: @escaping () async -> Void) {
        self.assignment = assignment
        self.dropped = dropped
        self.done = done
        _type = State(initialValue: assignment.types.first ?? "")
    }

    var body: some View {
        HStack(spacing: 0) {
            form
                .frame(width: preview.formWidth)
                .overlay { phoneLayer }
            if preview.file != nil {
                Divider()
                HandInPreviewPane(preview: preview)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(minHeight: 460, idealHeight: 560)
        .overlay { dropOverlay }
        .dropDestination(for: URL.self) { urls, _ in
            take(urls)
        } isTargeted: { on in
            withAnimation(Motion.snappy) { targeted = on }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: allowedTypes, allowsMultipleSelection: true) { result in
            pickedFiles(result)
        }
        .onChange(of: photos) { _, _ in pickedPhotos() }
        .onReceive(phone.arrived) { fromPhone($0) }
        .onAppear {
            if !dropped.isEmpty { _ = take(dropped) }
            // (the screenshot suite: -SimplPhone YES opens Send from Phone a moment after the sheet is up, the picture
            // waiting for its code)
            if UserDefaults.standard.bool(forKey: "SimplPhone") && assignment.types.contains("online_upload") {
                Shot.began()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { openPhone() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { Shot.ended() }
            }
            // (1.3.145, the screenshot suite: -SimplHandInFiles "<file>|<file>|…" puts several in at once, as the file
            // chooser hands back several — the way a crash came, adding more than one at a time)
            // (1.3.146: -SimplHandInOneByOne YES puts them in one after another instead, two seconds apart, each previewed
            // as it comes — as a student picks a second file once the first is in, the way the next crash came)
            if let list = UserDefaults.standard.string(forKey: "SimplHandInFiles"), UserDefaults.standard.bool(forKey: "SimplHandInOneByOne") {
                let urls = list.split(separator: "|").map { URL(fileURLWithPath: String($0)) }
                Shot.began()
                for (i, u) in urls.enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + 2 * Double(i)) {
                        NSLog("SimplHandIn adding file %d of %d: %@", i + 1, urls.count, u.lastPathComponent)
                        _ = take([u])
                        NSLog("SimplHandIn added file %d of %d: %d in", i + 1, urls.count, files.count)
                        if i == urls.count - 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Shot.ended() } }
                    }
                }
            } else if let list = UserDefaults.standard.string(forKey: "SimplHandInFiles") {
                let urls = list.split(separator: "|").map { URL(fileURLWithPath: String($0)) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    NSLog("SimplHandIn adding %d files at once", urls.count)
                    _ = take(urls)
                    NSLog("SimplHandIn added %d files at once: %d in", urls.count, files.count)
                }
            }
            // (the screenshot suite: -SimplHandInPreview <file> puts a file in and opens its preview)
            // (1.3.8: a moment after the sheet is up, and through add(), as a file chosen is: the preview opens by itself)
            if let path = UserDefaults.standard.string(forKey: "SimplHandInPreview"), let data = FileManager.default.contents(atPath: path) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    add(PickedFile(name: (path as NSString).lastPathComponent, type: "application/octet-stream", data: data))
                }
            }
        }
        .onDisappear {
            preview.close(animated: false)
            phone.end() // (the hand-in sent or cancelled: the server stopped, what the phone sent thrown away)
        }
        .task { await loadConvertible() }
        .popupCloseHeld(sending) // (1.3.79: not closed by Escape or ⌘W while it is on its way)
    }

    private var form: some View {
        VStack(spacing: 0) {
            header
            Form {
                if assignment.types.count > 1 {
                    Section {
                        Picker("Hand In As", selection: $type.animation(Motion.snappy)) { // (the kind's own fields swap in place)
                            ForEach(assignment.types, id: \.self) { t in
                                Text(HandInSheet.label(t)).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                kindSection
                Section("Comment (Optional)") {
                    TextField("Comment", text: $note, prompt: Text("A note for your teacher"), axis: .vertical)
                        .labelsHidden()
                        .lineLimit(2...6)
                }
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .disabled(sending)
            Divider()
            footer
        }
    }

    // MARK: - Parts

    private var header: some View {
        HStack(spacing: 12) {
            IconTile(symbol: "tray.and.arrow.up.fill", color: accent, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(assignment.resubmit == true ? "Hand In Again" : "Hand In")
                    .font(.sTitle3.weight(.semibold))
                Text(subtitle)
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 6)
        .popupHeader() // (1.3.79: dragged by its head, the popup moves)
    }

    /// (1.3.78) A kind's own heading only where no Hand In As picker above already names it.
    private var kindNamed: Bool { assignment.types.count > 1 }

    /// The fields of the kind of hand-in chosen.
    @ViewBuilder
    private var kindSection: some View {
        switch type {
        case "online_text_entry":
            Section {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text)
                        .font(.sBody)
                        .scrollContentBackground(.hidden)
                        .frame(height: 200)
                    if text.isEmpty {
                        Text("Write your answer")
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
            } header: {
                if !kindNamed { Text("Your Text") }
            }
        case "online_url":
            Section {
                TextField("Website Address", text: $url, prompt: Text("https://"))
                    .labelsHidden()
                    .autocorrectionDisabled()
            } header: {
                if !kindNamed { Text("Website Address") }
            }
        case "online_upload":
            filesSection
        default:
            EmptyView()
        }
    }

    private var filesSection: some View {
        Section {
            if files.isEmpty { dropZone }
            ForEach(files) { f in fileRow(f) }
            ForEach(converting, id: \.self) { name in
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Converting \(name)…").foregroundStyle(.secondary)
                }
            }
            // (1.3.78) Send from Phone beside them; Photos said shorter before any goes to a line of its own, so the
            // empty form fits the sheet without scrolling
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    chooseButtons(short: false)
                    phoneButton
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    chooseButtons(short: true)
                    phoneButton
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        chooseButtons(short: false)
                        Spacer(minLength: 0)
                    }
                    phoneButton
                }
            }
        } header: {
            if !kindNamed { Text("Files") }
        } footer: {
            if let a = assignment.allowed, !a.isEmpty {
                Text("This assignment takes \(allowedList) files." + (convertible.line.isEmpty ? "" : " \(convertible.line).") + (zipOK ? " Any file or folder can be uploaded as a .zip file." : ""))
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
            } else {
                Text("Folders are uploaded as .zip files.")
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func chooseButtons(short: Bool) -> some View {
        Button { importing = true } label: {
            Label("Choose Files…", systemImage: "folder")
        }
        PhotosPicker(selection: $photos, maxSelectionCount: 10, matching: .any(of: [.images, .videos])) {
            Label(short ? "Photos…" : "Choose from Photos…", systemImage: "photo.on.rectangle")
        }
        .help("Choose photos or videos from Photos")
    }

    /// (1.3.78) Send from Phone: a QR code the phone's camera opens, and what the phone sends comes into this hand-in.
    private var phoneButton: some View {
        Button { openPhone() } label: {
            Label("Send from Phone…", systemImage: "iphone")
        }
        .help("Scan a code with your phone to send photos and files to this hand-in")
    }

    /// Where files are dropped. (1.3.78) Only that: Choose Files… under it is the one way to pick them, and the zone is
    /// shorter, so the empty form fits the sheet.
    private var dropZone: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 22))
                .foregroundStyle(targeted ? Theme.accent : Color.secondary)
            Text("Drop files here")
                .font(.sCallout.weight(.semibold))
                .foregroundStyle(targeted ? Theme.accent : Color.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(targeted ? Theme.accent : Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        .animation(Motion.hover, value: targeted)
        .accessibilityElement(children: .combine)
    }

    /// (1.3) A press on the file shows it in a pane at the sheet's right, the sheet widening for it (again: puts it away).
    private func fileRow(_ f: PickedFile) -> some View {
        let open = preview.showing == f.id
        return HStack(spacing: 10) {
            Button { preview.toggle(f) } label: {
                HStack(spacing: 10) {
                    Image(nsImage: HandInSheet.icon(f.name))
                        .resizable()
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(open ? "\(f.sizeText) · Previewing" : "\(f.sizeText) · Click to preview")
                            .font(.sCaption)
                            .foregroundStyle(open ? Theme.accent : Color.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: open ? "eye.fill" : "eye")
                        .foregroundStyle(open ? Theme.accent : Color.secondary)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 4)
            }
            .buttonStyle(RowButtonStyle(radius: 8))
            .help(open ? "Close the preview" : "Preview \(f.name)")
            .accessibilityHint(Text(open ? "Closes its preview" : "Shows a preview in this sheet"))
            Button { remove(f) } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Remove \(f.name)")
            .accessibilityLabel("Remove \(f.name)")
        }
        .contextMenu {
            Button(open ? "Close Preview" : "Preview") { preview.toggle(f) }
            Button("Remove", role: .destructive) { remove(f) }
        }
        .transition(.opacity)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if sending {
                ProgressView()
                    .controlSize(.small)
                Text(progressWord)
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
            } else if type == "online_text_entry" {
                Text("⌘↩ to submit")
                    .font(.sCaption)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 8)
            // (while Send from Phone is up, Escape and Return are its own)
            Button("Cancel") { dismiss() }
                .glassButton()
                .keyboardShortcut(phoneOpen ? nil : .cancelAction)
                .disabled(sending)
            // (1.3.144) with two or more files, or one the assignment takes only zipped: Submit as ZIP beside Submit
            if zipOffered {
                Button("Submit as ZIP") { submit(asZip: true) }
                    .glassButton()
                    .disabled(sending || phoneOpen)
                    .help("Hand these files in as one .zip named after the assignment")
                    .transition(.opacity)
            }
            Button("Submit") { submit() }
                .glassButton(prominent: true)
                .keyboardShortcut(phoneOpen ? nil : submitKey)
                .disabled(!ready || (type == "online_upload" && mustZip) || sending || phoneOpen)
                .help(type == "online_upload" && mustZip ? "This assignment takes these files only as a .zip: Submit as ZIP" : "")
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    /// While files are dragged over the sheet: that they will be added.
    @ViewBuilder
    private var dropOverlay: some View {
        if targeted && takesDrops {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.accent.opacity(0.07))
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                Label(assignment.types.contains("online_upload") ? "Drop to Add Files" : "Drop to Add the Link", systemImage: "arrow.down.doc.fill")
                    .font(.sHeadline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
            }
            .padding(8)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    // MARK: - Send from Phone

    /// (1.3.78) Send from Phone's panel over the form, the form dimmed under it. It grows from the button that opened it
    /// — from 96%, fading in, quick to start and settling softly — and goes a little quicker than it came; under Reduce
    /// Motion it fades.
    private var phoneLayer: some View {
        ZStack {
            if phoneOpen {
                Rectangle()
                    .fill(Color.black.opacity(0.16))
                    .contentShape(Rectangle())
                    .transition(.opacity.animation(.easeOut(duration: reduceMotion ? 0.15 : 0.2)))
                    .accessibilityHidden(true)
                PhonePanel(session: phone, title: assignment.title, accent: accent, retry: startPhone, close: closePhone)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(phoneTransition)
            }
        }
    }

    private var phoneTransition: AnyTransition {
        if reduceMotion { return AnyTransition.opacity.animation(.easeInOut(duration: 0.15)) }
        return .asymmetric(
            insertion: AnyTransition.scale(scale: 0.96, anchor: phoneAnchor).combined(with: .opacity)
                .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.24)),
            removal: AnyTransition.scale(scale: 0.97, anchor: phoneAnchor).combined(with: .opacity)
                .animation(.easeIn(duration: 0.15)))
    }

    private func openPhone() {
        guard !phoneOpen, !sending else { return }
        phoneAnchor = HandInSheet.pressedAt(formWidth: preview.formWidth) ?? UnitPoint(x: 0.5, y: 0.8)
        startPhone()
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.24)) { phoneOpen = true }
    }

    private func startPhone() {
        phone.start(PhoneSession.Setup(title: assignment.title, course: assignment.context ?? "", color: assignment.color,
                                       allowed: assignment.allowed ?? [], convertible: convertible.exts, limit: HandInSheet.limit))
    }

    /// The panel put away: the server stopped. What came stays in the hand-in, to be looked over and handed in.
    private func closePhone() {
        phone.stop()
        withAnimation(.easeIn(duration: 0.15)) { phoneOpen = false }
    }

    /// What the phone sent, into the hand-in as a file chosen here would be — its type checked, converted where it
    /// must be — but not opened in the preview (the panel shows it); the photos' PDF in place of the one before it.
    private func fromPhone(_ arrival: PhoneSession.Arrival) {
        switch arrival {
        case .file(let f):
            add(f, preview: false)
        case .photos(let f, let old):
            if let old, let i = files.firstIndex(where: { $0.id == old }) {
                preview.removed(files[i])
                withAnimation(Motion.snappy) { files[i] = f }
                if UserDefaults.standard.string(forKey: "SimplShotFile") != nil { NSLog("SimplHandIn added %@ (%d files)", f.name, files.count) }
            } else {
                add(f, preview: false)
            }
        }
    }

    /// Where the click that opened the panel was, in the form — the sheet's window holds the form at its left, from its
    /// top — for the panel to grow from. Nil for a key press.
    private static func pressedAt(formWidth: CGFloat) -> UnitPoint? {
        guard let e = NSApp.currentEvent, e.type == .leftMouseUp || e.type == .leftMouseDown,
              let height = e.window?.contentView?.bounds.height, height > 0, formWidth > 0 else { return nil }
        let p = e.locationInWindow
        return UnitPoint(x: min(1, max(0, p.x / formWidth)), y: min(1, max(0, (height - p.y) / height)))
    }

    // MARK: - What it knows

    private var subtitle: String {
        [assignment.title, assignment.attemptsText ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var accent: Color {
        guard let c = assignment.color, !c.isEmpty else { return Theme.accent }
        return Color(hex: c)
    }

    private var progressWord: String {
        guard type == "online_upload" else { return "Handing in…" }
        if zipping { return "Zipping and uploading…" }
        return files.count == 1 ? "Uploading 1 file…" : "Uploading \(files.count) files…"
    }

    /// Return submits — but in a box of text, where Return is a new line, ⌘Return does.
    private var submitKey: KeyboardShortcut {
        type == "online_text_entry" ? KeyboardShortcut(.return, modifiers: .command) : .defaultAction
    }

    private var ready: Bool {
        switch type {
        case "online_text_entry": return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case "online_url": return !url.trimmingCharacters(in: .whitespaces).isEmpty
        case "online_upload": return !files.isEmpty
        default: return false
        }
    }

    private var takesDrops: Bool {
        assignment.types.contains("online_upload") || assignment.types.contains("online_url")
    }

    private var allowedTypes: [UTType] {
        let list = ((assignment.allowed ?? []) + convertible.exts).compactMap { UTType(filenameExtension: $0) }
        // (1.3.143) where a .zip is taken, anything can be chosen — a folder too — and goes zipped
        return zipOK ? [.item, .folder] : list
    }

    /// (1.3.143) Whether the assignment takes a .zip: it names no types, or .zip among them.
    private var zipOK: Bool {
        let a = assignment.allowed ?? []
        return a.isEmpty || a.contains("zip")
    }

    /// (1.3.143) A file of a type the assignment does not take, let in because it takes .zip: only Submit as ZIP hands it in.
    private var mustZip: Bool { files.contains { !allowedName($0.name) } }

    /// (1.3.144) Submit as ZIP beside Submit: two or more files, or one the assignment takes only zipped.
    private var zipOffered: Bool { type == "online_upload" && zipOK && (files.count >= 2 || mustZip) && converting.isEmpty }

    private var allowedList: String {
        (assignment.allowed ?? []).map { ".\($0)" }.joined(separator: ", ")
    }

    private func allowedName(_ name: String) -> Bool {
        guard let a = assignment.allowed, !a.isEmpty else { return true }
        return a.contains((name as NSString).pathExtension.lowercased())
    }

    private static func label(_ t: String) -> String {
        switch t {
        case "online_text_entry": return "Text"
        case "online_url": return "Website"
        case "online_upload": return "Files"
        default: return t
        }
    }

    /// The Finder's own icon for a kind of file.
    private static func icon(_ name: String) -> NSImage {
        NSWorkspace.shared.icon(for: UTType(filenameExtension: (name as NSString).pathExtension) ?? .data)
    }

    // MARK: - Taking files

    /// What was dropped (on the sheet, or on the page before it): files to hand in, or a web address for a website.
    private func take(_ urls: [URL]) -> Bool {
        let local = urls.filter(\.isFileURL)
        let links = urls.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
        if !local.isEmpty && assignment.types.contains("online_upload") {
            if type != "online_upload" { withAnimation(Motion.snappy) { type = "online_upload" } }
            for (i, u) in local.enumerated() { addFile(u, preview: i == local.count - 1) } // (1.3.145: only the last one's preview opens)
            return true
        }
        if let link = links.first, assignment.types.contains("online_url") {
            withAnimation(Motion.snappy) {
                type = "online_url"
                url = link.absoluteString
            }
            error = nil
            return true
        }
        if !local.isEmpty || !links.isEmpty {
            error = local.isEmpty ? "This assignment doesn’t take a web address." : "This assignment doesn’t take files."
        }
        return false
    }

    /// A file on this Mac, read to be handed in (not a folder, and not over the size the page can take).
    private func addFile(_ u: URL, preview open: Bool = true) {
        let scoped = u.startAccessingSecurityScopedResource()
        defer { if scoped { u.stopAccessingSecurityScopedResource() } }
        let name = u.lastPathComponent
        let facts = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if facts?.isDirectory == true {
            // (1.3.143) a folder goes as a .zip of it, where the assignment takes one
            guard zipOK else {
                error = "\(name) is a folder, and this assignment doesn’t take .zip files. Choose the files in it."
                return
            }
            do {
                add(PickedFile(name: "\(name).zip", type: "application/zip", data: try HandInZip.zip(folder: u)), preview: open)
            } catch {
                self.error = "\(name) could not be zipped."
            }
            return
        }
        if let size = facts?.fileSize, size > HandInSheet.limit {
            error = "\(name) is larger than 50 MB. Hand it in on \(engine.lmsName)’s own page."
            return
        }
        guard let bytes = try? Data(contentsOf: u) else {
            error = "\(name) could not be read."
            return
        }
        let mime = UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        add(PickedFile(name: name, type: mime, data: bytes), preview: open)
    }

    private func add(_ f: PickedFile, preview open: Bool = true) {
        guard f.data.count <= HandInSheet.limit else {
            error = "\(f.name) is larger than 50 MB. Hand it in on \(engine.lmsName)’s own page."
            return
        }
        // (1.3.143) a type the assignment does not take is converted where it can be, else — where a .zip is taken — let in
        // to go zipped (mustZip)
        let ext = (f.name as NSString).pathExtension.lowercased()
        guard allowedName(f.name) || (zipOK && !convertible.exts.contains(ext)) else {
            convert(f, preview: open)
            return
        }
        error = nil
        guard !files.contains(where: { $0.name == f.name && $0.data.count == f.data.count }) else { return } // (dropped twice)
        withAnimation(Motion.snappy) { files.append(f) }
        if UserDefaults.standard.string(forKey: "SimplShotFile") != nil { NSLog("SimplHandIn added %@ (%d files)", f.name, files.count) }
        // (1.3.8: a file added is looked at straight away — the last one added, where several come at once; one from the
        // phone is shown in Send from Phone's own panel instead)
        if open { preview.open(f) }
    }

    /// (1.2.13) A file of a type the assignment doesn't take: converted to one it does, as the web hand-in does
    /// (Word, text and pictures to PDF, and so on); said plainly when it can't be.
    private func convert(_ f: PickedFile, preview open: Bool = true) {
        guard let allowed = assignment.allowed, !converting.contains(f.name) else { return }
        error = nil
        withAnimation(Motion.snappy) { converting.append(f.name) }
        Task {
            defer { withAnimation(Motion.snappy) { converting.removeAll { $0 == f.name } } }
            do {
                let r = try await engine.call("convertFile", ["name": f.name, "type": f.type, "data": f.data.base64EncodedString(), "allowed": allowed], as: Converted.self)
                guard r.converted, let name = r.name, let b64 = r.data, let bytes = Data(base64Encoded: b64) else {
                    error = "\(f.name) can’t be turned into \(allowedList) here. This assignment takes \(allowedList) files."
                    return
                }
                add(PickedFile(name: name, type: r.type ?? "application/octet-stream", data: bytes), preview: open)
            } catch {
                self.error = "\(f.name) could not be converted: \(error.localizedDescription)"
            }
        }
    }

    private func loadConvertible() async {
        guard let allowed = assignment.allowed, !allowed.isEmpty,
              let c = try? await engine.call("convertInfo", ["allowed": allowed], as: ConvertInfo.self) else { return }
        convertible = c
    }

    private func remove(_ f: PickedFile) {
        preview.removed(f)
        phone.removed(f.id)
        withAnimation(Motion.snappy) { files.removeAll { $0.id == f.id } }
    }

    private func pickedFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for (i, u) in urls.enumerated() { addFile(u, preview: i == urls.count - 1) } // (1.3.145: only the last one's preview opens)
        case .failure(let e):
            error = e.localizedDescription
        }
    }

    private func pickedPhotos() {
        let items = photos
        guard !items.isEmpty else { return }
        photos = []
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = fmt.string(from: Date())
        Task {
            for (i, item) in items.enumerated() {
                guard let bytes = try? await item.loadTransferable(type: Data.self) else {
                    error = "A photo could not be read."
                    continue
                }
                let ut = item.supportedContentTypes.first(where: { $0.preferredFilenameExtension != nil }) ?? .jpeg
                let ext = ut.preferredFilenameExtension ?? "jpg"
                let number = items.count > 1 ? " \(i + 1)" : ""
                add(PickedFile(name: "Photo \(stamp)\(number).\(ext)", type: ut.preferredMIMEType ?? "image/jpeg", data: bytes))
            }
        }
    }

    // MARK: - Sending

    private func submit(asZip: Bool = false) {
        guard ready, !sending else { return }
        guard asZip ? zipOffered : !(type == "online_upload" && mustZip) else { return }
        zipping = asZip
        sending = true
        withAnimation(errorMotion) { error = nil }
        var args: [String: Any] = ["course": assignment.course, "id": assignment.id, "type": type, "comment": note]
        switch type {
        case "online_text_entry": args["text"] = text
        case "online_url": args["url"] = url.trimmingCharacters(in: .whitespaces)
        default: args["files"] = files.map { ["name": $0.name, "type": $0.type, "data": $0.data.base64EncodedString()] }
        }
        let zipName = HandInZip.name(assignment.title)
        let toZip = zipping ? files : []
        let plain = args
        Task {
            do {
                var call = plain
                if !toZip.isEmpty { // (1.3.143) the files in one .zip, made off the main thread
                    let data = try await Task.detached(priority: .userInitiated) { try HandInZip.zip(files: toZip, name: zipName) }.value
                    guard data.count <= HandInSheet.limit else { throw HandInZip.Failure("The .zip is larger than 50 MB. Hand it in on \(engine.lmsName)’s own page.") }
                    call["files"] = [["name": "\(zipName).zip", "type": "application/zip", "data": data.base64EncodedString()]]
                }
                _ = try await engine.call("submit", call, as: OK.self)
                dismiss()
                await done() // (after the sheet goes: the assignment shows the work arriving)
            } catch {
                withAnimation(errorMotion) { self.error = error.localizedDescription }
            }
            sending = false
        }
    }

    /// (1.3.76) Why it could not be handed in comes and goes as a row of the form does (its own insert and removal),
    /// on the snappy spring; under Reduce Motion a short ease.
    private var errorMotion: Animation { reduceMotion ? .easeInOut(duration: 0.15) : Motion.snappy }
}

/// (1.3.143) Files handed in as one .zip: a folder zipped as the Finder's Compress does it (the file coordinator's own
/// archive for uploading), or files chosen gathered in a folder of the assignment's name and zipped so.
enum HandInZip {
    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    /// The assignment's title as a file's name ("Lab 3: Forces" → "Lab 3 - Forces").
    static func name(_ title: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = title.components(separatedBy: bad).filter { !$0.isEmpty }.joined(separator: " - ")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? "Hand-in" : String(cleaned.prefix(80))
    }

    /// A folder as a .zip (the folder itself at the top of it).
    static func zip(folder: URL) throws -> Data {
        var out: Data?
        var inner: Error?
        var outer: NSError?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: [.forUploading], error: &outer) { zipped in
            do { out = try Data(contentsOf: zipped) } catch { inner = error }
        }
        if let outer { throw outer }
        if let inner { throw inner }
        guard let out else { throw Failure("The folder could not be zipped.") }
        return out
    }

    /// Files as a .zip: put in a folder called `name` (two of one name kept apart: "notes 2.txt"), and that zipped.
    static func zip(files: [PickedFile], name: String) throws -> Data {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("SimplZip-\(UUID().uuidString)", isDirectory: true)
        let dir = base.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        var used = Set<String>()
        for f in files {
            let stem = (f.name as NSString).deletingPathExtension, ext = (f.name as NSString).pathExtension
            var n = f.name, k = 2
            while used.contains(n.lowercased()) { n = ext.isEmpty ? "\(stem) \(k)" : "\(stem) \(k).\(ext)"; k += 1 }
            used.insert(n.lowercased())
            try f.data.write(to: dir.appendingPathComponent(n))
        }
        return try zip(folder: dir)
    }
}
