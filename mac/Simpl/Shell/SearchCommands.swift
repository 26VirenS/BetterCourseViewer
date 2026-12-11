import AppKit
import SwiftUI

// The search as the web's search box (1.2, extension/content/app/search.js and hub.js): what is typed is answered as
// each letter goes in — a sum worked out, the commands whose names it starts, your courses (and a course's section: "bio
// files"), your groups, and (1.3.152) from the second letter what the engine's index holds at once (searchLocal), then
// everything in the school once the typing pauses — each kind its own section. "/" (or ">") lists every command the box
// knows, narrowing as its name is typed; a command that takes something (/course, /grades, /due, /file, /open …) lists
// what it can be once a space follows its name. (1.3.152) It is drawn as the web's box afloat (FloatingSearch.swift): a
// large field over the window with its results under it — no screen of its own — the four kinds to search in before
// anything is typed (Courses ⌘1, Work ⌘2, Files ⌘3, Actions ⌘4). Edit ▸ Search Commands (⌘K) opens it on "/".

/// What a suggestion does when it is picked.
enum PaletteAction: Hashable {
    case go(Place)
    /// (1.3.170) To Do & Calendar with To Do shown beside the calendar (/todo, /calendar).
    case todo
    case open(url: String, title: String, external: Bool)
    case work(url: String?, title: String)
    case search(String)
    case fill(String)
    case newTask
    case addTask(String)
    case newMessage
    case refresh
    case reloadPage
    case settings
    case whatsNew
    case setup
    case tour
    case look(AppLook)
    case back
    case forward
    case browser
    case copy(String)
    /// (1.3.80) A tool opened in its popup over the window (the chemistry tools').
    case tool(ToolKind)
    /// (1.3.152) One of the four kinds to search in (SearchScope's raw value): the search narrows to it.
    case scope(String)
    /// (1.3.152) /open: an external tool opened in a course — on one of its assignments or module items, or (none) as
    /// its course's chip opens it (ToolOpening).
    case toolPlace(tool: String, course: String, kind: String?, item: String?)
    case nothing
}

/// One suggestion: what it says, its symbol (in a course's colour where it is one of a course's), a shortcut or a score at
/// its end, and what it does.
struct PaletteItem: Identifiable, Hashable {
    var id: String
    var title: String
    var sub: String? = nil
    var symbol: String
    var color: String? = nil
    var trailing: String? = nil
    var action: PaletteAction
    /// What the field holds once this is picked (SearchPalette.publish): its title behind a mark no keyboard types.
    var token = ""
}

struct PaletteSection: Identifiable, Hashable {
    var title: String
    var items: [PaletteItem]
    var id: String { title }
}

/// A command of the search field's, as the web box's (hub.js COMMANDS) in the Mac's own terms: its name and the other
/// names it answers to, the line under it, what it takes (picking it then puts "/name " in the field, to list that), and
/// what it does on its own.
struct PaletteCommand {
    enum Lists: Equatable {
        case courses, groups, grades, due, overdue, words, task, commands
        case kinds([String]) // (the search's own groups: Assignments, Files …)
        case tools // (1.3.152) /open: the courses' external tools, then a tool's assignments
    }

    var name: String
    var aliases: [String] = []
    var title: String
    var hint: String
    var symbol: String
    var key: String? = nil
    var takes: String? = nil
    var lists: Lists? = nil
    /// Runs as it stands even though it takes something (/grades opens Grades; "/grades bio" lists the course's).
    var quick = false
    var action: PaletteAction = .nothing

    var names: [String] { [name] + aliases }
    private var fills: Bool { lists != nil && !quick }

    /// How well a typed name fits: the name itself, a name it starts or the title it starts, then (unless strict) a word
    /// inside a name or the line under it. Nil: not at all.
    func rank(_ typed: String, strict: Bool) -> Int? {
        let s = typed.lowercased()
        if s.isEmpty { return 3 }
        if names.contains(s) { return 0 }
        if names.contains(where: { $0.hasPrefix(s) }) || title.lowercased().hasPrefix(s) { return 1 }
        if !strict && (names.contains(where: { $0.contains(s) }) || hint.lowercased().contains(s) || title.lowercased().contains(s)) { return 2 }
        return nil
    }

    /// Its row under "/": "/course a course, then a section".
    var slashRow: PaletteItem {
        let extra = fills ? (takes.map { " " + $0 } ?? "") : ""
        return PaletteItem(id: "cmd.\(name)", title: "/\(name)\(extra)", sub: hint, symbol: symbol, trailing: key, action: fills ? .fill("/\(name) ") : action)
    }

    /// Its row among words typed: "Grades", what it does, and its shortcut (or its name, for one that takes something).
    var plainRow: PaletteItem {
        PaletteItem(id: "cmd.\(name)", title: title, sub: hint, symbol: symbol, trailing: key ?? (fills ? "/\(name)" : nil), action: fills ? .fill("/\(name) ") : action)
    }
}

/// The search field's suggestions for what it holds, and the running of the one picked.
@MainActor
final class SearchPalette: ObservableObject {
    @Published private(set) var sections: [PaletteSection] = []
    /// (1.3.152) The kind searched in (FloatingSearch's chip); nil for everything.
    @Published var scope: SearchScope?
    /// (1.3.152) Still waiting on the school for part of the answer (the field's spinner).
    @Published private(set) var searching = false
    /// (1.3.152) The answer's kinds as they came — the index's at once, the school's after the pause.
    private var found: [PaletteSection] = []
    private var fast: Task<Void, Never>?
    /// (1.3.152) The courses' external tools for /open, read once a while (and the tool a row names, when it runs).
    private var toolsCache: (at: Date, data: ExternalToolsData)?
    static var toolsShown: ExternalToolsData?
    /// What the field holds once a suggestion is picked, and that suggestion.
    private var picked: [String: PaletteItem] = [:]
    /// The words last answered (a hint picked puts them back).
    private var lastRaw = ""
    private var seq = 0
    private var lookup: Task<Void, Never>?
    private var todoCache: (at: Date, data: TodoData)?
    private var gradesCache: (at: Date, data: GradesData)?

    /// The mark before a picked suggestion's title in the field (an invisible separator: nothing a keyboard types).
    static let mark = "\u{2063}"

    /// Words that are a command (or a suggestion picked): nothing is searched for them.
    static func isCommand(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("/") || t.hasPrefix(">") || t.hasPrefix(mark)
    }

    // MARK: - The field's moves

    /// The field holds a suggestion just picked: it runs (once — the field's Return and its text changing both say so).
    func take(_ text: String, engine: Engine) -> Bool {
        guard text.hasPrefix(Self.mark) else { return false }
        guard engine.query == text else { return true } // (run already, the other way)
        guard let item = picked[text] else {
            engine.query = lastRaw
            return true
        }
        if case .nothing = item.action {
            engine.query = lastRaw // (a hint, or "Looking…": the words as they were)
            return true
        }
        Self.perform(item.action, engine: engine, fromField: true)
        return true
    }

    /// Return in the field: a command's first suggestion runs (as the web box chooses its first row as you type); (home-13)
    /// a sum's answer is copied, as its row offers — never a search with no results for it; words are searched.
    func submit(_ text: String, engine: Engine) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let a = QuickSum.answer(t) {
            Self.perform(.copy(a.value), engine: engine, fromField: false)
            return
        }
        if Self.isCommand(t) {
            for s in sections {
                if let first = s.items.first(where: { $0.action != .nothing }) {
                    Self.perform(first.action, engine: engine, fromField: true)
                    return
                }
            }
            return
        }
        engine.search(t)
    }

    /// The answer for what the field holds now: what the app holds at once, the engine's index at once, what it must ask
    /// the school for after a pause — each published as it comes.
    func update(_ raw: String, engine: Engine) {
        seq += 1
        let mine = seq
        lookup?.cancel()
        lookup = nil
        fast?.cancel()
        fast = nil
        found = []
        searching = false
        lastRaw = raw
        let typed = Typed(raw)
        let words = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let built: (sections: [PaletteSection], job: Job?)
        if typed.command {
            built = commandSections(typed, engine)
        } else if words.isEmpty {
            built = emptySections(engine)
        } else {
            built = (sections: plainSections(typed, engine), job: nil)
            // (1.3.136, 1.3.152) as the web box does: from the second letter what the index holds answers at once, and
            // everything in the school after a pause — assignments, announcements, pages, discussions, files, people
            let kinds = scope?.kinds
            if words.count >= 2, !words.hasPrefix(Self.mark), QuickSum.answer(words) == nil, kinds != [] {
                let base = built.sections
                searching = true
                fast = Task { [weak self] in
                    guard let self, let d = try? await engine.call("searchLocal", ["q": words], as: SearchData.self) else { return }
                    guard !Task.isCancelled, self.seq == mine, self.searching else { return }
                    self.found = Self.kindSections(d, kinds: kinds, limit: 5)
                    self.publish(Self.compose(base, self.found))
                }
                lookup = Task { [weak self] in
                    guard let self else { return }
                    try? await Task.sleep(nanoseconds: 280_000_000) // (a pause in the typing before the school is asked)
                    guard !Task.isCancelled, self.seq == mine else { return }
                    let d = try? await engine.call("search", ["q": words], as: SearchData.self)
                    guard !Task.isCancelled, self.seq == mine else { return }
                    self.searching = false
                    if let d { self.found = Self.kindSections(d, kinds: kinds, limit: 5) }
                    var out = Self.compose(base, self.found)
                    if out.isEmpty || (kinds != nil && self.found.isEmpty) {
                        out.append(PaletteSection(title: "No Results", items: [Self.hint("Nothing for “\(words)”", "magnifyingglass")]))
                    }
                    self.publish(out)
                }
            }
        }
        publish(built.sections)
        guard let job = built.job else { return }
        let base = built.sections
        lookup = Task { [weak self] in
            guard let self else { return }
            let extra = await self.run(job, engine: engine)
            guard !Task.isCancelled, self.seq == mine, let extra else { return }
            self.publish(SearchPalette.merge(base, extra))
        }
    }

    /// (1.3.152) The search's kinds in the order the web box shows them, each its own section (five rows at most), those
    /// of the kind searched in alone; never Courses (the app's own rows, listed already).
    private static let kindOrder = ["Assignments", "Announcements", "Pages", "Discussions", "Files", "People"]
    private static func kindSections(_ d: SearchData, kinds: [String]?, limit: Int) -> [PaletteSection] {
        kindOrder.compactMap { k in
            guard kinds?.contains(k) ?? true, let g = d.groups.first(where: { $0.title == k }) else { return nil }
            let items = g.rows.prefix(limit).enumerated().map { i, r in
                PaletteItem(id: "r.\(g.title).\(i).\(r.id)", title: r.title, sub: r.sub, symbol: SearchGlyph.of(g.title), color: r.color, trailing: r.external == true ? "↗" : nil, action: .open(url: r.url, title: r.title, external: r.external == true))
            }
            return items.isEmpty ? nil : PaletteSection(title: k, items: Array(items))
        }
    }

    private static func compose(_ base: [PaletteSection], _ found: [PaletteSection]) -> [PaletteSection] {
        let shown = Set(base.map(\.title))
        return base + found.filter { !shown.contains($0.title) }
    }

    /// (1.3.152) Before anything is typed: the four kinds to search in, or the kind's own things — your courses (the
    /// sidebar's, in its order), what is due this week, the files and pages changed last, every command.
    private func emptySections(_ engine: Engine) -> (sections: [PaletteSection], job: Job?) {
        guard let scope else {
            let rows = SearchScope.allCases.map { k in
                PaletteItem(id: "scope.\(k.rawValue)", title: k.title, sub: nil, symbol: k.symbol, trailing: k.key, action: .scope(k.rawValue))
            }
            return ([PaletteSection(title: "Search In", items: rows)], nil)
        }
        switch scope {
        case .courses:
            let items = Self.courseItems("", engine, limit: 12)
            return ([PaletteSection(title: "Courses", items: items.isEmpty ? [Self.hint("No courses yet", "book")] : items)], nil)
        case .work:
            return ([PaletteSection(title: "Due This Week", items: [Self.looking])], .due(title: "Due This Week", q: "week", overdue: false))
        case .files:
            return ([PaletteSection(title: "Recent Files", items: [Self.looking])], .recent)
        case .actions:
            let all = Self.catalog(engine).filter { $0.name != "help" }
            return ([PaletteSection(title: "Commands", items: all.map(\.plainRow))], nil)
        }
    }

    /// The screenshot suite's way to the field's suggestions (-SimplOpen palette:/gr): the field focused, that typed.
    func launch(_ engine: Engine) {
        guard let text = LaunchOpen.take("palette:") else { return }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            engine.query = text
            SearchField.focus(engine)
        }
    }

    /// Search Commands (⌘K): the field with "/" in it, every command listed.
    static func summon(_ engine: Engine) {
        engine.query = "/"
        SearchField.focus(engine)
    }

    /// The commands whose names the words start (every one, for no words), as the Search screen shows them.
    static func commandItems(matching words: String, engine: Engine) -> [PaletteItem] {
        let all = catalog(engine)
        let q = words.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return all.filter { $0.name != "help" }.map(\.plainRow) }
        guard q.count >= 2 else { return [] }
        return matching(all, q, strict: true).prefix(4).map(\.plainRow)
    }

    // MARK: - Running one

    /// A suggestion's action. From the field (`fromField`), the field is let go of first — emptied, or left holding the
    /// words searched — so its suggestions close and the keys go to the screen.
    static func perform(_ action: PaletteAction, engine: Engine, fromField: Bool) {
        switch action {
        case .fill(let text):
            engine.query = text // (the field keeps the cursor, listing what the command takes)
            SearchField.focus(engine)
            return
        case .search(let q):
            // (1.3.152) everything for the words, in the search itself: no screen of its own
            engine.query = q
            SearchField.focus(engine)
            return
        case .scope(let raw):
            FloatingSearch.shared.setScope(SearchScope(rawValue: raw), engine: engine)
            return
        case .nothing:
            return
        default:
            break
        }
        if fromField {
            engine.query = ""
            SearchField.resign(engine)
        }
        switch action {
        case .go(let place): engine.go(place)
        case .todo: engine.showTodo()
        case .open(let url, let title, let external): engine.openFromSearch(url, title: title, external: external)
        case .work(let url, let title):
            if let url, !url.isEmpty { engine.openWeb(url, title: title) } else { engine.showTodo() }
        case .newTask: engine.newTask()
        case .addTask(let title):
            Task {
                if await engine.act("addTask", ["title": title]) {
                    engine.changed()
                    engine.showTodo()
                } else {
                    engine.newTask()
                }
            }
        case .newMessage: engine.newMessage = true
        case .refresh: engine.refresh()
        case .reloadPage: engine.reload()
        case .settings: NotificationCenter.default.post(name: .simplOpenSettings, object: nil)
        case .whatsNew:
            engine.whatsNew = WhatsNewSheetItem(data: MacWhatsNew.recent)
        case .setup: engine.setup = true
        case .tour: MacTour.shared.start()
        case .look(let look): AppLook.set(look)
        case .back: engine.goBack()
        case .forward: engine.goForward()
        case .browser: NSWorkspace.shared.open(engine.web.baseURL)
        case .copy(let text): copyToPasteboard(text)
        case .tool(let kind): ToolsCenter.shared.popUp(kind, engine: engine)
        case .toolPlace(let tool, let course, let kind, let item):
            guard let t = toolsShown?.rows.first(where: { $0.id == tool }), let c = t.courses.first(where: { $0.id == course }) else { return }
            let it = c.items?.first(where: { $0.kind == kind && $0.id == item })
            if let a = ToolOpening.altaLaunch(t, in: c, item: it) { engine.askAlta(a) }
            ToolOpening.open(t, in: c, item: it, engine: engine)
        case .fill, .search, .scope, .nothing: break
        }
    }

    // MARK: - The commands

    /// Every command the field knows, as the web box's (hub.js COMMANDS) where the Mac has the same thing.
    static func catalog(_ engine: Engine) -> [PaletteCommand] {
        let lms = engine.lmsName
        let canvas = !engine.onBrightspace // (Brightspace has no Inbox or groups here)
        var c: [PaletteCommand] = []
        c.append(PaletteCommand(name: "dashboard", aliases: ["home", "today"], title: "Dashboard", hint: "What’s due and new, at a glance", symbol: "square.grid.2x2", key: "⌘1", action: .go(.dashboard)))
        // (1.3.170) To Do and the Calendar, one place: /todo and /calendar both open it, To Do shown beside the calendar
        c.append(PaletteCommand(name: "calendar", aliases: ["todo", "tasks", "planner", "cal", "schedule"], title: "To Do & Calendar", hint: "This week’s work beside your courses’ calendar", symbol: "calendar", key: "⌘2", action: .todo))
        c.append(PaletteCommand(name: "grades", aliases: ["gpa", "grade", "marks"], title: "Grades", hint: "Your GPA and every course’s grade — or one: /grades bio", symbol: "chart.bar.xaxis", key: "⌘4", takes: "a course", lists: .grades, quick: true, action: .go(.grades)))
        c.append(PaletteCommand(name: "notifications", aliases: ["alerts", "activity"], title: "Notifications", hint: "What’s new in your courses", symbol: "bell", key: "⌘5", action: .go(.notifications)))
        if canvas {
            c.append(PaletteCommand(name: "inbox", aliases: ["messages", "mail", "conversations"], title: "Inbox", hint: "Your messages", symbol: "tray", key: "⌘6", action: .go(.inbox)))
        }
        c.append(PaletteCommand(name: "courses", aliases: ["classes"], title: "All Courses", hint: "Every course you are in", symbol: "books.vertical", key: "⌘3", action: .go(.courses)))
        c.append(PaletteCommand(name: "course", aliases: ["class", "go"], title: "Open a Course", hint: "A course — or one of its sections: /course bio files", symbol: "book", takes: "a course, then a section", lists: .courses))
        if canvas {
            c.append(PaletteCommand(name: "groups", title: "Groups", hint: "Your groups", symbol: "person.2", action: .go(.groups)))
            c.append(PaletteCommand(name: "group", aliases: ["team"], title: "Open a Group", hint: "One of your groups", symbol: "person.2.fill", takes: "a group", lists: .groups))
        }
        c.append(PaletteCommand(name: "tools", aliases: ["tool", "widgets", "timer", "calculator"], title: "Tools", hint: "Timer, calculator, flashcards and more", symbol: "wrench.and.screwdriver", key: "⌘7", action: .go(.tools)))
        // (1.3.80) the chemistry tools, each opened straight from here in its popup over where you are
        c.append(PaletteCommand(name: "ptable", aliases: ["periodic", "periodic table", "elements", "element"], title: ToolKind.ptable.name, hint: "Every element, its trends and its facts", symbol: ToolKind.ptable.symbol, action: .tool(.ptable)))
        c.append(PaletteCommand(name: "lewis", aliases: ["lewis structures", "lewis structure", "dot structure", "resonance"], title: ToolKind.lewis.name, hint: "Bonds, lone pairs, formal charges and resonance", symbol: ToolKind.lewis.symbol, action: .tool(.lewis)))
        c.append(PaletteCommand(name: "molecule", aliases: ["molecules", "molecule builder", "vsepr", "3d molecule"], title: ToolKind.molecule.name, hint: "Build a molecule in 3D, shaped by VSEPR", symbol: ToolKind.molecule.symbol, action: .tool(.molecule)))
        c.append(PaletteCommand(name: "atom", aliases: ["atoms", "orbitals", "orbital", "electron cloud", "shells", "bohr"], title: ToolKind.atoms.name, hint: "Any element's shells, orbitals and electron cloud in 3D", symbol: ToolKind.atoms.symbol, action: .tool(.atoms)))
        // (tools) the chemistry calculators
        c.append(PaletteCommand(name: "balance", aliases: ["equation", "reaction", "coefficients", "balancer", "balance equation"], title: ToolKind.balance.name, hint: "Balance any chemical equation", symbol: ToolKind.balance.symbol, action: .tool(.balance)))
        c.append(PaletteCommand(name: "moles", aliases: ["molar mass", "molar", "mole", "grams", "stoichiometry", "limiting reagent", "percent yield", "empirical"], title: ToolKind.moles.name, hint: "Molar mass, moles, limiting reagent and yields", symbol: ToolKind.moles.symbol, action: .tool(.moles)))
        c.append(PaletteCommand(name: "gas", aliases: ["gas law", "gas laws", "ideal gas", "pv=nrt", "boyle", "charles", "pressure", "volume"], title: ToolKind.gas.name, hint: "PV = nRT and the combined law, one blank solved", symbol: ToolKind.gas.symbol, action: .tool(.gas)))
        c.append(PaletteCommand(name: "ph", aliases: ["solutions", "solution", "molarity", "dilution", "titration", "buffer", "acid", "base"], title: ToolKind.solution.name, hint: "Molarity, dilution, pH, titration and buffers", symbol: ToolKind.solution.symbol, action: .tool(.solution)))
        // (tools) the physics tools
        c.append(PaletteCommand(name: "motion", aliases: ["kinematics", "projectile", "projectiles", "velocity", "acceleration", "free fall"], title: ToolKind.motion.name, hint: "1D motion from any three of its five, and a projectile's path", symbol: ToolKind.motion.symbol, action: .tool(.motion)))
        c.append(PaletteCommand(name: "vectors", aliases: ["vector", "dot product", "cross product", "resultant", "components", "magnitude"], title: ToolKind.vectors.name, hint: "Add, dot and cross up to six vectors, drawn in 2D or 3D", symbol: ToolKind.vectors.symbol, action: .tool(.vectors)))
        c.append(PaletteCommand(name: "circuit", aliases: ["circuits", "ohm", "ohm's law", "resistor", "voltage", "current", "series", "parallel"], title: ToolKind.circuit.name, hint: "Build a DC circuit on a grid and read every part's V, I and P", symbol: ToolKind.circuit.symbol, action: .tool(.circuit)))
        // (tools) the study and maths tools, the same way
        c.append(PaletteCommand(name: "words", aliases: ["word count", "word counter", "characters", "reading time", "essay"], title: ToolKind.words.name, hint: "Words, characters, sentences and reading time", symbol: ToolKind.words.symbol, action: .tool(.words)))
        c.append(PaletteCommand(name: "stats", aliases: ["statistics", "mean", "standard deviation", "regression", "normal", "z-score", "t-test"], title: ToolKind.stats.name, hint: "Mean, SD, quartiles, regression, the normal and t distributions, t-tests", symbol: ToolKind.stats.symbol, action: .tool(.stats)))
        c.append(PaletteCommand(name: "matrix", aliases: ["matrices", "determinant", "inverse", "linear algebra", "system of equations", "eigenvalues", "rref"], title: ToolKind.matrix.name, hint: "Determinant, inverse, rank, RREF, solve A·x = b, eigenvalues", symbol: ToolKind.matrix.symbol, action: .tool(.matrix)))
        // (tools) the new tools, each opened in its popup over where you are
        c.append(PaletteCommand(name: "compress", aliases: ["shrink", "smaller", "file size", "upload limit", "compress files"], title: ToolKind.shrink.name, hint: "Pictures and PDFs made small enough for an upload box", symbol: ToolKind.shrink.symbol, action: .tool(.shrink)))
        c.append(PaletteCommand(name: "plan", aliases: ["study plan", "study planner", "schedule", "study time", "exam prep", "study"], title: ToolKind.plan.name, hint: "Study blocks from your due dates, a week at a glance", symbol: ToolKind.plan.symbol, action: .tool(.plan)))
        c.append(PaletteCommand(name: "verbs", aliases: ["verb", "conjugate", "conjugation", "spanish", "french", "german", "italian", "portuguese", "tense"], title: ToolKind.verbs.name, hint: "Any verb's tenses in Spanish, French, German, Italian or Portuguese", symbol: ToolKind.verbs.symbol, action: .tool(.verbs)))
        c.append(PaletteCommand(name: "external", aliases: ["external tools", "lti", "apps"], title: "External Tools", hint: "Every tool your courses use", symbol: "puzzlepiece.extension", action: .go(.externalTools)))
        // (1.3.152) as the web box's /open: a tool used through assignments asks which of them to open
        c.append(PaletteCommand(name: "open", aliases: ["launch"], title: "Open a Tool", hint: "Knewton Alta, Macmillan… — on the assignment you choose", symbol: "arrow.up.forward.app", takes: "a tool", lists: .tools))
        c.append(PaletteCommand(name: "due", aliases: ["upcoming", "soon", "week"], title: "Due", hint: "What is due: today, tomorrow, this week, or by name", symbol: "clock", takes: "today, tomorrow, week or a name", lists: .due))
        c.append(PaletteCommand(name: "overdue", aliases: ["late", "missing"], title: "Overdue", hint: "Past its date and not handed in", symbol: "exclamationmark.circle", takes: "a name (or nothing)", lists: .overdue))
        c.append(PaletteCommand(name: "assignment", aliases: ["hw", "homework", "assignments"], title: "Assignments", hint: "Find an assignment", symbol: "doc.text", takes: "an assignment", lists: .kinds(["Assignments"])))
        c.append(PaletteCommand(name: "quiz", aliases: ["quizzes", "test", "exam"], title: "Quizzes", hint: "Find a quiz", symbol: "checklist.checked", takes: "a quiz", lists: .kinds(["Assignments"])))
        c.append(PaletteCommand(name: "announcement", aliases: ["ann", "news", "announcements"], title: "Announcements", hint: "Find an announcement", symbol: "megaphone", takes: "an announcement", lists: .kinds(["Announcements"])))
        c.append(PaletteCommand(name: "discussion", aliases: ["disc", "thread", "discussions"], title: "Discussions", hint: "Find a discussion", symbol: "bubble.left.and.bubble.right", takes: "a discussion", lists: .kinds(["Discussions"])))
        c.append(PaletteCommand(name: "page", aliases: ["wiki", "pages"], title: "Pages", hint: "Find a page in your courses", symbol: "doc.richtext", takes: "a page", lists: .kinds(["Pages"])))
        c.append(PaletteCommand(name: "file", aliases: ["files", "read", "download", "pdf"], title: "Files", hint: "Find a course file — it opens in Quick Look", symbol: "folder", takes: "a file", lists: .kinds(["Files"])))
        c.append(PaletteCommand(name: "people", aliases: ["person", "who", "classmate", "teacher", "ta"], title: "People", hint: "Find someone in your courses", symbol: "person.crop.circle", takes: "a name", lists: .kinds(["People"])))
        c.append(PaletteCommand(name: "find", aliases: ["search", "show", "what", "whats"], title: "Search", hint: "Search everything for the words", symbol: "magnifyingglass", takes: "anything", lists: .words))
        c.append(PaletteCommand(name: "note", aliases: ["task", "remind", "add"], title: "Add a Task", hint: "A task for today in To Do: /note read chapter 4", symbol: "plus.circle", key: "⌘N", takes: "what to do", lists: .task))
        if canvas {
            c.append(PaletteCommand(name: "message", aliases: ["compose", "write", "email", "send"], title: "New Message", hint: "Write to a teacher or a classmate", symbol: "square.and.pencil", key: "⇧⌘N", action: .newMessage))
        }
        c.append(PaletteCommand(name: "reload", aliases: ["refresh", "update"], title: "Reload", hint: "Everything asked of \(lms) afresh", symbol: "arrow.clockwise", key: "⌘R", action: .refresh))
        c.append(PaletteCommand(name: "back", aliases: ["previous"], title: "Back", hint: "Where you were before", symbol: "chevron.left", key: "⌘[", action: .back))
        c.append(PaletteCommand(name: "forward", aliases: ["next"], title: "Forward", hint: "Where you went next", symbol: "chevron.right", key: "⌘]", action: .forward))
        c.append(PaletteCommand(name: "dark", aliases: ["night"], title: "Dark Appearance", hint: "Simpl in dark, whatever the Mac is set to", symbol: "moon", action: .look(.dark)))
        c.append(PaletteCommand(name: "light", aliases: ["day"], title: "Light Appearance", hint: "Simpl in light, whatever the Mac is set to", symbol: "sun.max", action: .look(.light)))
        c.append(PaletteCommand(name: "system", aliases: ["auto", "appearance", "theme", "look"], title: "System Appearance", hint: "Light or dark as the Mac is set", symbol: "circle.lefthalf.filled", action: .look(.system)))
        c.append(PaletteCommand(name: "settings", aliases: ["preferences", "options", "prefs"], title: "Settings", hint: "Simpl’s settings", symbol: "gearshape", key: "⌘,", action: .settings))
        c.append(PaletteCommand(name: "whatsnew", aliases: ["changes", "version", "new", "release"], title: "What’s New", hint: "What changed in this version", symbol: "sparkles", action: .whatsNew))
        c.append(PaletteCommand(name: "setup", aliases: ["goals"], title: "Guided Setup", hint: "Choose your courses and goals again", symbol: "checkmark.circle", action: .setup))
        c.append(PaletteCommand(name: "tour", aliases: ["welcome", "guide", "intro", "onboarding"], title: "Take the Tour", hint: "A quick look round the app", symbol: "signpost.right", action: .tour))
        c.append(PaletteCommand(name: "browser", aliases: ["web", "site", "canvas", "brightspace"], title: "Open \(lms) in Browser", hint: "The school’s own site", symbol: "safari", action: .browser))
        c.append(PaletteCommand(name: "help", aliases: ["?", "commands"], title: "Commands", hint: "Every command", symbol: "command", lists: .commands))
        return c
    }

    /// The commands a typed name could mean, best first.
    static func matching(_ all: [PaletteCommand], _ typed: String, strict: Bool) -> [PaletteCommand] {
        var ranked: [(rank: Int, index: Int, command: PaletteCommand)] = []
        for (i, c) in all.enumerated() {
            if let r = c.rank(typed, strict: strict) { ranked.append((rank: r, index: i, command: c)) }
        }
        ranked.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.index < $1.index }
        return ranked.map { $0.command }
    }

    /// The command by its name or one it answers to ("/what's due" is /what).
    static func named(_ all: [PaletteCommand], _ typed: String) -> PaletteCommand? {
        var s = typed.lowercased()
        if s.hasSuffix("'s") || s.hasSuffix("’s") { s.removeLast(2) }
        guard !s.isEmpty else { return nil }
        return all.first { $0.names.contains(s) }
    }

    // MARK: - What is typed

    private struct Typed {
        let raw: String
        let command: Bool
        let name: String
        let arg: String
        let hasArg: Bool

        init(_ raw: String) {
            self.raw = raw
            let t = raw.drop(while: { $0 == " " })
            guard let f = t.first, f == "/" || f == ">" else {
                command = false
                name = ""
                arg = ""
                hasArg = false
                return
            }
            command = true
            let rest = t.dropFirst()
            if let sp = rest.firstIndex(where: { $0 == " " }) {
                let n = String(rest[..<sp])
                let a = rest[sp...].trimmingCharacters(in: .whitespaces)
                if n.isEmpty { // ("/ grades": the name after the space)
                    name = a
                    arg = ""
                    hasArg = false
                } else {
                    name = n
                    arg = a
                    hasArg = true
                }
            } else {
                name = String(rest)
                arg = ""
                hasArg = false
            }
        }
    }

    /// What the app answers later: Canvas's search for one kind, the planner, the grades.
    private enum Job {
        case kinds(title: String, kinds: [String], q: String)
        case due(title: String, q: String, overdue: Bool)
        case grades(q: String)
        case recent // (1.3.152) the files and pages changed last
        case tools(q: String) // (1.3.152) /open
    }

    // MARK: - Words typed

    private func plainSections(_ t: Typed, _ engine: Engine) -> [PaletteSection] {
        let words = t.raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = words.lowercased()
        guard !q.isEmpty, !q.hasPrefix(Self.mark) else { return [] }
        // (1.3.152) a kind searched in: its own things alone (Work's and Files' come from the search)
        switch scope {
        case .courses:
            let items = Self.courseItems(q, engine, limit: 12)
            return [PaletteSection(title: "Courses", items: items.isEmpty ? [Self.hint("No course by that name", "book")] : items)]
        case .actions:
            let list = Self.matching(Self.catalog(engine), q, strict: false).filter { $0.name != "help" }
            return [PaletteSection(title: "Commands", items: list.isEmpty ? [Self.hint("No command by that name", "command")] : list.map(\.plainRow))]
        case .work, .files:
            return []
        case nil:
            break
        }
        var out: [PaletteSection] = []
        if let a = QuickSum.answer(words) {
            out.append(PaletteSection(title: "Answer", items: [PaletteItem(id: "answer", title: a.value, sub: a.sub, symbol: "equal.circle.fill", trailing: "Copy", action: .copy(a.value))]))
        }
        if q.count >= 2 {
            let cmds = Self.matching(Self.catalog(engine), q, strict: true).prefix(4).map(\.plainRow)
            if !cmds.isEmpty { out.append(PaletteSection(title: "Commands", items: cmds)) }
        }
        let courses = Self.courseItems(q, engine, limit: 5)
        if !courses.isEmpty { out.append(PaletteSection(title: "Courses", items: courses)) }
        if !engine.onBrightspace {
            let groups = Self.groupItems(q, engine, limit: 3)
            if !groups.isEmpty { out.append(PaletteSection(title: "Groups", items: groups)) }
        }
        return out
    }

    // MARK: - A command typed

    private func commandSections(_ t: Typed, _ engine: Engine) -> ([PaletteSection], Job?) {
        let all = Self.catalog(engine)
        if !t.hasArg {
            let list = Self.matching(all, t.name, strict: false)
            if list.isEmpty {
                let help = PaletteItem(id: "help", title: "/help", sub: "Every command", symbol: "command", action: .fill("/"))
                return ([PaletteSection(title: "No Command by That Name", items: [help, Self.searchRow(t.name, engine)])], nil)
            }
            return ([PaletteSection(title: "Commands", items: list.map(\.slashRow))], nil)
        }
        guard let cmd = Self.named(all, t.name) else {
            // ("/physics quiz tomorrow": no command by that name — the words searched)
            let words = "\(t.name) \(t.arg)".trimmingCharacters(in: .whitespaces)
            return ([PaletteSection(title: "Search", items: [Self.searchRow(words, engine)])], nil)
        }
        return argumentSections(cmd, t.arg, engine, all: all)
    }

    /// What a command takes, as a list that narrows as the rest is typed.
    private func argumentSections(_ cmd: PaletteCommand, _ arg: String, _ engine: Engine, all: [PaletteCommand]) -> ([PaletteSection], Job?) {
        let q = arg.lowercased()
        guard let lists = cmd.lists else {
            return ([PaletteSection(title: cmd.title, items: [cmd.slashRow])], nil)
        }
        switch lists {
        case .courses:
            let items = Self.courseItems(q, engine, limit: 10)
            return ([PaletteSection(title: "Courses", items: items.isEmpty ? [Self.hint("No course by that name", "book")] : items)], nil)
        case .groups:
            let items = Self.groupItems(q, engine, limit: 10)
            return ([PaletteSection(title: "Groups", items: items.isEmpty ? [Self.hint("No group by that name", "person.2")] : items)], nil)
        case .grades:
            return ([PaletteSection(title: "Grades", items: gradeItems(q, engine))], .grades(q: q))
        case .due:
            return ([PaletteSection(title: cmd.title, items: [Self.looking])], .due(title: cmd.title, q: q, overdue: false))
        case .overdue:
            return ([PaletteSection(title: cmd.title, items: [Self.looking])], .due(title: cmd.title, q: q, overdue: true))
        case .kinds(let kinds):
            if q.count < 2 { return ([PaletteSection(title: cmd.title, items: [Self.hint("Type part of its name…", cmd.symbol)])], nil) }
            return ([PaletteSection(title: cmd.title, items: [Self.looking])], .kinds(title: cmd.title, kinds: kinds, q: arg))
        case .words:
            if q.isEmpty { return ([PaletteSection(title: cmd.title, items: [Self.hint("Type what you are after…", cmd.symbol)])], nil) }
            return ([PaletteSection(title: cmd.title, items: [Self.searchRow(arg, engine)])], nil)
        case .task:
            var items: [PaletteItem] = []
            if !arg.isEmpty {
                items.append(PaletteItem(id: "task.add", title: "Add “\(arg)” to To Do", sub: "A task for today", symbol: "plus.circle.fill", trailing: "↩", action: .addTask(arg)))
            }
            items.append(PaletteItem(id: "task.new", title: "New Task…", sub: "With a day, a course, a priority and a repeat", symbol: "square.and.pencil", trailing: "⌘N", action: .newTask))
            return ([PaletteSection(title: cmd.title, items: items)], nil)
        case .commands:
            let list = Self.matching(all, q, strict: false).filter { $0.name != "help" }
            return ([PaletteSection(title: "Commands", items: list.map(\.slashRow))], nil)
        case .tools:
            if let d = toolsCache?.data, Date().timeIntervalSince(toolsCache!.at) < 300 {
                Self.toolsShown = d
                return ([Self.toolSection(d, arg)], nil)
            }
            return ([PaletteSection(title: "Open a Tool", items: [Self.looking])], .tools(q: arg))
        }
    }

    // MARK: - Rows

    private static let looking = PaletteItem(id: "looking", title: "Looking…", symbol: "hourglass", action: .nothing)

    private static func hint(_ text: String, _ symbol: String) -> PaletteItem {
        PaletteItem(id: "hint", title: text, symbol: symbol, action: .nothing)
    }

    private static func searchRow(_ words: String, _ engine: Engine) -> PaletteItem {
        PaletteItem(id: "search", title: "Search for “\(words)”", sub: "Everything in \(engine.lmsName)", symbol: "magnifyingglass", trailing: "↩", action: .search(words))
    }

    /// The courses whose code or name holds the words, the codes that start with them first.
    private static func courses(_ q: String, _ engine: Engine) -> [CourseRow] {
        let s = q.lowercased()
        guard !s.isEmpty else { return engine.courses }
        let found = engine.courses.filter { c in
            [c.code, c.name ?? "", c.nickname ?? "", c.original ?? ""].contains { $0.lowercased().contains(s) }
        }
        return found.filter { $0.code.lowercased().hasPrefix(s) } + found.filter { !$0.code.lowercased().hasPrefix(s) }
    }

    /// Your courses for the words — or, when none has them all, a course and one of its sections ("bio files"). (home-32)
    /// Each by the sidebar's name for it, its second line something new: its other name only where that says what the
    /// first does not, else its term and teacher.
    static func courseItems(_ q: String, _ engine: Engine, limit: Int) -> [PaletteItem] {
        let found = courses(q, engine)
        if !found.isEmpty {
            return found.prefix(limit).map { c in
                PaletteItem(id: "c.\(c.id)", title: c.code, sub: secondLine(c), symbol: "book.closed.fill", color: c.color, trailing: (c.unread ?? 0) > 0 ? "\(c.unread ?? 0) new" : nil, action: .go(.home("courses/\(c.id)")))
            }
        }
        return sectionItems(q, engine, limit: limit)
    }

    /// (home-32) A course's second line: its other name where it says something new (the engine's `altName`), else its
    /// term and teacher (`detail`); from a page before them, its name where it differs from the sidebar's.
    static func secondLine(_ c: CourseRow) -> String? {
        if c.altName != nil || c.detail != nil {
            return PreviewFormat.text(c.altName) ?? PreviewFormat.text(c.detail)
        }
        return c.name == c.code ? nil : c.name
    }

    private static func sectionItems(_ q: String, _ engine: Engine, limit: Int) -> [PaletteItem] {
        var words = q.split(separator: " ").map(String.init)
        guard words.count >= 2, let last = words.popLast(), last.count >= 2 else { return [] }
        let name = words.joined(separator: " ")
        var out: [PaletteItem] = []
        for c in courses(name, engine) {
            let ctx = "courses/\(c.id)"
            for s in engine.sections[ctx] ?? Sidebar.defaultSections {
                guard s.kind != "home", s.kind.lowercased().hasPrefix(last) || s.label.lowercased().hasPrefix(last) else { continue }
                out.append(PaletteItem(id: "s.\(ctx).\(s.kind)", title: "\(s.label) — \(c.code)", sub: secondLine(c), symbol: Glyph.section(s.kind), color: c.color, action: .go(.section(ctx, s.kind))))
            }
        }
        return Array(out.prefix(limit))
    }

    static func groupItems(_ q: String, _ engine: Engine, limit: Int) -> [PaletteItem] {
        let s = q.lowercased()
        let found = s.isEmpty ? engine.groups : engine.groups.filter { $0.name.lowercased().contains(s) }
        return found.prefix(limit).map { g in
            PaletteItem(id: "g.\(g.id)", title: g.name, sub: g.sub ?? "Group", symbol: "person.2.fill", color: g.color, action: .go(.home("groups/\(g.id)")))
        }
    }

    /// /grades: the overview (with the GPA once read) and each course's grade — the sidebar's scores at once, the
    /// Grades screen's own (with the letter) once they are in. (home-32) The GPA once, on the right, as the engine writes
    /// it; each course by the sidebar's name, its line saying something new: how much of it is graded.
    private func gradeItems(_ q: String, _ engine: Engine) -> [PaletteItem] {
        var items: [PaletteItem] = []
        let data = gradesCache?.data
        if q.isEmpty {
            let gpa = data.flatMap(Self.gpaShown)
            items.append(PaletteItem(id: "grades.all", title: "Grades Overview", sub: gpa == nil ? "Every course" : "Every course, and your GPA", symbol: "chart.bar.xaxis", trailing: gpa.map { "GPA \($0)" }, action: .go(.grades)))
        }
        if let data {
            for r in data.rows {
                guard q.isEmpty || r.code.lowercased().contains(q) || (r.name ?? "").lowercased().contains(q) else { continue }
                let score = [r.pctText, r.letter ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                let line = (PreviewFormat.text(r.gradedText) ?? PreviewFormat.text(r.altName)).map { "Grades · \($0)" } ?? "Grades"
                items.append(PaletteItem(id: "grade.\(r.id)", title: r.code, sub: line, symbol: "chart.bar.fill", color: r.color, trailing: score, action: .go(.section("courses/\(r.id)", "grades"))))
            }
        } else {
            for c in Self.courses(q, engine) {
                let line = PreviewFormat.text(c.altName).map { "Grades · \($0)" } ?? "Grades"
                items.append(PaletteItem(id: "grade.\(c.id)", title: c.code, sub: line, symbol: "chart.bar.fill", color: c.color, trailing: c.scoreText, action: .go(.section("courses/\(c.id)", "grades"))))
            }
        }
        if items.isEmpty { items.append(Self.hint("No course by that name", "chart.bar")) }
        return items
    }

    /// (home-32) The GPA as the engine writes it ("3.43", half up; none for "–"); from a page before `gpaText`, the raw
    /// GPA half up on its decimal value, as the engine would write it.
    private static func gpaShown(_ d: GradesData) -> String? {
        if let t = d.gpaText { return t.isEmpty || t == "–" ? nil : t }
        guard let g = d.gpa, g.isFinite else { return nil }
        let half = NSDecimalNumberHandler(roundingMode: .plain, scale: 2, raiseOnExactness: false, raiseOnOverflow: false,
                                          raiseOnUnderflow: false, raiseOnDivideByZero: false)
        return String(format: "%.2f", NSDecimalNumber(string: "\(g)").rounding(accordingToBehavior: half).doubleValue)
    }

    // MARK: - What is asked for

    private func run(_ job: Job, engine: Engine) async -> PaletteSection? {
        switch job {
        case .kinds(let title, let kinds, let q):
            try? await Task.sleep(nanoseconds: 280_000_000) // (a pause in the typing before Canvas is asked)
            guard !Task.isCancelled else { return nil }
            guard let d = try? await engine.call("search", ["q": q], as: SearchData.self) else {
                return PaletteSection(title: title, items: [Self.hint("\(engine.lmsName) could not be searched just now.", "exclamationmark.triangle")])
            }
            var items: [PaletteItem] = []
            for g in d.groups where kinds.contains(g.title) {
                for (i, r) in g.rows.enumerated() {
                    items.append(PaletteItem(id: "r.\(g.title).\(i).\(r.id)", title: r.title, sub: r.sub, symbol: SearchGlyph.of(g.title), color: r.color, trailing: r.external == true ? "↗" : nil, action: .open(url: r.url, title: r.title, external: r.external == true)))
                }
            }
            if items.isEmpty {
                items = [PaletteItem(id: "none", title: "Nothing for “\(q)”", sub: "Search everything instead", symbol: "magnifyingglass", action: .search(q))]
            }
            return PaletteSection(title: title, items: Array(items.prefix(8)))
        case .due(let title, let q, let overdue):
            guard let d = await todo(engine) else {
                return PaletteSection(title: title, items: [Self.hint("To Do could not be read just now.", "exclamationmark.triangle")])
            }
            let items = Self.dueItems(d, q: q, overdue: overdue)
            if items.isEmpty {
                return PaletteSection(title: title, items: [Self.hint(overdue ? "Nothing overdue." : "Nothing due in the next seven days.", "checkmark.circle")])
            }
            return PaletteSection(title: title, items: items)
        case .grades(let q):
            guard await grades(engine) != nil else { return nil } // (the sidebar's scores stay)
            return PaletteSection(title: "Grades", items: gradeItems(q, engine))
        case .recent:
            guard let d = try? await engine.call("searchRecent", as: SearchData.self) else {
                return PaletteSection(title: "Recent Files", items: [Self.hint("Your files could not be read just now.", "exclamationmark.triangle")])
            }
            let items = d.groups.flatMap { g in g.rows.map { r in PaletteItem(id: "f.\(r.id)", title: r.title, sub: r.sub, symbol: SearchGlyph.of(g.title), color: r.color, action: .open(url: r.url, title: r.title, external: r.external == true)) } }
            return PaletteSection(title: "Recent Files", items: items.isEmpty ? [Self.hint("No files in your courses yet.", "folder")] : Array(items.prefix(16)))
        case .tools(let q):
            guard let d = await tools(engine) else {
                return PaletteSection(title: "Open a Tool", items: [Self.hint("Your courses’ tools could not be read just now.", "exclamationmark.triangle")])
            }
            Self.toolsShown = d
            return Self.toolSection(d, q)
        }
    }

    /// (1.3.152) /open's list: the tools whose names hold what is typed — one used through assignments or module items asks
    /// which of them next ("/open Knewton Alta › "); one that is a course's own tab opens there, a row for each course. After
    /// the ›, that tool's assignments and module items in every course — what is still to do first, the soonest first —
    /// narrowed by what is typed after it.
    private static func toolSection(_ d: ExternalToolsData, _ raw: String) -> PaletteSection {
        if let bar = raw.range(of: "›") {
            let name = raw[..<bar.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()
            let q = raw[bar.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()
            guard let t = d.rows.first(where: { $0.name.lowercased() == name }) else {
                return PaletteSection(title: "Open a Tool", items: [hint("No tool by that name in your courses", "puzzlepiece.extension")])
            }
            var places: [(c: ExternalToolsData.Course, it: ExternalToolsData.Item, n: Int)] = []
            var n = 0
            for c in t.courses {
                for it in c.items ?? [] {
                    n += 1
                    guard q.isEmpty || it.title.lowercased().contains(q) || c.name.lowercased().contains(q) else { continue }
                    places.append((c, it, n))
                }
            }
            // (each course's list is in its order already: still to do, soonest first; the courses' merged the same way)
            places.sort { a, b in
                let ua = a.it.upcoming == true, ub = b.it.upcoming == true
                if ua != ub { return ua }
                if ua, let da = PaletteDates.parse(a.it.due), let db = PaletteDates.parse(b.it.due), da != db { return da < db }
                return a.n < b.n
            }
            let items = places.map { p in
                PaletteItem(id: "tp.\(p.c.id).\(p.it.kind).\(p.it.id)", title: p.it.title, sub: [p.c.name, p.it.sub ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), symbol: p.it.kind == "moduleItem" ? "square.stack.3d.up" : "doc.text", color: p.c.color, trailing: p.it.status?.word, action: .toolPlace(tool: t.id, course: p.c.id, kind: p.it.kind, item: p.it.id))
            }
            return PaletteSection(title: "\(t.name): Which Assignment?", items: items.isEmpty ? [hint("Nothing by that name in \(t.name)", "doc.text")] : items)
        }
        let q = raw.trimmingCharacters(in: .whitespaces).lowercased()
        var items: [PaletteItem] = []
        for t in d.rows where q.isEmpty || t.name.lowercased().contains(q) || t.host.lowercased().contains(q) {
            if (t.instances ?? 0) > 0 {
                let line = [t.courses.count == 1 ? t.courses[0].name : "\(t.courses.count) courses", "\(t.instances ?? 0) \(t.instances == 1 ? "assignment" : "assignments")"].joined(separator: " · ")
                items.append(PaletteItem(id: "tool.\(t.id)", title: t.name, sub: line, symbol: "puzzlepiece.extension", trailing: "Choose…", action: .fill("/open \(t.name) › ")))
            } else {
                for c in t.courses {
                    items.append(PaletteItem(id: "tool.\(t.id).\(c.id)", title: t.name, sub: c.name, symbol: "puzzlepiece.extension", color: c.color, trailing: "↗", action: .toolPlace(tool: t.id, course: c.id, kind: nil, item: nil)))
                }
            }
        }
        return PaletteSection(title: "Open a Tool", items: items.isEmpty ? [hint("No tool by that name in your courses", "puzzlepiece.extension")] : items)
    }

    private func tools(_ engine: Engine) async -> ExternalToolsData? {
        if let c = toolsCache, Date().timeIntervalSince(c.at) < 300 { return c.data }
        guard let d = try? await engine.call("externalTools", as: ExternalToolsData.self) else { return nil }
        toolsCache = (Date(), d)
        return d
    }

    /// (1.3.136) The school searched for what is typed, each kind its own section under the field (five rows at most).
    private func everything(_ q: String, engine: Engine) async -> [PaletteSection] {
        try? await Task.sleep(nanoseconds: 280_000_000) // (a pause in the typing before the school is asked)
        guard !Task.isCancelled, let d = try? await engine.call("search", ["q": q], as: SearchData.self) else { return [] }
        return d.groups.compactMap { g in
            let items = g.rows.prefix(5).enumerated().map { i, r in
                PaletteItem(id: "r.\(g.title).\(i).\(r.id)", title: r.title, sub: r.sub, symbol: SearchGlyph.of(g.title), color: r.color, trailing: r.external == true ? "↗" : nil, action: .open(url: r.url, title: r.title, external: r.external == true))
            }
            return items.isEmpty ? nil : PaletteSection(title: g.title, items: Array(items))
        }
    }

    /// The planner's work for /due (today, tomorrow, week, a name, or all that is still to come) and /overdue.
    private static func dueItems(_ d: TodoData, q: String, overdue: Bool) -> [PaletteItem] {
        let now = Date()
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let span: ClosedRange<Int>?
        switch q {
        case "today": span = 0...0
        case "tomorrow": span = 1...1
        case "week", "this week": span = 0...6
        default: span = nil
        }
        var seen = Set<String>()
        var found: [(date: Date?, row: WorkRow)] = []
        for r in d.sections.flatMap(\.rows) {
            guard !r.done, seen.insert(r.id).inserted else { continue }
            let date = PaletteDates.parse(r.date)
            if overdue {
                guard let date, date < now else { continue }
            } else if let span {
                guard let date else { continue }
                let n = cal.dateComponents([.day], from: today, to: cal.startOfDay(for: date)).day ?? 0
                guard span.contains(n) else { continue }
            } else if let date, date < today {
                continue // (what is past its date is /overdue's)
            }
            if span == nil, !q.isEmpty {
                let hit = r.title.lowercased().contains(q) || (r.course ?? "").lowercased().contains(q)
                guard hit else { continue }
            }
            found.append((date: date, row: r))
        }
        found.sort { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        return found.prefix(8).map { (f) -> PaletteItem in
            let r = f.row
            let sub = [r.course ?? "", r.when ?? r.time ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            return PaletteItem(id: "w.\(r.id)", title: r.title, sub: sub, symbol: Glyph.item(r.type ?? "assignment"), color: r.color, trailing: r.flag?.word, action: .work(url: r.custom == true ? nil : r.url, title: r.title))
        }
    }

    private func todo(_ engine: Engine) async -> TodoData? {
        if let c = todoCache, Date().timeIntervalSince(c.at) < 90 { return c.data }
        guard let d = try? await engine.read("todo", as: TodoData.self) else { return nil } // (1.3.78: as read ahead, if it is fresh)
        todoCache = (at: Date(), data: d)
        return d
    }

    private func grades(_ engine: Engine) async -> GradesData? {
        if let c = gradesCache, Date().timeIntervalSince(c.at) < 120 { return c.data }
        guard let d = try? await engine.read("grades", as: GradesData.self) else { return nil } // (1.3.78: as read ahead, if it is fresh)
        gradesCache = (at: Date(), data: d)
        return d
    }

    // MARK: - Publishing

    /// The sections shown, each row given what the field holds once it is picked.
    private func publish(_ list: [PaletteSection]) {
        var map: [String: PaletteItem] = [:]
        var out: [PaletteSection] = []
        for s in list where !s.items.isEmpty {
            var items: [PaletteItem] = []
            for var it in s.items {
                var token = Self.mark + it.title
                while map[token] != nil { token += Self.mark }
                it.token = token
                map[token] = it
                items.append(it)
            }
            out.append(PaletteSection(title: s.title, items: items))
        }
        picked = map
        sections = out
    }

    /// A section that answered later in the place of the one that waited for it (or after the rest).
    /// A section that answered later in the place of the one that waited for it — the same title, or (1.3.152: /open's
    /// "Looking…" answered as "Knewton Alta: Which Assignment?") the one that held "Looking…" — or after the rest.
    private static func merge(_ base: [PaletteSection], _ extra: PaletteSection) -> [PaletteSection] {
        var out = base
        if let i = out.firstIndex(where: { $0.title == extra.title }) ?? out.firstIndex(where: { $0.items.contains { $0.id == looking.id } }) {
            out[i] = extra
        } else {
            out.append(extra)
        }
        return out
    }
}

/// The planner's dates, as the page writes them (ISO 8601, with or without its fraction of a second).
private enum PaletteDates {
    static let full: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let plain = ISO8601DateFormatter()

    static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return full.date(from: s) ?? plain.date(from: s)
    }
}

// MARK: - The suggestions

/// A suggestion: its symbol, what it is and the line after it, a shortcut or a score at its end.
struct PaletteRow: View {
    let item: PaletteItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol)
                .font(.sCallout.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 22)
            Text(item.title)
                .font(.sBody)
                .lineLimit(1)
            if let sub = item.sub, !sub.isEmpty {
                Text(sub)
                    .font(.sCallout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if let t = item.trailing, !t.isEmpty {
                Text(t)
                    .font(.sCallout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var tint: Color { item.color.map { Color(hex: $0) } ?? Theme.accent }
}

/// A command as a glass button (the Search screen's): pressed, it runs.
struct CommandPill: View {
    let item: PaletteItem
    @EnvironmentObject private var engine: Engine

    var body: some View {
        Button {
            SearchPalette.perform(item.action, engine: engine, fromField: false)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.symbol)
                    .font(.sCallout.weight(.semibold))
                    .foregroundStyle(item.color.map { Color(hex: $0) } ?? Theme.accent)
                Text(item.title)
                    .font(.sCallout.weight(.medium))
                    .lineLimit(1)
                if let t = item.trailing, !t.isEmpty {
                    Text(t)
                        .font(.sFootnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassCapsule(interactive: true)
        .help(item.sub ?? item.title)
    }
}

/// The symbol for a kind of search result.
enum SearchGlyph {
    static func of(_ group: String) -> String {
        switch group {
        case "Courses": return "books.vertical.fill"
        case "Assignments": return "doc.text.fill"
        case "Announcements": return "megaphone.fill"
        case "Pages": return "doc.richtext.fill"
        case "Discussions": return "bubble.left.and.bubble.right.fill"
        case "Files": return "folder.fill"
        case "People": return "person.crop.circle.fill"
        default: return "magnifyingglass"
        }
    }
}

// MARK: - A sum

/// A sum typed in the search field, worked out (hub.js quickAnswers): "12*4", "(3+4)/2", "2^10", "15% of 80". A date or
/// a number with dashes ("10-12") is not one.
enum QuickSum {
    static func answer(_ raw: String) -> (value: String, sub: String)? {
        let q = raw.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, q.count <= 80 else { return nil }
        if let p = percentOf(q) { return p }
        let ops = CharacterSet(charactersIn: "+-*/^×÷−()")
        let allowed = CharacterSet(charactersIn: "0123456789.+-*/^×÷−()% ")
        let dashed = CharacterSet(charactersIn: "0123456789.- ")
        guard q.rangeOfCharacter(from: .decimalDigits) != nil,
              q.unicodeScalars.contains(where: { ops.contains($0) }),
              q.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              !q.unicodeScalars.allSatisfy({ dashed.contains($0) }) else { return nil }
        var parser = SumParser(q)
        guard let v = parser.parse(), v.isFinite else { return nil }
        return (format(v), "\(q) =")
    }

    private static func percentOf(_ q: String) -> (value: String, sub: String)? {
        guard let rx = try? NSRegularExpression(pattern: "^(\\d+(?:\\.\\d+)?)\\s*%\\s*(?:of|×|\\*)\\s*(\\d+(?:\\.\\d+)?)$", options: [.caseInsensitive]),
              let m = rx.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)), m.numberOfRanges == 3,
              let r1 = Range(m.range(at: 1), in: q), let r2 = Range(m.range(at: 2), in: q),
              let a = Double(q[r1]), let b = Double(q[r2]) else { return nil }
        return (format(a / 100 * b), "\(q[r1])% of \(q[r2])")
    }

    static func format(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }
        return String(format: "%.10g", v)
    }
}

/// + − × ÷ ^ ( ) and a percent sign after a number, in the usual order.
private struct SumParser {
    private let c: [Character]
    private var i = 0

    init(_ s: String) {
        c = s.compactMap { ch -> Character? in
            switch ch {
            case " ": return nil
            case "×": return "*"
            case "÷": return "/"
            case "−": return "-"
            default: return ch
            }
        }
    }

    mutating func parse() -> Double? {
        guard let v = expr(), i == c.count else { return nil }
        return v
    }

    private mutating func expr() -> Double? {
        guard var v = term() else { return nil }
        while i < c.count, c[i] == "+" || c[i] == "-" {
            let op = c[i]
            i += 1
            guard let r = term() else { return nil }
            v = op == "+" ? v + r : v - r
        }
        return v
    }

    private mutating func term() -> Double? {
        guard var v = power() else { return nil }
        while i < c.count, c[i] == "*" || c[i] == "/" {
            let op = c[i]
            i += 1
            guard let r = power() else { return nil }
            v = op == "*" ? v * r : v / r
        }
        return v
    }

    private mutating func power() -> Double? {
        guard let b = unary() else { return nil }
        if i < c.count, c[i] == "^" {
            i += 1
            guard let e = power() else { return nil }
            return pow(b, e)
        }
        return b
    }

    private mutating func unary() -> Double? {
        if i < c.count, c[i] == "-" {
            i += 1
            return unary().map { -$0 }
        }
        if i < c.count, c[i] == "+" {
            i += 1
            return unary()
        }
        return postfix()
    }

    private mutating func postfix() -> Double? {
        guard var v = primary() else { return nil }
        while i < c.count, c[i] == "%" {
            i += 1
            v /= 100
        }
        return v
    }

    private mutating func primary() -> Double? {
        guard i < c.count else { return nil }
        if c[i] == "(" {
            i += 1
            guard let v = expr(), i < c.count, c[i] == ")" else { return nil }
            i += 1
            return v
        }
        let start = i
        while i < c.count, c[i].isASCII, c[i].isNumber || c[i] == "." { i += 1 }
        guard i > start else { return nil }
        return Double(String(c[start..<i]))
    }
}

// MARK: - The field itself, and the app's look

/// The search, from outside it: (1.3.152) the floating search (FloatingSearch.swift) brought up with the cursor in its
/// field — Search Commands, a command completed — or put away once a row has run.
@MainActor
enum SearchField {
    static func focus(_ engine: Engine) {
        if let window = engine.hostView.window, !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
        FloatingSearch.shared.show(engine)
    }

    static func resign(_ engine: Engine) {
        FloatingSearch.shared.hide(engine)
    }
}

/// Light or dark for the app's windows (/dark, /light, /system), kept for the next launch under the key the app reads as
/// it starts (SimplApp.swift's AppDelegate: SimplAppearance, which the screenshot suite passes as an argument).
enum AppLook: String, Hashable {
    case light, dark, system

    @MainActor
    static func set(_ look: AppLook) {
        let d = UserDefaults.standard
        switch look {
        case .system:
            d.removeObject(forKey: "SimplAppearance")
            NSApp.appearance = nil
        case .light:
            d.set("light", forKey: "SimplAppearance")
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            d.set("dark", forKey: "SimplAppearance")
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
