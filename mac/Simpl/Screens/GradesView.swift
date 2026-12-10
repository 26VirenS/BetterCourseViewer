import AppKit
import Charts
import SwiftUI

// MARK: - Grades

/// Grades: the term GPA, your goal for it and how it has moved, then every course as rings inside rings — its total
/// outermost, its assignment groups inside — with each group's weight and score as a bar, and every graded assignment
/// by its letter. (1.2) On a wide window the courses are a list with the one picked beside it: all its groups, its
/// latest grades and what is still to be graded; on a narrow one they are cards. A course's own grades, where scores
/// can be tried, are a click away.
struct GradesView: View {
    @EnvironmentObject private var engine: Engine
    @State private var data: GradesData?
    @State private var error: String?
    @State private var goal: Double = 4
    @State private var goalSave: Task<Void, Never>?
    @State private var wide = true
    /// (1.2) Room for the courses as a list with the one picked beside it.
    @State private var split = true
    /// The course shown beside the list (the first until another is picked).
    @State private var picked: String?
    /// (1.3.78) Where what is shown first came from, for the console's open line (OpenClock).
    @State private var source = "fetched"
    /// (1.3.80) What the live checks know of the answer shown (its fingerprint: LiveRefresh).
    @State private var marks = LiveMarks()

    var body: some View {
        Group {
            if let d = data {
                Page {
                    ScreenHeading(title: "Grades", sub: headline(d))
                    summary(d)
                    courses(d)
                    if !d.items.isEmpty {
                        ItemGradesCard(items: d.items, counts: counts(d), columns: split ? 2 : 1)
                    }
                    Fact(symbol: "info.circle", text: "Term GPA is worked out here from the scores \(engine.lmsName) reports, on a 4.0 scale with every course counting equally. It is not your school’s official GPA.")
                }
                .font(.sBody)
            } else {
                LoadState(error: error) { Task { await load() } }
            }
        }
        .navigationTitle("Grades")
        .navigationSubtitle(data?.term ?? "")
        .openTimed("Grades", ready: data != nil, source: source)
        .onAppear(perform: seed)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                CanvasMenu(url: engine.canvasURL(for: .grades)?.absoluteString, title: "Grades")
            }
        }
        .task(id: engine.dataVersion) { await load() }
        // (1.3.80: checked every minute while it is on show; a course's new total moves its rings and the GPA)
        .liveChecks("grades", since: { marks.at }) { engine, age in try await liveCheck(engine, age) }
        .onChange(of: goal) { _, g in goalChanged(g) }
    }

    private func headline(_ d: GradesData) -> String {
        var parts: [String] = []
        if let t = d.term, !t.isEmpty { parts.append(t) }
        parts.append(d.rows.count == 1 ? "1 course" : "\(d.rows.count) courses")
        if !d.items.isEmpty { parts.append(d.items.count == 1 ? "1 graded item" : "\(d.items.count) graded items") }
        return parts.joined(separator: " · ")
    }

    private func counts(_ d: GradesData) -> [String: Int] {
        if let c = d.counts { return c }
        var out: [String: Int] = [:]
        for item in d.items { out[item.band, default: 0] += 1 }
        return out
    }

    // MARK: - The term

    /// The term GPA, the goal and the trend: side by side on a wide window, the trend under the other two on a narrow one.
    @ViewBuilder
    private func summary(_ d: GradesData) -> some View {
        let points = GradesView.trendPoints(d.trend ?? [])
        if points.count >= 2 {
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 18)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
            layout {
                HStack(alignment: .top, spacing: 18) {
                    gpaCard(d)
                    goalCard(d)
                }
                .frame(width: wide ? 540 : nil)
                TrendCard(points: points, range: GradesView.domain(d), goal: goal)
            }
            .fixedSize(horizontal: false, vertical: true) // (the cards of a row as tall as the tallest)
            .widthGate(880, wide: $wide)
        } else {
            // (planning-38) with no trend beside them, the two cards keep the size they have beside one on a wide
            // window, rather than stretching across it with their figures in a corner
            HStack(alignment: .top, spacing: 18) {
                gpaCard(d)
                goalCard(d)
            }
            .frame(maxWidth: wide ? 540 : .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading) // (the gate measures the row, not the cards)
            .widthGate(880, wide: $wide)
        }
    }

    /// (planning-1) The term GPA as it is shown — the engine's, rounded once, half up (3.425 is 3.43) — the one figure
    /// the bar, the goal's gap and its colour are all worked out from, so the numbers on the page add up.
    private static func shownGPA(_ d: GradesData) -> Double? {
        d.gpaShown ?? d.gpa.map { HalfUp.value($0, 2) }
    }

    /// The shown GPA's gap to the goal as it stands (the stepper's, while it moves), rounded as it is written.
    private static func gap(_ d: GradesData, goal: Double) -> Double? {
        shownGPA(d).map { HalfUp.value($0 - HalfUp.value(goal, 2), 2) }
    }

    /// The goal as the engine saved it, while the stepper is where it was saved.
    private static func atSaved(_ d: GradesData, goal: Double) -> Bool {
        abs(HalfUp.value(goal, 2) - d.goal) < 0.0005
    }

    /// The gap in words, as the engine's `goalLine` says it: "0.57 below goal", "+0.12 above goal", "On your goal".
    private static func gapLine(_ d: GradesData, goal: Double, gap: Double) -> String {
        if atSaved(d, goal: goal), let line = d.goalLine, !line.isEmpty { return line }
        if gap == 0 { return "On your goal" }
        return gap < 0 ? "\(HalfUp.text(-gap, 2)) below goal" : "+\(HalfUp.text(gap, 2)) above goal"
    }

    private func gpaCard(_ d: GradesData) -> some View {
        let shown = GradesView.shownGPA(d)
        let gap = GradesView.gap(d, goal: goal)
        let scored = d.rows.filter { $0.pct != nil }.count
        let counted: String = scored == 0 ? "No course has a score yet." : "From \(scored) \(scored == 1 ? "course" : "courses"), each counting equally."
        // (planning-15) what the GPA is made of, and the courses it leaves out and why (a total the instructor hides)
        let note = PreviewFormat.text(d.gpaNote) ?? counted
        let barColor: Color = gap.map { $0 >= 0 ? Color.green : Color.orange } ?? Theme.accent
        return VStack(alignment: .leading, spacing: 10) {
            CardHeading(text: "Term GPA", trailing: "4.0 scale")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(PreviewFormat.text(d.gpaText) ?? shown.map { HalfUp.text($0, 2) } ?? "–")
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: shown ?? 0))
                Text("of 4.00")
                    .font(.sBody)
                    .foregroundStyle(.secondary)
            }
            GradeBar(value: shown.map { $0 / 4 }, color: barColor, height: 8, mark: goal / 4, key: "grades:gpa")
            Text(note)
                .font(.sFootnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .accessibilityElement(children: .combine)
    }

    private func goalCard(_ d: GradesData) -> some View {
        let gap = GradesView.gap(d, goal: goal)
        // (the goal as saved is the engine's "4.00"; while the stepper moves, its own figure, written the same way)
        let goalText = GradesView.atSaved(d, goal: goal) ? (PreviewFormat.text(d.goalText) ?? HalfUp.text(goal, 2)) : HalfUp.text(goal, 2)
        return VStack(alignment: .leading, spacing: 10) {
            CardHeading(text: "Goal", trailing: "saved as you change it")
            HStack(alignment: .center, spacing: 10) {
                Text(goalText)
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: goal))
                    .accessibilityHidden(true)
                // (the above/below line rolls, and its colour and the bar's turn, with the goal)
                Stepper("Goal", value: $goal.animation(Motion.snappy), in: 0...4, step: 0.05)
                    .labelsHidden()
                    .controlSize(.large)
                    .accessibilityValue(goalText)
                    .help("Raise or lower your goal")
                Spacer(minLength: 0)
            }
            if let gap {
                // (planning-1) the gap from the GPA as it is shown, so the two add up to the goal (3.43 and 0.57 below
                // 4.00); green on or above it, orange below
                Label(GradesView.gapLine(d, goal: goal, gap: gap),
                      systemImage: gap == 0 ? "checkmark.circle.fill" : gap > 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                    .font(.sBody.weight(.medium))
                    .foregroundStyle(gap >= 0 ? Color.green : Color.orange)
                    .contentTransition(.numericText(value: gap))
            } else {
                Text("No score to compare yet")
                    .font(.sBody)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// The page's snapshots as days, oldest first (one a day).
    private static func trendPoints(_ trend: [TrendPoint]) -> [DayGPA] {
        var seen = Set<Date>()
        var out: [DayGPA] = []
        for p in trend {
            guard p.gpa.isFinite, let day = dayFormat.date(from: p.date), seen.insert(day).inserted else { continue }
            out.append(DayGPA(id: day, gpa: p.gpa, gpaText: PreviewFormat.text(p.gpaText), dateText: PreviewFormat.text(p.dateText)))
        }
        return out.sorted { $0.id < $1.id }
    }

    private static func domain(_ d: GradesData) -> ClosedRange<Double> {
        let a = d.minY ?? 2.4
        let b = d.maxY ?? 4
        let low = min(a, b)
        let high = max(a, b)
        return high > low ? low...high : low...(low + 1)
    }

    // MARK: - Courses

    /// (1.3.231) The courses in a bar under the GPA and the trend — every one always in sight: up to eight a line, two
    /// lines past eight (split evenly), fewer a line where a window is too narrow for them — and the one picked shown
    /// under it, the whole width of the page.
    private func courses(_ d: GradesData) -> some View {
        let note: String? = d.rows.isEmpty ? nil : "Pick a course to see all of it"
        return PageSection(title: "Courses", trailing: note) {
            if d.rows.isEmpty {
                EmptyNote(text: "No current courses.", symbol: "books.vertical")
                    .padding(.horizontal, 16)
                    .card()
            } else {
                let shown = d.rows.first(where: { $0.id == picked }) ?? d.rows[0]
                VStack(alignment: .leading, spacing: 16) {
                    CourseBarLayout(perLine: d.rows.count <= 8 ? d.rows.count : (d.rows.count + 1) / 2) {
                        ForEach(d.rows) { r in courseTile(r, on: r.id == shown.id) }
                    }
                    .padding(8)
                    .card()
                    // (1.3.232) the course picked, under the bar, as its own Grades shows it — the rings with its figure,
                    // letter and target, What-If, its groups, and each group's work on a card of its colour — not a
                    // summary with a way through to it
                    CourseGradesView(courseId: shown.id, embedded: true)
                        .id(shown.id)
                    GradePanelActions(row: shown, scale: d.scale)
                }
            }
        }
        .widthGate(900, wide: $split)
    }

    /// A course in the bar: its name in its colour, its score and letter (1.3.236: no rings); pressed, it is the one shown
    /// under the bar.
    private func courseTile(_ r: GradeRow, on: Bool) -> some View {
        let color = Color(hex: r.color)
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(r.code)
                .font(.sHeadline)
                .foregroundStyle(color)
                .lineLimit(1)
            if let name = GradesView.secondName(r) {
                Text(name)
                    .font(.sCaption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Text(r.pctText)
                    .font(.sTitle3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(r.pct == nil ? .secondary : .primary)
                    .contentTransition(.numericText(value: r.pct ?? 0))
                    .lineLimit(1)
                if let l = r.letter {
                    LetterChip(letter: l)
                } else if let why = GradesView.why(r) {
                    Text(why)
                        .font(.sCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.top, 3)
        }
        return Button {
            // (1.3.236) the course under the bar swapped at once — only the tile's own mark glides (`.animation` below):
            // the new course's cards drawn mid-spring read as out of line
            picked = r.id
        } label: {
            words
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(color.opacity(0.12))
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(color, lineWidth: 1.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .animation(Motion.snappy, value: on)
        }
        .buttonStyle(RowButtonStyle())
        .help(GradesView.why(r).map { "\(r.code): \($0)" } ?? "\(r.code): its groups and what is not graded yet")
        .accessibilityLabel(spoken(r))
        .accessibilityAddTraits(on ? .isSelected : [])
        .contextMenu { courseMenu(r) }
    }

    /// (planning-4) How much of the course is graded, the engine's one count for this screen and the course's own Grades
    /// ("7 of 18 graded · 1 not posted yet"; both read 8 and 7 of 18 for one course).
    fileprivate static func gradedLine(_ r: GradeRow) -> String {
        if let t = PreviewFormat.text(r.gradedText) { return t }
        return r.total > 0 ? "\(r.graded) of \(r.total) graded" : "Nothing graded yet"
    }

    /// (planning-29) The course's other name, only when it says something its label does not ("MATH-021-20" under
    /// "F26-MATH 021 20" says nothing new, and is not shown).
    fileprivate static func secondName(_ r: GradeRow) -> String? {
        if let alt = r.altName { return PreviewFormat.text(alt) }
        guard let name = r.name, !name.isEmpty, name != r.code else { return nil } // (a page from before 2.99.33)
        return name
    }

    /// (planning-15) Why a course has no score: "Hidden by instructor", "No grade yet" (nil with a score).
    fileprivate static func why(_ r: GradeRow) -> String? {
        guard r.pct == nil else { return nil }
        return PreviewFormat.text(r.why)
    }

    @ViewBuilder
    private func courseMenu(_ r: GradeRow) -> some View {
        let link = r.url ?? "/courses/\(r.id)/grades"
        Button { engine.go(.home("courses/\(r.id)")) } label: { Label("Open Course", systemImage: "arrow.up.right") }
        Button { engine.go(.section("courses/\(r.id)", "grades")) } label: { Label("Course Grades", systemImage: "chart.bar") }
        Divider()
        Button { engine.openWebScreen(link, title: r.code) } label: { Label("Open in \(engine.lmsName)", systemImage: "globe") }
        Button {
            if let u = engine.absolute(link) { copyToPasteboard(u.absoluteString) }
        } label: {
            Label("Copy Link", systemImage: "link")
        }
    }

    private func spoken(_ r: GradeRow) -> String {
        let score = r.pct == nil ? (GradesView.why(r) ?? "no score") : r.pctText
        let letter = r.letter.map { ", \($0)" } ?? ""
        return "\(r.code), \(score)\(letter), \(GradesView.gradedLine(r))"
    }

    // MARK: - Reading and saving

    /// (1.3.78) This session's answer at once (read ahead, or from a visit before): the screen is whole on its first
    /// frame, and asked again only once that answer is stale.
    private func seed() {
        guard data == nil, let held = engine.recent("grades", as: GradesData.self) else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            goal = held.value.goal
            data = held.value
        }
        source = "cached"
    }

    private func load() async {
        seed()
        do {
            let d = try await engine.read("grades", as: GradesData.self)
            var t = Transaction()
            // a redraw is not an arrival — but a term GPA that really changed rolls to its new value, as the rings beside it do
            if let old = data, old.gpa != d.gpa { t.animation = Motion.snappy } else { t.disablesAnimations = true }
            withTransaction(t) {
                if data == nil { goal = d.goal }
                data = d
                error = nil
            }
            marks.shown("grades", by: engine) // (1.3.80: the answer a live check asks after)
            // (the screenshot suite: -SimplOpen grades:101 opens that course's grades)
            if let id = LaunchOpen.take("grades:"), d.rows.contains(where: { $0.id == id }) {
                engine.go(.section("courses/\(id)", "grades"))
            }
        } catch {
            if data == nil { self.error = error.localizedDescription }
        }
    }

    /// (1.3.80) The live check (LiveRefresh): the grades asked again with the check's age; a new answer put in place — a
    /// course's new total moving its rings, its row and the term GPA — the rest left as it is. The goal being set is
    /// never undone by it.
    private func liveCheck(_ engine: Engine, _ age: Double) async throws -> LiveFound {
        guard let shown = data, let c = try await engine.liveCheck("grades", as: GradesData.self, shown: shown, marks: marks, maxAge: age) else {
            marks.at = Date()
            return .unchanged
        }
        return LiveFound(parts: ["grades"]) {
            c.put {
                withAnimation(LiveRefresh.motion) {
                    data = c.value
                    error = nil
                }
            }
            marks.at = Date()
        }
    }

    /// The goal, saved half a second after the last change (a run of clicks on the stepper is one save).
    private func goalChanged(_ g: Double) {
        guard let saved = data?.goal, abs(g - saved) > 0.001 || goalSave != nil else { return }
        goalSave?.cancel()
        goalSave = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            await engine.act("setGoal", ["goal": HalfUp.value(g, 2)]) // (half up, as the engine keeps it)
        }
    }
}

/// (1.3.232) Under the course shown on the Grades page (its grades are the course's own view over it): the way to the
/// course itself, and its grading scale.
private struct GradePanelActions: View {
    let row: GradeRow
    let scale: [ScaleStep]
    @EnvironmentObject private var engine: Engine

    // (1.3.232) the grading scale is under the course's rings now, with its own Edit
    var body: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    engine.go(.home("courses/\(row.id)"))
                } label: {
                    Label("Open Course", systemImage: "arrow.up.right")
                }
                .glassButton()
            }
            .controlSize(.large)
        }
    }
}

/// (1.3.232) A screen's title, subtitle, toolbar and open clock — on its own screen only (the course's grades shown under
/// the Grades page's bar has none of its own).
private struct ScreenChrome<T: ToolbarContent>: ViewModifier {
    let on: Bool
    let title: String
    let subtitle: String
    let ready: Bool
    let source: String
    @ToolbarContentBuilder let toolbar: () -> T

    func body(content: Content) -> some View {
        if on {
            content
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
                .openTimed("Course grades", ready: ready, source: source)
                .toolbar(content: toolbar)
        } else {
            content
        }
    }
}

/// (1.3.231) The Grades page's course bar: `perLine` tiles a line (every course up to eight; past eight, half of them,
/// rounded up, so two lines split evenly), each line's tiles sharing its width alike; where a tile would come out
/// narrower than `minTile`, fewer a line, so the tiles stay readable on a narrow window. Every tile is as tall as the
/// tallest on its line.
private struct CourseBarLayout: Layout {
    var perLine: Int
    var spacing: CGFloat = 6
    var minTile: CGFloat = 118

    private func columns(_ width: CGFloat, count: Int) -> Int {
        let fit = Int(((width + spacing) / (minTile + spacing)).rounded(.down))
        return max(1, min(perLine, fit, count))
    }

    private func lines(_ width: CGFloat, _ subviews: Subviews) -> (cols: Int, tile: CGFloat, heights: [CGFloat]) {
        let cols = columns(width, count: subviews.count)
        let tile = (width - spacing * CGFloat(cols - 1)) / CGFloat(cols)
        let heights = stride(from: 0, to: subviews.count, by: cols).map { start in
            subviews[start..<min(start + cols, subviews.count)].map { $0.sizeThatFits(ProposedViewSize(width: tile, height: nil)).height }.max() ?? 0
        }
        return (cols, tile, heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 900
        guard !subviews.isEmpty else { return CGSize(width: width, height: 0) }
        let l = lines(width, subviews)
        return CGSize(width: width, height: l.heights.reduce(0, +) + spacing * CGFloat(max(0, l.heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let l = lines(bounds.width, subviews)
        var y = bounds.minY
        for (n, start) in stride(from: 0, to: subviews.count, by: l.cols).enumerated() {
            for (i, index) in (start..<min(start + l.cols, subviews.count)).enumerated() {
                subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(i) * (l.tile + spacing), y: y), proposal: ProposedViewSize(width: l.tile, height: l.heights[n]))
            }
            y += l.heights[n] + spacing
        }
    }
}

/// Each group's colour, as its ring has it: those with a score in order on the rings' palette (or their own colour),
/// those without in their own colour or grey.
private func gradeGroupColors(_ groups: [CGGroup]) -> [String: Color] {
    var out: [String: Color] = [:]
    var graded = 0
    for g in groups {
        if g.pct != nil {
            out[g.id] = g.color.map { Color(hex: $0) } ?? NestedRings.palette[graded % NestedRings.palette.count]
            graded += 1
        } else {
            out[g.id] = g.color.map { Color(hex: $0) } ?? Color.secondary
        }
    }
    return out
}

/// The same for a course's groups as Grades lists them (in order: a group with no score yet has no ring).
private func gradeCategoryColors(_ cats: [GradeCategory]) -> [Color] {
    var out: [Color] = []
    var graded = 0
    for c in cats {
        if c.pct != nil {
            out.append(c.color.map { Color(hex: $0) } ?? NestedRings.palette[graded % NestedRings.palette.count])
            graded += 1
        } else {
            out.append(c.color.map { Color(hex: $0) } ?? Color.secondary)
        }
    }
    return out
}

/// An assignment's letter on the course's scale, from the score it has (or is tried at).
private func gradeLetter(_ r: CGRow, scale: [ScaleStep]) -> String? {
    guard let e = r.effective, r.possible > 0 else { return nil }
    let p = e / r.possible * 100
    return scale.first(where: { p >= $0.min })?.letter ?? scale.last?.letter
}

/// A day of the term GPA's history, with its figure and date as the engine writes them (2.99.33: "3.43", "Oct 12").
private struct DayGPA: Identifiable, Equatable {
    let id: Date
    let gpa: Double
    var gpaText: String? = nil
    var dateText: String? = nil
}

/// The term GPA's history, kept by the page day by day once tracking is on: a smooth line over its area, the goal as a
/// dashed rule. The pointer over it reads out that day's GPA.
private struct TrendCard: View {
    let points: [DayGPA]
    let range: ClosedRange<Double>
    let goal: Double
    @State private var hovered: DayGPA?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeading(text: "Trend", trailing: readout)
            chart
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }

    private var showsGoal: Bool { goal > 0 && range.contains(goal) }

    private var readout: String {
        if let h = hovered {
            // (planning-1) the day's GPA as the card above writes one: half up ("3.43", never 3.42 for 3.425)
            return "\(h.dateText ?? h.id.formatted(.dateTime.month(.abbreviated).day())) · \(h.gpaText ?? HalfUp.text(h.gpa, 2))"
        }
        let span = "\(HalfUp.text(range.lowerBound, 2)) – \(HalfUp.text(range.upperBound, 2))"
        return showsGoal ? "\(span) · dashed is your goal" : span
    }

    /// A GPA drawn inside the chart's scale (the readout says the real one).
    private func shown(_ v: Double) -> Double { min(max(v, range.lowerBound), range.upperBound) }

    private var chart: some View {
        Chart {
            ForEach(points) { p in
                AreaMark(x: .value("Day", p.id), yStart: .value("Low", range.lowerBound), yEnd: .value("GPA", shown(p.gpa)))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.25), Theme.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Day", p.id), y: .value("GPA", shown(p.gpa)))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
            if showsGoal {
                RuleMark(y: .value("Goal", goal))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.secondary)
            }
            if let h = hovered {
                RuleMark(x: .value("Day", h.id))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Color.secondary.opacity(0.5))
                PointMark(x: .value("Day", h.id), y: .value("GPA", shown(h.gpa)))
                    .foregroundStyle(Theme.accent)
                    .symbolSize(70)
            }
        }
        .chartYScale(domain: range)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            hover(at: location, proxy: proxy, geo: geo)
                        case .ended:
                            hovered = nil
                        }
                    }
            }
        }
        .frame(height: 150)
    }

    private func hover(at location: CGPoint, proxy: ChartProxy, geo: GeometryProxy) {
        guard let plot = proxy.plotFrame else { return }
        let x = location.x - geo[plot].origin.x
        guard let day = proxy.value(atX: x, as: Date.self) else { return }
        let nearest = points.min { abs($0.id.timeIntervalSince(day)) < abs($1.id.timeIntervalSince(day)) }
        if nearest != hovered { hovered = nearest }
    }
}

/// (1.3.69) A weighted course's grade broken down, as the web draws it: one bar, a piece a group, each as wide as its
/// share of the grade — filled in its colour once something in it is graded, a dashed outline until then. A piece
/// pointed at says its group and share, the others fading back.
struct GradeWeightBar: View {
    let groups: [CGGroup]
    let colors: [String: Color]
    @State private var hovered: String?

    private var bearing: [CGGroup] { groups.filter { ($0.weight ?? 0) > 0 } }

    var body: some View {
        let parts = bearing
        if parts.isEmpty {
            Text("No assignment group carries weight yet.")
                .font(.sFootnote)
                .foregroundStyle(.tertiary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    let gap: CGFloat = 3
                    let total = parts.reduce(0) { $0 + ($1.weight ?? 0) }
                    let room = max(0, geo.size.width - gap * CGFloat(parts.count - 1))
                    HStack(spacing: gap) {
                        ForEach(parts) { g in
                            piece(g).frame(width: max(4, room * CGFloat((g.weight ?? 0) / max(total, 0.0001))))
                        }
                    }
                }
                .frame(height: 14)
                caption(parts)
            }
            .animation(Motion.hover, value: hovered)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Grade breakdown: " + parts.map { "\($0.name) \(Self.percent($0.weight ?? 0))" }.joined(separator: ", "))
        }
    }

    @ViewBuilder
    private func piece(_ g: CGGroup) -> some View {
        let color = colors[g.id] ?? Color.secondary
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Group {
            if g.graded == true {
                shape.fill(color.gradient)
            } else {
                shape.strokeBorder(color.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .background(shape.fill(color.opacity(0.08)))
            }
        }
        .opacity(hovered == nil || hovered == g.id ? 1 : 0.35)
        .contentShape(shape)
        .onHover { on in
            if on { hovered = g.id } else if hovered == g.id { hovered = nil }
        }
        .help("\(g.name) · \(Self.percent(g.weight ?? 0)) of grade\(g.graded == true ? "" : " · nothing graded yet")")
    }

    /// Under the bar: the group pointed at (its share and score), else what the dashes mean when any piece has them.
    @ViewBuilder
    private func caption(_ parts: [CGGroup]) -> some View {
        if let id = hovered, let g = parts.first(where: { $0.id == id }) {
            HStack(spacing: 6) {
                Circle().fill(colors[g.id] ?? Color.secondary).frame(width: 7, height: 7)
                Text(g.name).font(.sFootnote.weight(.semibold)).lineLimit(1)
                Text("\(Self.percent(g.weight ?? 0)) of grade · \(g.graded == true ? (g.value ?? "–") : "nothing graded yet")")
                    .font(.sFootnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .transition(.opacity)
        }
    }

    static func percent(_ w: Double) -> String {
        HalfUp.percent(w) // ("57%", "28.5%": half up)
    }
}

/// One assignment group's line: its colour, its name, its weight and its score, and a bar filled to the score.
private struct CategoryLine: View {
    let name: String
    let weight: String?
    let value: String?
    let pct: Double?
    let color: Color
    var key: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(name) // (1.3.232: no dot — the bar under it is the group's colour)
                    .font(.sBody)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let weight, !weight.isEmpty {
                    Text(weight)
                        .font(.sFootnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(value ?? "–")
                    .font(.sBody.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: pct ?? 0))
            }
            GradeBar(value: pct.map { $0 / 100 }, color: color, height: 6, key: key)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Every graded assignment across the courses, by its letter: a switch of All, A, B, C, D and F with how many each holds
/// at the section's head, and the work under it in one card — the first ones, then all of it; (1.2) in two columns on
/// a wide window. A row clicked opens its assignment.
private struct ItemGradesCard: View {
    let items: [GradeItem]
    let counts: [String: Int]
    var columns: Int = 1
    @EnvironmentObject private var engine: Engine
    @State private var band = "all"
    @State private var showAll = false

    private static let letters = ["A", "B", "C", "D", "F"]

    private var total: Int { ItemGradesCard.letters.reduce(0) { $0 + (counts[$1] ?? 0) } }
    private var firstShown: Int { columns > 1 ? 16 : 12 }

    var body: some View {
        let picked = band == "all" ? items : items.filter { $0.band == band }
        let shown = showAll ? picked : Array(picked.prefix(firstShown))
        PageSection(title: "Item Grades", accessory: { picker }) {
            VStack(alignment: .leading, spacing: 0) {
                if shown.isEmpty {
                    EmptyNote(text: "No \(band) grades in your courses.", symbol: "line.3.horizontal.decrease.circle")
                        .padding(.horizontal, 8)
                }
                grid(shown)
                more(picked.count, shown: shown.count)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        .onChange(of: band) { _, _ in showAll = false }
    }

    private var picker: some View {
        Picker("Show grades by letter", selection: $band.animation(Motion.gentle)) {
            Text("All \(total)").tag("all")
            ForEach(ItemGradesCard.letters, id: \.self) { b in
                Text("\(b) \(counts[b] ?? 0)").tag(b)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    private func grid(_ shown: [GradeItem]) -> some View {
        let n = max(columns, 1)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 28, alignment: .top), count: n), alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, item in
                VStack(spacing: 0) {
                    if i >= n { RowDivider(inset: 30) }
                    row(item)
                }
            }
        }
    }

    private func row(_ item: GradeItem) -> some View {
        RowLink {
            engine.go(item.url, title: item.name)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color(hex: item.color))
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.sBody)
                        .lineLimit(1)
                    Text("\(item.course) · \(item.pctText)")
                        .font(.sCallout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                LetterChip(letter: item.band)
                Text(item.score)
                    .font(.sBody.weight(.medium))
                    .monospacedDigit()
                    .frame(minWidth: 72, alignment: .trailing)
            }
        }
        .contextMenu {
            if let u = item.url, !u.isEmpty {
                Button("Open") { engine.go(u, title: item.name) }
                Divider()
                Button("Open in \(engine.lmsName)") { engine.openWebScreen(u, title: item.name) }
                Button("Copy Link") { if let x = engine.absolute(u) { copyToPasteboard(x.absoluteString) } }
            }
        }
    }

    @ViewBuilder
    private func more(_ count: Int, shown: Int) -> some View {
        if count > shown {
            Button("Show All \(count)") { withAnimation(Motion.gentle) { showAll = true } }
                .buttonStyle(.link)
                .font(.sCallout)
                .padding(.horizontal, 8)
                .padding(.top, 10)
                .padding(.bottom, 4)
        } else if showAll && count > firstShown {
            Button("Show Fewer") { withAnimation(Motion.gentle) { showAll = false } }
                .buttonStyle(.link)
                .font(.sCallout)
                .padding(.horizontal, 8)
                .padding(.top, 10)
                .padding(.bottom, 4)
        }
    }
}

// MARK: - One course's grades

/// How a course's assignments are listed: by their group, or as one list by grade, due date or name.
private enum GradeSort: String, CaseIterable, Identifiable {
    case groups = "By Group", high = "Highest Grade", low = "Lowest Grade", due = "Due Date", name = "Name"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .groups: return "square.grid.2x2"
        case .high: return "arrow.down"
        case .low: return "arrow.up"
        case .due: return "calendar"
        case .name: return "textformat"
        }
    }
}

/// A what-if assignment the student adds to a group: its name and what it is out of (its score is tried as any other's).
private struct AddedWork: Identifiable, Hashable {
    let id: String
    let groupId: String
    var name: String
    var possible: Double
}

/// One course's grades (its Grades section): the total and each assignment group as rings inside rings, each group's
/// weight and score, and every assignment's mark — by group, or sorted by grade, due date or name. With What-If on,
/// every mark becomes a field to type a score into and each group takes what-if assignments; the total, the letter and
/// the term GPA follow, worked out by the grade rules the web screens use. Nothing is saved.
struct CourseGradesView: View {
    let courseId: String
    @EnvironmentObject private var engine: Engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var data: CourseGradesData?
    @State private var error: String?
    @State private var whatIf = false
    /// (1.3.216) The screenshot suite's -SimplWhatIf YES, and whether this copy of the screen has acted on it.
    private static let shotWhatIf = UserDefaults.standard.string(forKey: "SimplWhatIf") != nil
    @State private var shotWhatIfTried = false
    @State private var drafts: [String: String] = [:]
    @State private var added: [AddedWork] = []
    @State private var sort: GradeSort = .groups
    @State private var addingTo: CGGroup?
    @State private var applying: Task<Void, Never>?
    @State private var reads = 0
    @State private var wide = true
    /// (1.2) Room for the groups in two columns.
    @State private var twoColumns = false
    /// (1.3.78) Where what is shown first came from, for the console's open line (OpenClock).
    @State private var source = "fetched"
    /// (1.3.80) What the live checks know of the grades shown (LiveRefresh), and who holds them back while What-If is on.
    @State private var marks = LiveMarks()
    @State private var holdToken = UUID()
    /// (M11) How tall What-If's bar stands over the foot of the page, its gap under it included: the page leaves that
    /// much room under its last row, so the row scrolls clear of it.
    @State private var whatIfBarHeight: CGFloat = 0
    /// (1.3.232) The grading scale's popup, open.
    @State private var editingScale = false
    /// (1.3.239) The screenshot suite's -SimplScaleEditor YES: the grading scale's popup opened once the grades are in.
    private static let shotScale = UserDefaults.standard.bool(forKey: "SimplScaleEditor")
    @State private var shotScaleTried = false
    /// (M11) The screenshot suite's -SimplWhatIfFoot YES: the page scrolled to its foot under What-If's bar, and how far
    /// the last row ends above the bar said on the console (WhatIfFootProbe).
    private static let footShot = UserDefaults.standard.bool(forKey: "SimplWhatIfFoot")
    @FocusState private var focused: String?
    /// (1.3.232) Shown under the Grades page's course bar: the cards and the groups' work alone — no page of its own,
    /// no heading, no toolbar or title, no What-If bar at the window's foot (the total's card says it).
    let embedded: Bool

    // (written out: the state above is of this file's own types, which would keep a synthesized one in this file)
    init(courseId: String, embedded: Bool = false) {
        self.courseId = courseId
        self.embedded = embedded
    }

    var body: some View {
        Group {
            if embedded {
                if let d = data {
                    VStack(alignment: .leading, spacing: 22) {
                        overview(d)
                        assignments(d)
                    }
                    .font(.sBody)
                } else if error != nil {
                    LoadState(error: error) { Task { await load(fresh: true) } }
                        .frame(minHeight: 160)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                }
            } else if let d = data {
                Page {
                    ScreenHeading(title: sectionTitle, sub: headline(d), color: Color(hex: d.color))
                    overview(d)
                    assignments(d)
                    if whatIf {
                        // (M11) room under the last row for What-If's bar and 16 points more, less the page's own foot (40)
                        // and the room before this (22): the last group's weight was under the bar, with no way to
                        // scroll it clear
                        Color.clear
                            .frame(height: max(0, whatIfBarHeight + 16 - 40 - 22))
                            .background { if Self.footShot { WhatIfFootProbe(bar: whatIfBarHeight) } }
                            .accessibilityHidden(true)
                    }
                }
                .font(.sBody)
            } else {
                LoadState(error: error) { Task { await load(fresh: true) } }
            }
        }
        // (M11) floating over the page's foot, the page leaving room under its last row for it (it was a safe-area
        // inset, which the page's scroll view never made room for)
        .overlay(alignment: .bottom) {
            if whatIf, !embedded, let d = data {
                WhatIfBar(total: d.totalText, value: d.total, letter: d.letter, gpaIf: d.gpaIf, gpaIfText: d.gpaIfText)
                    .background {
                        GeometryReader { g in
                            Color.clear
                                .onAppear { whatIfBarHeight = g.size.height }
                                .onChange(of: g.size.height) { _, h in whatIfBarHeight = h }
                        }
                    }
                    .transition(slide(.bottom))
            }
        }
        .modifier(ScreenChrome(on: !embedded, title: sectionTitle, subtitle: data?.code ?? "", ready: data != nil, source: source, toolbar: { toolbarItems }))
        .floatingPopup("grading-scale:\(courseId)", title: "Grading Scale", isPresented: $editingScale) {
            if let d = data {
                GradingScaleSheet(courseID: courseId, course: d.code, scale: d.scale, own: d.scaleFrom == "own", words: d.scaleWords, back: d.scaleBack)
            }
        }
        .onAppear(perform: seed)
        .task(id: engine.dataVersion) {
            await load(fresh: true, animated: false)
            // (the screenshot suite: -SimplWhatIf YES turns What-If on once the grades are in, nothing typed. Each copy of the
            // screen does it once for itself — 1.3.216: the window can make the screen twice as it opens on a place, and a
            // flag taken once went to whichever copy loaded first, now and then the one put away, leaving What-If off on
            // the one in the picture; a copy put away, its task cancelled, takes nothing)
            if data != nil, !whatIf, !shotWhatIfTried, Self.shotWhatIf, !Task.isCancelled { shotWhatIfTried = true; setWhatIf(true) }
            if data != nil, !shotScaleTried, Self.shotScale, !Task.isCancelled { shotScaleTried = true; editingScale = true }
        }
        // (1.3.80) checked every ten minutes while it is on show — never while What-If is on: nothing changes under the
        // scores being tried, in this window or another
        .liveChecks("course grades", pace: .course, since: { marks.at }) { engine, age in try await liveCheck(engine, age) }
        .onChange(of: whatIf) { _, on in LiveHolds.shared.set("what-if", holdToken, on) }
        .onAppear { if whatIf { LiveHolds.shared.set("what-if", holdToken, true) } }
        .onDisappear { LiveHolds.shared.set("what-if", holdToken, false) }
        // (1.3.79: a popup over the window that never blocks it)
        .floatingPopup("whatif-add", title: "What-If Assignment", item: $addingTo) { g in
            AddWhatIfSheet(group: g, lmsName: engine.lmsName) { name, possible, score in
                addWhatIf(to: g, name: name, possible: possible, score: score)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Toggle(isOn: Binding(get: { whatIf }, set: { setWhatIf($0) })) {
                Label("What-If", systemImage: "wand.and.stars")
            }
            .toggleStyle(.button)
            .disabled(data == nil)
            .help(whatIfTip)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker("Sort By", selection: $sort.animation(Motion.snappy)) { // (each row slides to its new place)
                    ForEach(GradeSort.allCases) { s in
                        Label(s.rawValue, systemImage: s.symbol).tag(s)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .menuIndicator(.hidden)
            .help("Sort the assignments")
        }
        ToolbarItem(placement: .primaryAction) {
            CanvasMenu(url: "/courses/\(courseId)/grades", title: data.map { "\($0.code) · \(sectionTitle)" } ?? sectionTitle)
        }
    }

    /// The section's name as the course's own tabs give it (Grades, unless the course calls it otherwise).
    private var sectionTitle: String {
        engine.sections["courses/\(courseId)"]?.first(where: { $0.kind == "grades" })?.label ?? "Grades"
    }

    private var whatIfTip: String {
        whatIf ? "Turn What-If off: your real scores come back" : "What-If: try scores and see where your grade would land"
    }

    /// (planning-4, planning-29) "F26-MATH 021 20 · 7 of 18 graded": the course's other name only when it says something
    /// new, and the Grades overview's own graded count (it counted the rows with a score here, and read 7 where the
    /// overview read 8).
    private func headline(_ d: CourseGradesData) -> String {
        var parts = [d.code]
        if let alt = d.altName {
            if let a = PreviewFormat.text(alt) { parts.append(a) }
        } else if let n = d.name, !n.isEmpty, n != d.code {
            parts.append(n) // (a page from before 2.99.33)
        }
        if let t = PreviewFormat.text(d.gradedText) {
            parts.append(t)
        } else {
            let real = d.rows.filter { $0.added != true }
            if !real.isEmpty { parts.append("\(real.filter { $0.earned != nil }.count) of \(real.count) graded") }
        }
        return parts.joined(separator: " · ")
    }

    private func slide(_ edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: edge))
    }

    // MARK: - The total and the groups

    /// (1.3.232) The total, a small card on the left (with What-If's switch under it), and the weights beside it; one
    /// over the other only on a very narrow window.
    private func overview(_ d: CourseGradesData) -> some View {
        let colors = groupColors(d)
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 18)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
        return layout {
            totalCard(d)
                .frame(width: wide ? 300 : nil)
            groupsCard(d, colors: colors)
        }
        .fixedSize(horizontal: false, vertical: true) // (the two cards as tall as the taller)
        .widthGate(620, wide: $wide)
        .widthGate(900, wide: $twoColumns)
    }

    private func totalCard(_ d: CourseGradesData) -> some View {
        let color = Color(hex: d.color)
        let rings = NestedRings.bands(total: d.total, color: whatIf ? .orange : color, groups: d.groups.map { (pct: $0.pct, color: $0.color) }, limit: 4)
        // (1.3.236) nothing in it wider than the card: the target on its own line, not beside the rings — the menu, sized
        // for "No Target", pushed the card 15 points past its column on either side, over the gap to the groups' card
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                NestedRings(bands: rings, outerWidth: 10, innerWidth: 6.5, gap: 2.5, key: "course-grades:\(courseId)")
                    .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(d.totalText)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText(value: d.total ?? 0))
                    if let l = d.letter {
                        Text(whatIf ? "\(l) with what-if" : l)
                            .font(.sTitle3)
                            .foregroundStyle(whatIf ? Color.orange : color)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            targetRow(d)
            notes(d)
            Divider()
            scaleBlock(d)
            // (1.3.236) What-If at the card's foot: the card is as tall as the groups' beside it, and the room goes here
            Spacer(minLength: 0)
            Divider()
            whatIfControl(d)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(tint: whatIf ? .orange : nil)
    }

    private func targetRow(_ d: CourseGradesData) -> some View {
        HStack(spacing: 8) {
            Text("Target")
                .font(.sCallout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            targetPicker(d)
        }
    }

    private func targetPicker(_ d: CourseGradesData) -> some View {
        Picker("Target", selection: Binding(get: { d.target ?? "" }, set: { setTarget($0) })) {
            Text("No Target").tag("")
            if let t = d.target, !d.scale.contains(where: { $0.letter == t }) {
                Text(t).tag(t) // (a target the scale has no letter for, as Pass/Fail: still shown as chosen)
            }
            ForEach(d.scale, id: \.letter) { s in
                Text(s.letter).tag(s.letter)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .help("The grade you are aiming for in this course")
    }

    /// (1.3.232) The grading scale under the rings: each letter and where it starts, where the scale comes from, and Edit
    /// under it (the scale's popup).
    private func scaleBlock(_ d: CourseGradesData) -> some View {
        let steps = d.scale.filter { $0.letter != "F" && $0.min <= 100 }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Grading Scale")
                    .font(.sCaption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 6)
                if let w = d.scaleWords, !w.isEmpty {
                    Text(w)
                        .font(.sCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            ScaleLine(steps: steps)
            Button("Edit") { editingScale = true }
                .glassButton()
                .controlSize(.small)
                .help("Set where each letter starts")
        }
    }

    /// (1.3.232) No words about what the figure is ("Canvas's total…", "Final so far…"): the one note kept is the student's
    /// own weights, which make the figure differ from the school's.
    @ViewBuilder
    private func notes(_ d: CourseGradesData) -> some View {
        if let note = d.note, note.localizedCaseInsensitiveContains("own weights") {
            Text(note)
                .font(.sCallout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func groupsCard(_ d: CourseGradesData, colors: [String: Color]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeading(text: "Assignment Groups", trailing: d.weighted == true ? "Weighted" : nil)
            if d.groups.isEmpty {
                EmptyNote(text: "No assignment groups.", symbol: "square.stack")
            } else if d.weighted == true {
                GradeWeightBar(groups: d.groups, colors: colors).padding(.top, 2)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(d.groups) { g in
                    CategoryLine(name: g.name, weight: g.weightText, value: g.value, pct: g.pct, color: colors[g.id] ?? Color.secondary, key: "course-grades:\(courseId)#\(g.id)")
                }
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }

    /// Each group's colour, as its ring has it (`gradeGroupColors`).
    private func groupColors(_ d: CourseGradesData) -> [String: Color] {
        gradeGroupColors(d.groups)
    }

    // MARK: - What-if

    /// What-If's switch at the foot of the total's card (1.2: no card of its own), and the term GPA it would make.
    private func whatIfControl(_ d: CourseGradesData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                // (1.3.233) What-If's mark: its wand, white on an orange tile, as the web draws it
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(LinearGradient(colors: [Color(red: 1, green: 0.70, blue: 0.25), .orange], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text("What-If Scores") // (1.3.232: its name alone)
                    .font(.sBody.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .help(whatIf ? "Type a score into any assignment, or add one. Nothing is saved." : "Try scores and see where your grade would land.")
                Spacer(minLength: 8)
                Toggle("What-If Scores", isOn: Binding(get: { whatIf }, set: { setWhatIf($0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(.orange)
                    .tourSpot(.whatIfSwitch)
            }
            if whatIf && (d.gpaIf != nil || !drafts.isEmpty || !added.isEmpty) {
                // (1.3.232: the card is small now — the GPA over Clear when they do not fit side by side)
                ViewThatFits(in: .horizontal) { whatIfFoot(d, AnyLayout(HStackLayout(spacing: 8))); whatIfFoot(d, AnyLayout(VStackLayout(alignment: .leading, spacing: 6))) }
                .font(.sCallout)
                .transition(slide(.top))
            }
        }
    }

    private func whatIfFoot(_ d: CourseGradesData, _ layout: AnyLayout) -> some View {
        layout {
            if let g = d.gpaIf {
                // (planning-1) the term GPAs as the engine writes them, half up: the one beside "now" is the Grades
                // screen's own figure
                HStack(spacing: 6) {
                    Text("Term GPA would be")
                    Text(PreviewFormat.text(d.gpaIfText) ?? HalfUp.text(g, 2))
                        .bold()
                        .monospacedDigit()
                        .contentTransition(.numericText(value: g))
                    if let now = PreviewFormat.text(d.gpaText) ?? d.gpa.map({ HalfUp.text($0, 2) }) {
                        Text("(now \(now))")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !drafts.isEmpty || !added.isEmpty {
                Button(role: .destructive) { reset() } label: {
                    Label("Clear", systemImage: "arrow.uturn.backward")
                }
                .fixedSize()
                .help("Clear the what-if scores")
            }
        }
    }

    // MARK: - The assignments

    /// The assignments: by group — (1.2) the groups in two columns on a wide window, balanced, in their order — or as
    /// one list sorted.
    @ViewBuilder
    private func assignments(_ d: CourseGradesData) -> some View {
        let colors = groupColors(d)
        if d.rows.isEmpty && !whatIf {
            CardSection(title: "Assignments") {
                EmptyNote(text: "Nothing with points in this course yet.", symbol: "doc.text")
                    .padding(.horizontal, 8)
            }
        } else if sort == .groups {
            let shown = d.groups.filter { g in whatIf || d.rows.contains(where: { $0.groupId == g.id }) }
            if twoColumns && shown.count > 1 {
                let halves = balancedSplit(shown) { g in d.rows.filter { $0.groupId == g.id }.count + 3 }
                HStack(alignment: .top, spacing: 22) {
                    groupColumn(halves.left, d, colors: colors)
                    groupColumn(halves.right, d, colors: colors)
                }
            } else {
                groupColumn(shown, d, colors: colors)
            }
        } else {
            CardSection(title: "All Assignments", trailing: sort.rawValue) {
                rowList(sorted(d), d, colors: colors, showGroup: true)
                if whatIf && !d.groups.isEmpty { addMenu(d) }
            }
        }
    }

    private func groupColumn(_ groups: [CGGroup], _ d: CourseGradesData, colors: [String: Color]) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(groups) { g in
                groupSection(g, rows: d.rows.filter { $0.groupId == g.id }, d, colors: colors)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func groupSection(_ g: CGGroup, rows: [CGRow], _ d: CourseGradesData, colors: [String: Color]) -> some View {
        let meta = [g.weightText, g.value].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        // (1.3.232) the group's colour the ground of its card, in place of a dot by every row
        return CardSection(title: g.name, trailing: meta, tint: colors[g.id]) {
            rowList(rows, d, colors: colors, showGroup: false)
            if whatIf {
                Button { addingTo = g } label: {
                    Label("Add What-If Assignment", systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 8)
                .padding(.top, rows.isEmpty ? 2 : 8)
                .transition(slide(.top))
            }
            if let detail = g.detail, !detail.isEmpty {
                Text(detail)
                    .font(.sFootnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.top, 8)
            }
        }
    }

    /// In a sorted list, a what-if assignment is added to the group picked here.
    private func addMenu(_ d: CourseGradesData) -> some View {
        Menu {
            ForEach(d.groups) { g in
                Button(g.name) { addingTo = g }
            }
        } label: {
            Label("Add What-If Assignment", systemImage: "plus.circle")
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .fixedSize()
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }

    @ViewBuilder
    private func rowList(_ rows: [CGRow], _ d: CourseGradesData, colors: [String: Color], showGroup: Bool) -> some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
            if i > 0 { RowDivider(inset: 8) }
            row(r, d, color: colors[r.groupId] ?? Color(hex: d.color), showGroup: showGroup)
        }
    }

    @ViewBuilder
    private func row(_ r: CGRow, _ d: CourseGradesData, color: Color, showGroup: Bool) -> some View {
        if whatIf {
            rowContent(r, d, color: color, showGroup: showGroup) // (the score field takes the clicks)
                .padding(.horizontal, 8)
                .padding(.vertical, 9)
                .contextMenu { rowMenu(r) }
        } else {
            RowLink {
                if let u = r.url { engine.go(u, title: r.name) }
            } label: {
                rowContent(r, d, color: color, showGroup: showGroup)
            }
            .contextMenu { rowMenu(r) }
        }
    }

    private func rowContent(_ r: CGRow, _ d: CourseGradesData, color: Color, showGroup: Bool) -> some View {
        let tried = r.hypothetical == true || r.added == true
        let group = showGroup ? d.groups.first(where: { $0.id == r.groupId })?.name : nil
        return HStack(spacing: 12) {
            // (1.3.232) no dot: the group's colour is its card's ground. A what-if one keeps its wand
            if r.added == true {
                Image(systemName: "wand.and.stars")
                    .font(.sCallout.weight(.semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 18)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(r.name)
                    .font(.sBody)
                    .lineLimit(2)
                    .foregroundStyle(r.dropped == true ? .secondary : .primary)
                facts(r, group: group)
            }
            Spacer(minLength: 8)
            if whatIf && r.counted != false {
                scoreField(r, tried: tried)
            } else {
                score(r, d)
            }
            if whatIf { rowAction(r) }
        }
        .contentShape(Rectangle())
    }

    /// Under an assignment's name: Missing, Late or Excused, Dropped, its group (in a sorted list) and when it is due.
    @ViewBuilder
    private func facts(_ r: CGRow, group: String?) -> some View {
        let badge = (r.badge ?? "").isEmpty ? nil : r.badge
        let line = [group, r.dueText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        if badge != nil || r.dropped == true || !line.isEmpty {
            HStack(spacing: 6) {
                if let badge { StatusChip(text: badge, tone: CourseGradesView.tone(badge)) }
                if r.dropped == true { StatusChip(text: "Dropped") }
                if !line.isEmpty {
                    Text(line)
                        .font(.sFootnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func score(_ r: CGRow, _ d: CourseGradesData) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            HStack(spacing: 6) {
                if let l = letter(r, d) { LetterChip(letter: l) }
                Text(r.scoreText)
                    .font(.sBody.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(r.effective == nil ? Color.secondary : Color.primary)
                    .contentTransition(.numericText(value: r.effective ?? 0))
            }
            if let g = r.grade, !g.isEmpty {
                Text(g)
                    .font(.sFootnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 120, alignment: .trailing)
    }

    /// A what-if score typed straight into the row: the score, then what it is out of. Return tries it at once.
    private func scoreField(_ r: CGRow, tried: Bool) -> some View {
        let real = r.effective.map { CourseGradesView.num($0) } ?? ""
        return HStack(spacing: 6) {
            TextField("–", text: Binding(
                get: { drafts[r.id] ?? real },
                set: { v in
                    guard v != (drafts[r.id] ?? real) else { return } // (a field ending its edit hands back what it had: no score tried)
                    drafts[r.id] = v
                    scheduleApply()
                    MacTour.shared.did(.whatIfEdited) // (the tour's "Change a score")
                }
            ))
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .font(.sBody.weight(tried ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(tried ? Color.orange : Color.primary)
            .focused($focused, equals: r.id)
            .frame(width: 66)
            .tourSpot(.whatIfScore)
            .onSubmit { applyNow() }
            .onExitCommand { focused = nil }
            .accessibilityLabel("What-if score for \(r.name), out of \(CourseGradesView.num(r.possible))")
            Text("/ \(CourseGradesView.num(r.possible))")
                .font(.sCallout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .leading)
                .accessibilityHidden(true)
        }
        .frame(minWidth: 120, alignment: .trailing)
    }

    /// While What-If is on, a row's own undo: remove a what-if assignment, or go back to the real score.
    @ViewBuilder
    private func rowAction(_ r: CGRow) -> some View {
        if r.added == true {
            Button { remove(r) } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .frame(width: 22, height: 22)
            .help("Remove this what-if assignment")
            .accessibilityLabel("Remove \(r.name)")
        } else if drafts[r.id] != nil {
            Button { useReal(r) } label: {
                Image(systemName: "arrow.uturn.backward.circle").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .frame(width: 22, height: 22)
            .help("Use my real score")
            .accessibilityLabel("Use my real score for \(r.name)")
        } else {
            Color.clear.frame(width: 22, height: 22)
        }
    }

    @ViewBuilder
    private func rowMenu(_ r: CGRow) -> some View {
        if let u = r.url {
            Button("Open Assignment") { engine.go(u, title: r.name) }
        }
        if r.added == true {
            Button("Remove What-If Assignment") { remove(r) }
        } else if drafts[r.id] != nil {
            Button("Use My Real Score") { useReal(r) }
        }
        if let u = r.url {
            Divider()
            Button("Open in \(engine.lmsName)") { engine.openWebScreen(u, title: r.name) }
            Button("Copy Link") { if let x = engine.absolute(u) { copyToPasteboard(x.absoluteString) } }
        }
    }

    private func sorted(_ d: CourseGradesData) -> [CGRow] {
        func pct(_ r: CGRow) -> Double? {
            guard let e = r.effective, r.possible > 0 else { return nil }
            return e / r.possible * 100
        }
        switch sort {
        case .high, .low:
            let highest = sort == .high
            var graded: [(row: CGRow, pct: Double)] = []
            for r in d.rows {
                if let p = pct(r) { graded.append((row: r, pct: p)) }
            }
            graded.sort { highest ? $0.pct > $1.pct : $0.pct < $1.pct }
            return graded.map { $0.row } + d.rows.filter { pct($0) == nil }
        case .due:
            return d.rows.sorted { ($0.due ?? "9999") < ($1.due ?? "9999") }
        case .name:
            return d.rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .groups:
            return d.rows
        }
    }

    private func letter(_ r: CGRow, _ d: CourseGradesData) -> String? {
        guard let e = r.effective, r.possible > 0 else { return nil }
        let p = e / r.possible * 100
        return d.scale.first(where: { p >= $0.min })?.letter ?? d.scale.last?.letter
    }

    /// Points as Canvas writes them: whole numbers bare, others as short as they go.
    static func num(_ v: Double) -> String {
        !v.isFinite ? "–" : v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(format: "%g", v)
    }

    static func tone(_ badge: String) -> String {
        switch badge {
        case "Missing": return "bad"
        case "Late": return "warn"
        case "Excused": return "info"
        default: return ""
        }
    }

    // MARK: - Doing

    private func setWhatIf(_ on: Bool) {
        guard on != whatIf else { return }
        MacTour.shared.did(on ? .whatIfOn : .whatIfOff) // (the tour's what-if steps)
        applying?.cancel()
        if !on { focused = nil }
        withAnimation(Motion.snappy) {
            whatIf = on
            if !on {
                drafts = [:]
                added = []
            }
        }
        Task { await load() }
    }

    /// A score typed: tried once typing pauses.
    private func scheduleApply() {
        applying?.cancel()
        applying = Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    private func applyNow() {
        applying?.cancel()
        applying = nil
        Task { await load() }
    }

    private func useReal(_ r: CGRow) {
        drafts.removeValue(forKey: r.id)
        Task { await load() }
    }

    private func remove(_ r: CGRow) {
        added.removeAll { $0.id == r.id }
        drafts.removeValue(forKey: r.id)
        Task { await load() }
    }

    private func reset() {
        focused = nil
        applying?.cancel()
        drafts = [:]
        added = []
        Task { await load() }
    }

    private func addWhatIf(to g: CGGroup, name: String, possible: Double, score: Double?) {
        let id = "whatif-\(UUID().uuidString.prefix(8))"
        added.append(AddedWork(id: id, groupId: g.id, name: name, possible: possible))
        drafts[id] = score.map { CourseGradesView.num($0) } ?? ""
        Task { await load() }
    }

    private func setTarget(_ letter: String) {
        let before = data?.target
        let next: String? = letter.isEmpty ? nil : letter
        guard before != next else { return }
        withAnimation(Motion.snappy) { data?.target = next }
        Task {
            let ok = await engine.act("setTarget", letter.isEmpty ? ["id": courseId] : ["id": courseId, "letter": letter])
            if !ok { withAnimation(Motion.snappy) { data?.target = before } }
            await load(fresh: true) // (the page keeps a course's target with its groups: read afresh, or the old one comes back)
            engine.changed()
        }
    }

    /// (1.3.80) The live check (LiveRefresh): the course's real grades asked again with the check's age — only while
    /// nothing is tried (What-If on holds every check back) — and a new answer put in place: a grade that came lands in
    /// its row, the rings and the total move to it, the rest stays as it is.
    private func liveCheck(_ engine: Engine, _ age: Double) async throws -> LiveFound {
        guard !whatIf, drafts.isEmpty, added.isEmpty, let shown = data,
              let c = try await engine.liveCheck("courseGrades", Self.firstRead(courseId), as: CourseGradesData.self, shown: shown, marks: marks, maxAge: age) else {
            marks.at = Date()
            return .unchanged
        }
        return LiveFound(parts: ["grades"]) {
            guard !whatIf, drafts.isEmpty, added.isEmpty else { return } // (What-If turned on meanwhile: never undone)
            c.put {
                withAnimation(LiveRefresh.motion) {
                    data = c.value
                    error = nil
                }
            }
            marks.at = Date()
        }
    }

    /// (1.3.78) The read a course's grades open on (nothing tried, nothing added, What-If off), as reading ahead asks it.
    static func firstRead(_ courseId: String) -> [String: Any] {
        ["id": courseId, "tried": [String: Any](), "added": [[String: Any]](), "on": false, "fresh": true]
    }

    /// (1.3.78) This session's answer at once (read ahead, or from a visit before), while nothing is tried.
    private func seed() {
        guard data == nil, drafts.isEmpty, added.isEmpty, !whatIf,
              let held = engine.recent("courseGrades", Self.firstRead(courseId), as: CourseGradesData.self) else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { data = held.value }
        source = "cached"
    }

    /// The course's grades with the scores tried and the assignments added. `animated`: the answer to something just done
    /// (rings move, numbers roll); a first read or a reload is a redraw. Only the latest read is shown. (1.3.78) A first
    /// read or a reload is answered by this session's answer while it is fresh.
    private func load(fresh: Bool = false, animated: Bool = true) async {
        reads += 1
        let read = reads
        var tried: [String: Any] = [:]
        for (k, v) in drafts {
            tried[k] = v.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        }
        let extra: [[String: Any]] = added.map { ["id": $0.id, "groupId": $0.groupId, "name": $0.name, "possible": $0.possible] }
        let args: [String: Any] = ["id": courseId, "tried": tried, "added": extra, "on": whatIf, "fresh": fresh]
        if !animated { seed() }
        do {
            let d = try await (animated
                ? engine.call("courseGrades", args, as: CourseGradesData.self)
                : engine.read("courseGrades", args, as: CourseGradesData.self))
            guard read == reads else { return }
            if animated && data != nil {
                withAnimation(Motion.snappy) {
                    data = d
                    error = nil
                }
            } else {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    data = d
                    error = nil
                }
            }
            // (1.3.80: the real grades shown — nothing tried — are the answer a live check asks after)
            if !whatIf, drafts.isEmpty, added.isEmpty { marks.shown("courseGrades", Self.firstRead(courseId), by: engine) }
        } catch {
            guard read == reads else { return }
            if data == nil { self.error = error.localizedDescription }
        }
    }
}

/// (M11, the screenshot suite: -SimplWhatIfFoot YES) In the room under the last row of a course's grades with What-If
/// on: the page scrolled to its foot once it is laid out, and how far its last row then ends above What-If's bar said on
/// the console — "grades what-if: at the page's foot the last row ends 16 pt above the bar" — for mac-shots.sh's
/// whatif_check.
private struct WhatIfFootProbe: NSViewRepresentable {
    /// What-If's bar, the gap under it included.
    let bar: CGFloat

    func makeNSView(context: Context) -> WhatIfFootView { WhatIfFootView() }

    func updateNSView(_ v: WhatIfFootView, context: Context) {
        v.bar = bar
        v.look()
    }
}

private final class WhatIfFootView: NSView {
    var bar: CGFloat = 0
    private var asked = false
    /// Each look's own number: a look begun again (the probe put back in the page) leaves the one before it unanswered.
    private var round = 0
    private var losses = 0

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { asked = false } // (taken out of the page: looked at again once it is back in one)
        look()
    }

    /// Once, when the bar has been measured: the page scrolled to its foot, then where the last row ends — in the
    /// window's own space, upward: 22 points over this room's top (the page's room between two parts), against the bar's
    /// top over the foot of the scroll view.
    func look() {
        guard !asked, bar > 0, window != nil else { return }
        asked = true
        round += 1
        settle(1, last: -1, wait: 1.5, round: round)
    }

    /// Scrolled to the foot again until the page stops growing under it: rows laid out as they come into sight push the
    /// foot further down (once scrolled, the page had grown by the time it was measured, and the last row was read under
    /// the bar), and again if it grew in the wait before it was measured. Ten tries at most; then measured, and whether it
    /// was at the foot said with it.
    private func settle(_ tries: Int, last: CGFloat, wait: Double, round: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, round == self.round else { return }
            guard self.window != nil, let sv = self.enclosingScrollView, let doc = sv.documentView else { self.lost(); return }
            let clip = sv.contentView
            let tall = doc.frame.height
            let most = max(0, tall - clip.bounds.height)
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: doc.isFlipped ? most : 0))
            sv.reflectScrolledClipView(clip)
            if abs(tall - last) > 0.5 && tries < 10 { self.settle(tries + 1, last: tall, wait: 0.4, round: round); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, round == self.round else { return }
                guard self.window != nil, let sv = self.enclosingScrollView, let doc = sv.documentView else { self.lost(); return }
                let clip = sv.contentView
                let atFoot = doc.isFlipped ? clip.bounds.maxY >= doc.frame.height - 1 : clip.bounds.minY <= 1
                // (grown again in the wait: scrolled to the new foot and measured again)
                if !atFoot && tries < 10 { self.settle(tries + 1, last: -1, wait: 0.1, round: round); return }
                let foot = sv.convert(sv.bounds, to: nil).minY
                let rowEnd = self.convert(self.bounds, to: nil).maxY + 22
                NSLog("[Simpl] grades what-if: at the page's foot the last row ends %ld pt above the bar (%@, %ld scrolls)",
                      Int((rowEnd - (foot + self.bar)).rounded()), atFoot ? "at the foot" : "not at the foot", tries)
            }
        }
    }

    /// Out of its page (or its scroll view) before it was measured, as the grades are drawn again: said, and looked at
    /// again once it is back — five times at most, so a page that never keeps it says so instead of nothing.
    private func lost() {
        losses += 1
        NSLog("[Simpl] grades what-if: the probe left the page before it was measured (%@, %@; %ld)",
              window == nil ? "no window" : "in its window", enclosingScrollView == nil ? "no scroll view" : "in its scroll view", losses)
        asked = false
        guard losses < 5, window != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.look() }
    }
}

/// While What-If is on, the total it gives (and the term GPA it would make) at the window's foot, so it stays in sight
/// while scores are typed far down the list.
private struct WhatIfBar: View {
    let total: String
    let value: Double?
    let letter: String?
    let gpaIf: Double?
    /// The term GPA with what-if as the engine writes it ("3.50").
    var gpaIfText: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Label("What-If", systemImage: "wand.and.stars")
                .font(.sBody.weight(.semibold))
                .foregroundStyle(.orange)
            Text(total)
                .font(.sHeadline)
                .monospacedDigit()
                .contentTransition(.numericText(value: value ?? 0))
            if let letter { LetterChip(letter: letter) }
            if let g = gpaIf {
                Divider().frame(height: 16)
                Text("Term GPA \(PreviewFormat.text(gpaIfText) ?? HalfUp.text(g, 2))")
                    .font(.sBody)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: g))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassCapsule(tint: Color.orange.opacity(0.12)) // (1.2) floating glass, as the system's own bars
        .padding(.bottom, 16)
        .accessibilityElement(children: .combine)
    }
}

/// A what-if assignment for a group: its name, the score to try and what it is out of, in a small sheet. Nothing is
/// saved to Canvas.
private struct AddWhatIfSheet: View {
    let group: CGGroup
    /// The school's site by name (Engine.lmsName), for the note that nothing is saved to it.
    let lmsName: String
    let add: (String, Double, Double?) -> Void
    /// (1.3.79) Its popup over the window, which Cancel and Add close.
    @Environment(\.popup) private var dismiss
    @State private var name = ""
    @State private var score = ""
    @State private var possible = "100"
    @FocusState private var focus: Field?

    /// The sheet's fields, for the one that starts focused.
    private enum Field { case name, score, possible }

    init(group: CGGroup, lmsName: String, add: @escaping (String, Double, Double?) -> Void) {
        self.group = group
        self.lmsName = lmsName
        self.add = add
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text("What-if assignment"))
                        .focused($focus, equals: .name)
                    TextField("Score", text: $score, prompt: Text("Optional"))
                        .focused($focus, equals: .score)
                    TextField("Out of", text: $possible, prompt: Text("Points"))
                        .focused($focus, equals: .possible)
                } header: {
                    Text("What-If Assignment")
                } footer: {
                    Text(footnote)
                        .font(.sCallout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .glassButton()
                Button("Add") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .glassButton(prominent: true)
                    .disabled(points == nil)
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
        .font(.sBody)
        .frame(minWidth: 420, idealWidth: 460, minHeight: 320, idealHeight: 340)
        .onAppear { focus = .name }
    }

    private static func number(_ s: String) -> Double? {
        guard let v = Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)), v.isFinite else { return nil }
        return v
    }

    /// What it is out of, when that is more than nothing.
    private var points: Double? {
        guard let p = AddWhatIfSheet.number(possible), p > 0 else { return nil }
        return p
    }

    private var footnote: String {
        let weight = group.weightText.map { $0.isEmpty ? "" : " (\($0))" } ?? ""
        let counts = "Counts in \(group.name)\(weight). Nothing is saved to \(lmsName)."
        guard let p = points, let s = AddWhatIfSheet.number(score) else { return counts }
        return "\(HalfUp.percent(s / p * 100)). " + counts // (half up, as every percent is written)
    }

    private func submit() {
        guard let p = points else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        add(n.isEmpty ? "What-if assignment" : n, p, AddWhatIfSheet.number(score))
        dismiss()
    }
}

// MARK: - Pieces

/// (1.3.78) A figure rounded as every app and the engine round one: half up on its decimal value — 3.425 is 3.43 and
/// 81.25 is 81.3 — where "%.2f" on the double reads 3.425 (held as 3.42499…) as 3.42 and a true tie to even. The
/// screen's own figures (the goal as it moves, the gap beside it, a typed what-if's percent) are written with it; a
/// figure the engine sends ready (`gpaText`, `pctText`) is shown as it comes.
enum HalfUp {
    /// `v` rounded half up (away from zero) at `places` decimals, read from its shortest decimal form.
    static func value(_ v: Double, _ places: Int) -> Double {
        guard v.isFinite, var d = Decimal(string: "\(v)", locale: Locale(identifier: "en_US_POSIX")) else { return v }
        var out = Decimal()
        NSDecimalRound(&out, &d, places, .plain)
        return NSDecimalNumber(decimal: out).doubleValue
    }

    /// Always `places` decimals: "3.43", "4.00".
    static func text(_ v: Double, _ places: Int) -> String {
        String(format: "%.\(places)f", value(v, places))
    }

    /// A percent to one decimal, a trailing ".0" dropped, as the engine writes one: "81.3%", "92%".
    static func percent(_ v: Double) -> String {
        let t = text(v, 1)
        return (t.hasSuffix(".0") ? String(t.dropLast(2)) : t) + "%"
    }
}

/// (planning-15) Why a course has no score, where its letter would be — "Hidden by instructor" (a slashed eye) or "No
/// grade yet" — never a bare "N/A" beside a line that says work is graded. The pointer on it says what it means.
private struct WhyNote: View {
    let text: String
    let hidden: Bool

    var body: some View {
        Label(text, systemImage: hidden ? "eye.slash" : "clock")
            .font(.sFootnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(hidden
                  ? "The instructor hides this course’s total, so there is no score to show. The term GPA leaves it out."
                  : "Nothing in this course has a score yet. The term GPA leaves it out until it has one.")
    }
}

/// A letter grade on a wash of its letter's colour, as the web's grade tags.
private struct LetterChip: View {
    let letter: String

    var body: some View {
        let color = LetterChip.color(String(letter.prefix(1)))
        Text(letter)
            .font(.sFootnote.weight(.bold))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .frame(minWidth: 28)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }

    /// A letter's colour: A green, B teal, C yellow (darker in light, to be read on white), D orange, F red; anything
    /// else (Pass, Complete) grey.
    static func color(_ band: String) -> Color {
        switch band {
        case "A": return .green
        case "B": return .teal
        case "C": return yellow
        case "D": return .orange
        case "F", "E": return .red
        default: return .secondary
        }
    }

    private static let yellow = Theme.dynamic(light: NSColor(srgbRed: 0.72, green: 0.53, blue: 0, alpha: 1), dark: .systemYellow)
}

/// A bar filled to a share (a group's score, the GPA out of 4) in its colour. It fills once, on the house spring, when it
/// first appears, and moves from where it is when the share changes, as the rings do. `mark` draws a tick across it
/// (the goal).
private struct GradeBar: View {
    let value: Double? // 0…1; nil draws the track alone
    let color: Color
    var height: CGFloat = 6
    var mark: Double? = nil
    var key: String? = nil
    @MainActor private static var filled = Set<String>()
    @State private var shown: Double = 0
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var target: Double { min(max(value ?? 0, 0), 1) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.16))
                Capsule()
                    .fill(color)
                    .frame(width: shown > 0 ? max(w * CGFloat(shown), height) : 0)
            }
            .frame(width: w, height: geo.size.height, alignment: .leading)
            .overlay(alignment: .leading) {
                if let mark {
                    Capsule()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 2, height: height + 6)
                        .offset(x: GradeBar.offset(of: mark, in: w))
                }
            }
        }
        .frame(height: height)
        .onAppear {
            guard !appeared else { return }
            appeared = true
            let seen = key.map { !GradeBar.filled.insert($0).inserted } ?? false
            if reduceMotion || seen { shown = target } else { withAnimation(Motion.fill.delay(0.05)) { shown = target } }
        }
        .onChange(of: target) { _, t in
            if reduceMotion { shown = t } else { withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { shown = t } }
        }
        .accessibilityHidden(true)
    }

    /// Where the tick for `mark` (0…1) stands on a bar `width` wide: centred on its place, never past either end.
    private static func offset(of mark: Double, in width: CGFloat) -> CGFloat {
        let share = CGFloat(min(max(mark, 0), 1))
        let x = width * share - 1
        return min(max(x, 0), max(width - 2, 0))
    }
}


/// (1.3.232) A grading scale as a line in the letters' colours, F at the left to A+ at the right: each letter on its
/// stretch, as wide as the points it covers, and where it starts under it.
private struct ScaleLine: View {
    let steps: [ScaleStep]

    private struct Part: Identifiable {
        let letter: String
        let from: Double
        let to: Double
        var id: String { letter }
    }

    private var parts: [Part] {
        let up = steps.sorted { $0.min < $1.min }
        let low = up.first?.min ?? 60
        let lo = max(0, ((low - 5) / 5).rounded(.down) * 5)
        var out = [Part(letter: "F", from: lo, to: low)]
        for (i, s) in up.enumerated() { out.append(Part(letter: s.letter, from: s.min, to: i + 1 < up.count ? up[i + 1].min : 100)) }
        return out
    }

    private func shade(_ l: String) -> Double {
        if l == "F" { return 0.3 }
        if l.hasSuffix("+") { return 0.85 }
        if l.hasSuffix("−") || l.hasSuffix("-") { return 0.4 }
        return 0.62
    }

    var body: some View {
        let ps = parts
        let lo = ps.first?.from ?? 50
        let span = max(1, 100 - lo)
        GeometryReader { geo in
            let w = geo.size.width
            let x = { (v: Double) in CGFloat((v - lo) / span) * w }
            ZStack(alignment: .topLeading) {
                HStack(spacing: 1.5) {
                    ForEach(ps) { p in
                        let color = LetterChip.color(String(p.letter.prefix(1)))
                        Rectangle()
                            .fill(color.opacity(shade(p.letter)))
                            .overlay {
                                Text(p.letter)
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(-0.2)
                                    .foregroundStyle(Color.primary.opacity(0.8))
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .frame(width: max(1, x(p.to) - x(p.from) - 1.5))
                            .clipped()
                    }
                }
                .frame(width: w, height: 20, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                ForEach(ps.filter { $0.letter != "F" }) { p in
                    Text(CourseGradesView.num(p.from))
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .position(x: x(p.from), y: 31)
                }
            }
        }
        .frame(height: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(steps.sorted { $0.min > $1.min }.map { "\($0.letter) from \(CourseGradesView.num($0.min))%" }.joined(separator: ", "))
    }
}

/// (1.2.17) A course's grading scale, as its instructor set it (the syllabus's cutoffs). Saved, the course's letter, its
/// target and Grade needed follow it. (1.3.239) As the web's popup (gpa.js scaleSheet, 2.99.159): where it comes from,
/// the bar to slide (ScaleBar) — no list of fields — and Save, or back to what the course falls back to where the
/// student's own cutoffs stand (its own scheme in Canvas, their usual scale, the standard one).
private struct GradingScaleSheet: View {
    let courseID: String
    let course: String
    let scale: [ScaleStep]
    let own: Bool
    /// (1.3.232) Where the scale comes from, in words ("The course’s scale, from its teacher"), and what the student's
    /// own cutoffs give way to ("course", "usual", "standard").
    var words: String? = nil
    var back: String? = nil
    @EnvironmentObject private var engine: Engine
    /// (1.3.79) Its popup over the window, which Cancel and Save close.
    @Environment(\.popup) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Each letter's cutoff as the bar has it (A−, not A-); a letter off the scale has none.
    @State private var cut: [String: Double] = [:]
    @State private var seeded = false
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Grading Scale").font(.sTitle3.weight(.semibold))
                Text([course, words ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 8)
            .popupHeader() // (1.3.79: dragged by its head, the popup moves)
            VStack(alignment: .leading, spacing: 10) {
                if seeded {
                    ScaleBar(cut: $cut) { if error != nil { withAnimation(errorMotion) { error = nil } } }
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.sCallout)
                        .foregroundStyle(.red)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .padding(.bottom, 16)
            Divider()
            HStack(spacing: 8) {
                if own {
                    // (1.3.232) back to what the course falls back to: its own scheme in Canvas, the student's usual scale,
                    // or the standard one
                    Button(back == "course" ? "Use Course’s Scale" : back == "usual" ? "Use Your Usual Scale" : "Standard Scale") { Task { await save(nil) } }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { if let m = collect() { Task { await save(m) } } }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .disabled(saving)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 640)
        .onAppear(perform: seed)
    }

    /// The bar starts from the scale as the course has it: its letters kept, each at its cutoff; the others off it.
    private func seed() {
        guard !seeded else { return }
        var c: [String: Double] = [:]
        for s in scale where s.letter != "F" && s.min.isFinite { c[s.letter.replacingOccurrences(of: "-", with: "−")] = s.min }
        cut = c.isEmpty ? ScaleBar.standard : c
        seeded = true
    }

    /// The scale to save, checked as the engine checks it: each letter kept from 0 to 100, under the one kept above it,
    /// at least one kept besides F. A letter off the scale is sent as nothing (null).
    private func collect() -> [String: Any]? {
        var out: [String: Any] = [:]
        var last = Double.infinity
        var kept = 0
        for l in ScaleBar.letters {
            let key = l.replacingOccurrences(of: "−", with: "-")
            guard let v = cut[l] else { out[key] = NSNull(); continue }
            guard v >= 0, v <= 100 else {
                withAnimation(errorMotion) { error = "\(l) needs a percentage from 0 to 100." }
                return nil
            }
            guard v < last else {
                withAnimation(errorMotion) { error = "\(l)’s cutoff must be lower than the letter above it." }
                return nil
            }
            last = v
            kept += 1
            out[key] = v
        }
        guard kept > 0 else {
            withAnimation(errorMotion) { error = "Keep at least one letter above F." }
            return nil
        }
        withAnimation(errorMotion) { error = nil }
        return out
    }

    /// Saved (`nil`: what the course falls back to again).
    private func save(_ map: [String: Any]?) async {
        saving = true
        defer { saving = false }
        let args: [String: Any] = ["id": courseID, "scale": map.map { $0 as Any } ?? NSNull()]
        do {
            _ = try await engine.call("setScale", args, as: OK.self)
            engine.changed()
            dismiss()
        } catch {
            withAnimation(errorMotion) { self.error = error.localizedDescription }
        }
    }

    /// (1.3.76) Why the scale could not be saved comes and goes on the snappy spring; under Reduce Motion a short ease.
    private var errorMotion: Animation { reduceMotion ? .easeInOut(duration: 0.15) : Motion.snappy }
}

/// (1.3.239) A grading scale as a bar to slide, as the web's (gpa.js scaleBar, 2.99.140). Left to right it runs from
/// `lo` (50%, or lower when a letter starts lower) to 100%: a stretch in each kept letter's colour from its cutoff up to
/// the next letter's, F under the lowest, and on each cutoff a handle with its letter on a flag — above the bar and
/// below it in turn, so neighbours stay apart. A handle slides along the bar, held between the letters on either side,
/// in half points (the arrow keys the same, Shift five at a time; the field under the bar takes any figure). Dragged up
/// or down off the bar, Remove, or Delete takes its letter off the scale — the letter under it then runs up to the next
/// one kept — and it waits under the bar, where a press puts it back (at its usual cutoff when that still fits, else
/// halfway between its neighbours).
private struct ScaleBar: View {
    @Binding var cut: [String: Double]
    var onChange: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: String?
    @State private var lo: Double = 50
    @State private var drag: Drag?
    @State private var text = ""
    @State private var problem: String?
    @FocusState private var focus: Focus?

    private enum Focus: Hashable { case knob(String), field }
    private struct Drag: Equatable {
        let letter: String
        let grab: CGFloat
        let y0: CGFloat
        var dy: CGFloat = 0
        var off = false
    }
    private struct Part: Identifiable {
        let letter: String
        let from: Double
        let to: Double
        var id: String { letter }
    }

    /// A+ to D−, as shown (A−, not A-); F is anything under the lowest kept.
    static let letters = ["A+", "A", "A−", "B+", "B", "B−", "C+", "C", "C−", "D+", "D", "D−"]
    static let standard: [String: Double] = ["A+": 97, "A": 93, "A−": 90, "B+": 87, "B": 83, "B−": 80, "C+": 77, "C": 73, "C−": 70, "D+": 67, "D": 63, "D−": 60]
    /// How far a handle goes up or down off the bar before letting go takes its letter off.
    private static let offBy: CGFloat = 40

    private var kept: [String] { Self.letters.filter { cut[$0] != nil } }
    private var gone: [String] { Self.letters.filter { cut[$0] == nil } }
    private var motion: Animation? { reduceMotion ? nil : Motion.snappy }

    /// Where the bar starts: ten under the lowest letter kept, in tens, from 0 to 50.
    private func floorOf() -> Double {
        let low = kept.last.flatMap { cut[$0] } ?? 60
        return min(max(((low - 10) / 10).rounded(.down) * 10, 0), 50)
    }

    private func x(_ v: Double, _ w: CGFloat) -> CGFloat {
        CGFloat((min(max(v, lo), 100) - lo) / max(1, 100 - lo)) * w
    }

    /// Where a kept letter may go: over the letter kept under it, under the one kept over it (or 100 at the top).
    private func room(_ l: String) -> (up: Double?, down: Double?, min: Double, max: Double) {
        let k = kept
        guard let i = k.firstIndex(of: l) else { return (nil, nil, 0, 100) }
        let up = i > 0 ? cut[k[i - 1]] : nil
        let down = i < k.count - 1 ? cut[k[i + 1]] : nil
        return (up, down, down.map { $0 + 0.5 } ?? 0, up.map { $0 - 0.5 } ?? 100)
    }

    private func rangeWords(_ l: String) -> String { room(l).up.map { "to under \(Self.fig($0))%" } ?? "to 100%" }

    /// 90, 89.5, 89.45.
    static func fig(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(format: "%g", r)
    }

    private static func band(_ l: String) -> Color { LetterChip.color(String(l.prefix(1))) }

    /// A plus letter deeper, a minus lighter, F lightest, as the web's bar and the scale's line under the rings.
    private static func shade(_ l: String) -> Double {
        if l == "F" { return 0.3 }
        if l.hasSuffix("+") { return 0.84 }
        if l.hasSuffix("−") || l.hasSuffix("-") { return 0.42 }
        return 0.62
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            lane
            info
                .frame(minHeight: 32)
            if !gone.isEmpty {
                tray
                    .transition(.opacity)
            }
            Group {
                if let problem {
                    Text(problem).foregroundStyle(.red)
                } else if let d = drag, d.off {
                    Text("Let go to take \(d.letter) off the scale.").foregroundStyle(.secondary)
                } else {
                    Text("Drag a letter off the bar to take it off the scale.").foregroundStyle(.tertiary)
                }
            }
            .font(.sFootnote)
        }
        .onAppear {
            // (the screenshot suite: -SimplScaleOff D− takes a letter off, -SimplScalePick B picks one, nothing pressed)
            if let off = UserDefaults.standard.string(forKey: "SimplScaleOff"), cut[off] != nil, kept.count > 1 { cut[off] = nil }
            lo = floorOf()
            if let p = UserDefaults.standard.string(forKey: "SimplScalePick"), cut[p] != nil { picked = p }
        }
        .onChange(of: picked) { _, l in
            text = l.flatMap { cut[$0] }.map(Self.fig) ?? ""
        }
        .onChange(of: cut) { _, c in
            if focus != .field, let l = picked, let v = c[l] { text = Self.fig(v) }
        }
        .onChange(of: text) { _, t in typed(t) }
        .onChange(of: focus) { old, new in
            if old == .field, new != .field { take() }
        }
    }

    // MARK: The bar

    private var lane: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                track(w)
                ForEach(Array(stride(from: lo, through: 100, by: 10)), id: \.self) { v in
                    Text("\(Int(v))%")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .fixedSize()
                        .position(x: x(v, w), y: 98)
                }
                ForEach(Array(kept.enumerated()), id: \.element) { i, l in
                    knob(l, down: i % 2 == 1, w: w)
                }
            }
            .frame(width: w, height: 104, alignment: .topLeading)
            .coordinateSpace(.named("scale-lane"))
        }
        .frame(height: 104)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Grading scale")
    }

    /// The stretches: each kept letter from its cutoff up to the one above it, F from the bar's start to the lowest.
    private func track(_ w: CGFloat) -> some View {
        let k = kept
        var parts: [Part] = []
        for (i, l) in k.enumerated() {
            guard let from = cut[l] else { continue }
            parts.append(Part(letter: l, from: from, to: i > 0 ? cut[k[i - 1]] ?? 100 : 100))
        }
        parts.append(Part(letter: "F", from: lo, to: k.last.flatMap { cut[$0] } ?? 100))
        return ZStack(alignment: .topLeading) {
            ForEach(parts) { p in
                Rectangle()
                    .fill(Self.band(p.letter).opacity(Self.shade(p.letter)))
                    .frame(width: max(0, x(p.to, w) - x(p.from, w) - (p.to >= 100 ? 0 : 1.5)), height: 10)
                    .offset(x: x(p.from, w))
            }
        }
        .frame(width: w, height: 10, alignment: .topLeading)
        .background(Theme.well)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .offset(y: 39)
        .animation(drag == nil ? motion : nil, value: cut)
        .animation(motion, value: lo)
        .accessibilityHidden(true)
    }

    /// A letter's handle: its flag, a stem and a dot on its cutoff — the flag above the bar, or under it.
    private func knob(_ l: String, down: Bool, w: CGFloat) -> some View {
        let color = Self.band(l)
        let selected = picked == l
        let d = drag?.letter == l ? drag : nil
        let off = d?.off == true
        let flag = Text(l)
            .font(.system(size: 12, weight: .bold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .frame(minWidth: 28, minHeight: 22)
            .foregroundStyle(off || selected ? Color.white : color)
            .background(off ? Color.red : selected ? color : color.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(-3)
                    .opacity(focus == .knob(l) && d == nil ? 1 : 0)
            }
            .scaleEffect(d != nil ? 1.08 : 1)
        let stem = Rectangle().fill(color.opacity(0.55)).frame(width: 2, height: 15)
        let dot = Circle()
            .fill(Theme.card)
            .overlay(Circle().strokeBorder(color, lineWidth: 2.5))
            .frame(width: 14, height: 14)
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
        let v = cut[l] ?? 0
        return VStack(spacing: 0) {
            if down { dot; stem; flag } else { flag; stem; dot }
        }
        .frame(width: 34)
        .contentShape(Rectangle())
        .opacity(off ? 0.6 : 1)
        .offset(y: d?.dy ?? 0)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("scale-lane"))
                .onChanged { moved(l, $0, w) }
                .onEnded { _ in ended(l) }
        )
        .focusable()
        .focused($focus, equals: .knob(l))
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { key(l, $0) }
        .onChange(of: focus) { _, f in if f == .knob(l), picked != l { picked = l } }
        .help("Drag to set \(l)’s cutoff; drag it off the bar to take it off the scale")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(l) cutoff")
        .accessibilityValue("\(l) from \(Self.fig(v))% \(rangeWords(l))")
        .accessibilityAdjustableAction { dir in step(l, by: dir == .increment ? 0.5 : -0.5) }
        .accessibilityAction(named: "Take \(l) off the scale") { remove(l) }
        .position(x: x(v, w), y: (down ? 37 : 0) + 25.5)
        .animation(drag?.letter == l ? nil : motion, value: v)
        .animation(motion, value: lo)
        .animation(motion, value: d?.dy)
        .zIndex(d != nil ? 3 : selected ? 2 : 1)
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }

    // MARK: What the handles do

    private func moved(_ l: String, _ g: DragGesture.Value, _ w: CGFloat) {
        guard let v0 = cut[l], w > 0 else { return }
        if drag?.letter != l {
            drag = Drag(letter: l, grab: g.startLocation.x - x(v0, w), y0: g.startLocation.y)
            picked = l
            focus = .knob(l)
            problem = nil
        }
        guard var d = drag else { return }
        d.dy = min(max(g.location.y - d.y0, -Self.offBy - 16), Self.offBy + 16)
        d.off = abs(d.dy) > Self.offBy && kept.count > 1
        drag = d
        if d.off { return }
        let r = room(l)
        guard r.min <= r.max else { return }
        let raw = lo + Double((g.location.x - d.grab) / w) * (100 - lo)
        let v = min(max((raw * 2).rounded() / 2, r.min), r.max)
        if v != cut[l] {
            cut[l] = v
            onChange()
        }
    }

    private func ended(_ l: String) {
        let wasOff = drag?.off == true
        withAnimation(motion) { drag = nil }
        if wasOff { remove(l) } else { settle() }
    }

    /// A letter brought low: the bar reaches further down (only once a drag is over, never under the pointer).
    private func settle() {
        let f = floorOf()
        if f != lo { withAnimation(motion) { lo = f } }
    }

    private func step(_ l: String, by: Double) {
        guard let v = cut[l] else { return }
        let r = room(l)
        guard r.min <= r.max else { return }
        set(l, min(max(((v + by) * 2).rounded() / 2, r.min), r.max))
    }

    private func set(_ l: String, _ v: Double) {
        guard cut[l] != v else { return }
        withAnimation(motion) {
            cut[l] = v
            lo = floorOf()
        }
        problem = nil
        onChange()
    }

    private func key(_ l: String, _ press: KeyPress) -> KeyPress.Result {
        let by: Double = press.modifiers.contains(.shift) ? 5 : 0.5
        let r = room(l)
        switch press.key {
        case .rightArrow, .upArrow: step(l, by: by)
        case .leftArrow, .downArrow: step(l, by: -by)
        case .pageUp: step(l, by: 5)
        case .pageDown: step(l, by: -5)
        case .home: if r.min <= r.max { set(l, r.min) }
        case .end: if r.min <= r.max { set(l, r.max) }
        case .delete, .deleteForward: remove(l)
        default: return .ignored
        }
        return .handled
    }

    private func remove(_ l: String) {
        guard cut[l] != nil else { return }
        guard kept.count > 1 else { problem = "Keep at least one letter above F."; return }
        let k = kept
        let i = k.firstIndex(of: l) ?? 0
        withAnimation(motion) {
            cut[l] = nil
            picked = nil
            lo = floorOf()
        }
        problem = nil
        onChange()
        let next: String? = i + 1 < k.count ? k[i + 1] : i > 0 ? k[i - 1] : nil
        if let next, focus != nil { focus = .knob(next) }
    }

    private func add(_ l: String) {
        guard let idx = Self.letters.firstIndex(of: l) else { return }
        let above = Self.letters[..<idx].reversed().first { cut[$0] != nil }
        let below = Self.letters[(idx + 1)...].first { cut[$0] != nil }
        let up = above.flatMap { cut[$0] }
        let down = below.flatMap { cut[$0] } ?? 0
        let fits = { (v: Double) in v > down && (up.map { v < $0 } ?? (v <= 100)) }
        let mid = ((up ?? 100) + down) / 2
        guard let v = [Self.standard[l] ?? mid, (mid * 2).rounded() / 2, (mid * 100).rounded() / 100].first(where: fits) else {
            problem = "No room for \(l) between \(above ?? "the top") and \(below ?? "F")."
            return
        }
        withAnimation(motion) {
            cut[l] = v
            picked = l
            lo = floorOf()
        }
        problem = nil
        onChange()
        focus = .knob(l)
    }

    // MARK: Under the bar

    @ViewBuilder
    private var info: some View {
        if let l = picked, cut[l] != nil {
            HStack(spacing: 7) {
                Text(l)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 28, minHeight: 24)
                    .background(Self.band(l), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("from").foregroundStyle(.secondary)
                HStack(spacing: 3) {
                    TextField("", text: $text)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .frame(width: 46)
                        .focused($focus, equals: .field)
                        .onSubmit(take)
                        .accessibilityLabel("Lowest percentage for \(l)")
                    Text("%").foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(Theme.well, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 2)
                        .opacity(focus == .field ? 1 : 0)
                }
                Text(rangeWords(l))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                Spacer(minLength: 8)
                Button { remove(l) } label: {
                    Text("Remove")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.red.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(kept.count <= 1)
                .opacity(kept.count <= 1 ? 0.4 : 1)
                .accessibilityLabel("Take \(l) off the scale")
            }
            .font(.system(size: 12.5, weight: .medium))
        } else {
            Text("Pick a letter on the bar to type its cutoff.")
                .font(.sFootnote)
                .foregroundStyle(.tertiary)
        }
    }

    /// The letters taken off, each a press from going back on.
    private var tray: some View {
        PillFlow(spacing: 6, lineSpacing: 6) {
            Text("NOT ON THE SCALE")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(.tertiary)
                .frame(height: 26)
            ForEach(gone, id: \.self) { l in
                Button { add(l) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                        Text(l).font(.system(size: 12, weight: .bold))
                    }
                    .padding(.leading, 7)
                    .padding(.trailing, 9)
                    .frame(height: 26)
                    .foregroundStyle(Self.band(l))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Self.band(l).opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Put \(l) back on the scale")
                .accessibilityLabel("Put \(l) back on the scale")
            }
        }
    }

    // MARK: The field

    /// A figure typed that fits between the letters on either side moves the handle at once (so Save, even pressed
    /// with Return in the field, keeps what was typed); one that does not waits for Return or the field being left.
    private func typed(_ t: String) {
        guard focus == .field, let l = picked, let cur = cut[l], let v = Self.parse(t), v != cur else { return }
        let r = room(l)
        guard v >= 0, v <= 100, r.up.map({ v < $0 }) ?? true, r.down.map({ v > $0 }) ?? true else { return }
        cut[l] = v
        problem = nil
        onChange()
    }

    /// Return, or the field left: a figure that does not fit is said, and the field goes back to the cutoff.
    private func take() {
        guard let l = picked, let cur = cut[l] else { return }
        let r = room(l)
        if let v = Self.parse(text), v >= 0, v <= 100, r.up.map({ v < $0 }) ?? true, r.down.map({ v > $0 }) ?? true {
            set(l, v)
            text = Self.fig(v)
            return
        }
        problem = "\(l) needs a cutoff \(r.down.map { "over \(Self.fig($0))%" } ?? "from 0%") \(r.up.map { "and under \(Self.fig($0))%" } ?? "up to 100%")."
        text = Self.fig(cur)
    }

    private static func parse(_ t: String) -> Double? {
        let s = t.filter { "0123456789.".contains($0) }
        guard !s.isEmpty, let v = Double(s), v.isFinite else { return nil }
        return (v * 100).rounded() / 100
    }
}
