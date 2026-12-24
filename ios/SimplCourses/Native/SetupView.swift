import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The courses and goals the setup reads and writes (`setupInfo`).
struct SetupInfo: Decodable {
    struct Course: Decodable, Identifiable {
        var id: String
        var code: String
        var name: String
        var nickname: String
        var color: String
        var on: Bool
        var target: String
        /// (build 81) What the on-device judge goes by (CoursePicker): the term, the student's role, the teacher, whether it
        /// has a grade yet; `fresh`, nothing was chosen before.
        var term: String?
        var role: String?
        var teacher: String?
        var graded: Bool?
        var fresh: Bool?
    }

    var done: Bool
    var courses: [Course]
    var grades: [String]
    var goal: Double
    var tracking: Bool
}

/// The guided setup, the iPhone's own: a welcome, the courses that count (with a nickname each), the grade
/// history and goal, a target per course, and a read-back. No look, no colours, no layouts — the app draws
/// those itself. Shown on the first run, and again from Settings → Courses and Goals.
struct SetupScreen: View {
    @EnvironmentObject private var engine: Engine
    @Environment(\.dismiss) private var dismiss
    @StateObject private var info = Loader<SetupInfo>()

    private enum Step: Int, CaseIterable { case welcome, courses, grades, done }
    @State private var step: Step = .welcome
    /// The way the last step went (Back slides the other way): set a frame before the step itself.
    @State private var forward = true
    /// The welcome and the end, up: their pieces arrive one after another (first run only).
    @State private var welcomed = false
    @State private var finished = false
    @State private var chosen: Set<String> = []
    @State private var nicknames: [String: String] = [:]
    @State private var targets: [String: String] = [:]
    @State private var tracking = true
    @State private var goal = 4.0
    @State private var seeded = false
    @State private var saving = false
    @State private var error: String?
    /// (build 81) Apple Intelligence choosing the courses that count, on a first run: at work, done, or not here.
    @State private var picking: CoursePicker.State = .idle
    /// A tick changed by hand: what Apple Intelligence says afterwards does not undo it.
    @State private var touched = false
    /// (build 89) Up for a new term's courses (Engine.checkTerm): which were added and which have gone, kept as the sheet
    /// came up — none ticked, the new ones marked, Later for a way past it.
    @State private var term: TermChange?

    var body: some View {
        NavigationStack {
            Group {
                if let d = info.data {
                    page(d)
                } else {
                    LoadState(error: info.error) { Task { await load() } }
                }
            }
            .navigationTitle(step == .welcome ? "" : "Set Up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if info.data?.done == true {
                    // (build 89) a new term's courses: chosen another time (asked again at the next launch)
                    ToolbarItem(placement: .cancellationAction) { Button(term != nil ? "Later" : "Cancel") { dismiss() }.disabled(saving) }
                }
                if step != .welcome {
                    ToolbarItem(placement: .principal) { progress }
                }
            }
        }
        .interactiveDismissDisabled(info.data?.done != true)
        .task { await load() }
    }

    private func load() async {
        await info.load(engine, "setupInfo")
        guard let d = info.data, !seeded else { return }
        seeded = true
        term = engine.newTerm
        // (build 89) a new term's: none ticked — the student picks the courses they take now
        chosen = term != nil ? [] : Set(d.courses.filter(\.on).map(\.id))
        if term != nil { NSLog("[Simpl] setup: a new term, %d of %d ticked", chosen.count, d.courses.count) }
        nicknames = Dictionary(uniqueKeysWithValues: d.courses.map { ($0.id, $0.nickname) })
        targets = Dictionary(uniqueKeysWithValues: d.courses.map { ($0.id, $0.target) })
        tracking = d.tracking
        goal = d.goal
        if d.done { step = .courses } // (run again from Settings: straight to the courses)
        // (build 81) a first run: Apple Intelligence, on the iPhone itself, ticks the courses that count toward the GPA while
        // the welcome is read — orientation, resource and support sites, trainings left out. (build 82) Only for a student
        // who has chosen nothing anywhere (`fresh`, the engine's word: no choice on this iPhone, and Canvas favourites that
        // are still every course); one who chose before keeps exactly that, untouched
        if !d.done, d.courses.count > 1, d.courses.allSatisfy({ $0.fresh == true }) {
            picking = .working
            let picked = await CoursePicker.choose(d.courses)
            guard let picked, !picked.isEmpty else { picking = .idle; return }
            if !touched {
                withAnimation(.snappy) { chosen = picked }
            }
            picking = .picked(picked.count)
        }
    }

    /// Three steps after the welcome, as a bar of three.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(1..<Step.allCases.count, id: \.self) { i in
                Capsule()
                    .fill(i <= step.rawValue ? Color.accentColor : Color(.tertiarySystemFill))
                    .frame(width: 34, height: 5)
            }
        }
        .animation(.snappy, value: step)
        .accessibilityElement()
        .accessibilityLabel("Step \(step.rawValue) of \(Step.allCases.count - 1)")
    }

    @ViewBuilder
    private func page(_ d: SetupInfo) -> some View {
        Group {
            switch step {
            case .welcome: welcome
            case .courses: courses(d)
            case .grades: grades(d)
            case .done: done(d)
            }
        }
        .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
        .safeAreaInset(edge: .bottom) { footer(d) }
    }

    // MARK: - Steps

    private var welcome: some View {
        ScrollView {
            VStack(spacing: 28) {
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(.tint)
                    .arrive(0, welcomed)
                    .padding(.top, 48)
                VStack(spacing: 8) {
                    Text("You’re In").font(.largeTitle.weight(.bold)).multilineTextAlignment(.center) // (build 81: the welcome is before the school is found)
                    Text("\(engine.lmsName), simply, on your iPhone. Two quick questions and you’re in.")
                        .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .arrive(1, welcomed)
                VStack(alignment: .leading, spacing: 20) {
                    feature("sun.max.fill", .orange, "Today", "What is due, what is new, and what was graded — at a glance.").arrive(2, welcomed)
                    feature("chart.bar.fill", .green, "Grades", "Rings for every course, your GPA, and what-if scores.").arrive(3, welcomed)
                    feature("checklist", .blue, "Quizzes and hand-ins", "Take quizzes and hand in work without leaving the app.").arrive(4, welcomed)
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 28)
        }
        .onAppear { welcomed = true } // (the first run's one hello: its pieces arrive one after another)
    }

    private func feature(_ symbol: String, _ tint: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(tint).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func courses(_ d: SetupInfo) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    if let term {
                        Text("Your Courses Changed").font(.title2.weight(.bold))
                        Text(termLine(term)).font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("Which classes are you in?").font(.title2.weight(.bold))
                        Text("Only select the courses that count towards your GPA.").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                    }
                    picker
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 4, trailing: 4))
            }
            if d.courses.isEmpty {
                Section {
                    Text("No active courses right now. You can finish now and choose courses later from Settings.").foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(d.courses) { c in courseRow(c) }
                } header: {
                    HStack {
                        Text("\(chosen.count) of \(d.courses.count) selected")
                        Spacer()
                        Button(chosen.count == d.courses.count ? "Clear All" : "Select All") {
                            Haptics.select()
                            touched = true
                            chosen = chosen.count == d.courses.count ? [] : Set(d.courses.map(\.id))
                        }
                        .font(.footnote.weight(.semibold))
                        .textCase(nil)
                    }
                } footer: {
                    Text(engine.onBrightspace ? "A nickname shows everywhere in place of the course’s code — on this iPhone only." : "A nickname shows everywhere in place of the course’s code — in Canvas too.")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    /// (build 89) What changed, by name — a few of each, and how many more — and what to do about it.
    private func termLine(_ t: TermChange) -> String {
        func names(_ list: [String]) -> String {
            let shown = list.prefix(3).joined(separator: ", ")
            return list.count > 3 ? "\(shown) and \(list.count - 3) more" : shown
        }
        var parts: [String] = []
        if !t.added.isEmpty { parts.append("New on \(engine.lmsName): \(names(t.added)).") }
        if !t.removed.isEmpty { parts.append("Ended: \(names(t.removed)).") }
        parts.append("Tick the courses you’re taking now.")
        return parts.joined(separator: " ")
    }

    /// (build 81) What Apple Intelligence is doing with the ticks: choosing, or what it chose.
    @ViewBuilder
    private var picker: some View {
        switch picking {
        case .working:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Apple Intelligence is choosing your classes…")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
            .transition(.opacity)
        case .picked(let n):
            Label(touched ? "Apple Intelligence chose \(n). You’ve made changes." : "Apple Intelligence chose \(n) that count. Check them, then continue.", systemImage: "sparkles")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
                .transition(.opacity)
        case .idle:
            EmptyView()
        }
    }

    private func courseRow(_ c: SetupInfo.Course) -> some View {
        let on = chosen.contains(c.id)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                Haptics.select()
                touched = true
                if on { chosen.remove(c.id) } else { chosen.insert(c.id) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(on ? Color.accentColor : Color(.tertiaryLabel))
                        .contentTransition(.symbolEffect(.replace))
                    Circle().fill(Color(hex: c.color)).frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(c.code).font(.body.weight(.semibold)).lineLimit(1)
                            if term?.addedIds?.contains(c.id) == true {
                                // (build 89) a course added since the courses were last chosen
                                Text("New")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tint)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                                    .accessibilityLabel("New course")
                            }
                        }
                        Text(c.name).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            if on {
                TextField("Nickname (optional)", text: Binding(get: { nicknames[c.id] ?? "" }, set: { nicknames[c.id] = String($0.prefix(60)) }))
                    .font(.subheadline)
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(.tertiarySystemFill)))
                    .padding(.leading, 34)
            }
        }
        .padding(.vertical, 3)
        .animation(.snappy(duration: 0.25), value: on)
    }

    private func grades(_ d: SetupInfo) -> some View {
        let picked = d.courses.filter { chosen.contains($0.id) }
        return List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Grades").font(.title2.weight(.bold))
                    Text("\(engine.lmsName) keeps no history. Simpl Courses can, on this iPhone.").font(.subheadline).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 4, trailing: 4))
            }
            Section {
                Toggle(isOn: $tracking.animation()) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep a History")
                        Text("One snapshot a day, on this iPhone only.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if tracking {
                    Stepper(value: $goal.animation(.snappy), in: 0...4, step: 0.05) { // (the number rolls)
                        HStack {
                            Text("GPA Goal")
                            Spacer()
                            Text(String(format: "%.2f", goal)).font(.body.weight(.semibold).monospacedDigit()).contentTransition(.numericText(value: goal))
                        }
                    }
                }
            }
            Section {
                if picked.isEmpty {
                    Text("No courses chosen: nothing to aim at yet.").foregroundStyle(.secondary)
                }
                ForEach(picked) { c in
                    HStack(spacing: 10) {
                        Circle().fill(Color(hex: c.color)).frame(width: 10, height: 10)
                        Text(label(c)).lineLimit(1)
                        Spacer(minLength: 8)
                        Menu {
                            Picker("Aiming for", selection: Binding(get: { targets[c.id] ?? "A+" }, set: { targets[c.id] = $0 })) {
                                ForEach(d.grades.reversed(), id: \.self) { Text($0).tag($0) }
                                Divider()
                                Text("Pass/Fail").tag("P/F")
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(targets[c.id] == "P/F" ? "Pass/Fail" : (targets[c.id] ?? "A+")).font(.body.weight(.semibold))
                                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                        }
                    }
                }
            } header: {
                Text("Aiming For")
            } footer: {
                Text("Pass/Fail keeps a course out of your GPA.")
            }
        }
        .listStyle(.insetGrouped)
    }

    private func done(_ d: SetupInfo) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(.green)
                        .symbolEffect(.bounce, value: finished)
                        .padding(.bottom, 4)
                    Text("You’re Set").font(.title2.weight(.bold))
                    Text("Change any of this later in Settings → Courses and Goals.").font(.subheadline).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 4, trailing: 4))
                .onAppear { finished = true }
            }
            Section {
                LabeledContent("Courses shown", value: "\(chosen.count) of \(d.courses.count)")
                LabeledContent("Grade history", value: tracking ? "On · goal \(String(format: "%.2f", goal))" : "Off")
            }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func label(_ c: SetupInfo.Course) -> String {
        let n = (nicknames[c.id] ?? "").trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? c.code : n
    }

    // MARK: - Moving and saving

    private func footer(_ d: SetupInfo) -> some View {
        HStack(spacing: 12) {
            if step.rawValue > (d.done ? 1 : 0) {
                Button {
                    go(-1)
                } label: {
                    Text("Back").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .glassButton()
                .buttonBorderShape(.capsule)
                .disabled(saving)
            }
            Button {
                if step == .done { Task { await save(d) } } else { go(1) }
            } label: {
                HStack(spacing: 8) {
                    if saving { ProgressView().tint(.white) }
                    Text(nextWord)
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
            }
            .glassProminentButton()
            .buttonBorderShape(.capsule)
            .disabled(saving || (step == .courses && chosen.isEmpty && !d.courses.isEmpty))
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private var nextWord: String {
        switch step {
        case .welcome: return "Get Started"
        case .done: return saving ? "Saving…" : "Start Using Simpl Courses"
        default: return "Continue"
        }
    }

    private func go(_ by: Int) {
        guard let next = Step(rawValue: step.rawValue + by) else { return }
        Haptics.tap()
        Task {
            if forward != (by > 0) {
                forward = by > 0
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) { step = next }
        }
    }

    private func save(_ d: SetupInfo) async {
        saving = true
        error = nil
        let nicks = Dictionary(uniqueKeysWithValues: d.courses.filter { chosen.contains($0.id) }.map { ($0.id, nicknames[$0.id] ?? "") })
        let aims = Dictionary(uniqueKeysWithValues: d.courses.filter { chosen.contains($0.id) }.map { ($0.id, targets[$0.id] ?? "A+") })
        let args: [String: Any] = ["courses": Array(chosen), "nicknames": nicks, "targets": aims, "tracking": tracking, "goal": goal]
        do {
            _ = try await engine.call("setupSave", args, as: OK.self)
            Haptics.success()
            engine.changed()
            dismiss()
            Task {
                await NotificationAsk.afterSetup(engine) // (notifications asked for, once the setup is done)
                Tour.shared.afterSetup(engine) // (build 72: then the tour, the first time)
            }
        } catch {
            self.error = error.localizedDescription
            Haptics.error()
        }
        saving = false
    }
}

// MARK: - Apple Intelligence (build 81)

/// The courses that count toward the GPA, chosen on the iPhone itself by Apple Intelligence (the Foundation Models
/// framework, iOS 26, on a device that has it turned on): real classes ticked; orientation, advising, resource and
/// support sites, trainings, sandboxes and courses the student does not take as a student left out. Nothing leaves the
/// phone. Where the model is not there (an older iPhone, Apple Intelligence off, iOS 18), or it does not answer in
/// time, nil: the setup keeps its own ticks.
enum CoursePicker {
    enum State: Equatable {
        case idle
        case working
        case picked(Int)
    }

    /// How long the setup waits for an answer before going on without one.
    static let patience: UInt64 = 15_000_000_000

    static func choose(_ courses: [SetupInfo.Course]) async -> Set<String>? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return await withTaskGroup(of: Set<String>?.self) { group in
                group.addTask { await ask(courses) }
                group.addTask {
                    try? await Task.sleep(nanoseconds: patience)
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
        }
        #endif
        return nil
    }

    /// One line a course, as the model reads it.
    static func line(_ c: SetupInfo.Course) -> String {
        var parts = ["id: \(c.id)", "code: \(c.code)"]
        if !c.name.isEmpty, c.name != c.code { parts.append("name: \(c.name)") }
        if let t = c.term, !t.isEmpty { parts.append("term: \(t)") }
        parts.append("role: \(c.role ?? "Student")")
        if let t = c.teacher, !t.isEmpty { parts.append("teacher: yes") } else { parts.append("teacher: none listed") }
        parts.append("has a grade: \(c.graded == true ? "yes" : "no")")
        return parts.joined(separator: " | ")
    }

    static let instructions = """
    You help a college student set up a grades app. You are given the student's current courses from their school's \
    learning site. Choose the ones that are real academic classes whose grades count toward the student's GPA. \
    Leave out anything that is not a class taken for a grade: orientation, advising, academic success or resource sites, \
    student success hubs, attestations, trainings and modules on conduct or safety, libraries, clubs, housing, sandboxes, \
    test or practice courses, and any course where the student's role is not Student. A lab or discussion section that \
    has its own course counts. When you are unsure about a course, include it. Answer with the ids exactly as given.
    """

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    @Generable
    struct Choice {
        @Guide(description: "The ids of the courses that count toward the student's GPA, exactly as given")
        var ids: [String]
    }

    @available(iOS 26.0, *)
    private static func ask(_ courses: [SetupInfo.Course]) async -> Set<String>? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let rules: String = instructions
        let session = LanguageModelSession(instructions: rules)
        let prompt: String = "The student's current courses:\n" + courses.map(line).joined(separator: "\n")
        do {
            let answer = try await session.respond(to: prompt, generating: Choice.self)
            let known = Set(courses.map(\.id))
            let ids = Set(answer.content.ids.map { $0.trimmingCharacters(in: .whitespaces) }).intersection(known)
            return ids.isEmpty ? nil : ids
        } catch {
            NSLog("Simpl: Apple Intelligence did not choose the courses: %@", String(describing: error))
            return nil
        }
    }
    #endif
}
