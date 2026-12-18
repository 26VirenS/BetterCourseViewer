import AppKit
import SwiftUI
import WebKit

// (1.3.241) Tabs, as Safari has them. What opened in a window or a popup of its own — an external tool, a page of the
// school's own the app has no screen for, another site's link, a quiz, a Knewton Alta assignment, a Macmillan Learning or
// ALEKS one, one of Simpl's own tools opened whole — opens in a tab of the window instead. The tab bar is under the
// toolbar, over the screen's side of the window (clear of the sidebar), and shows only while a tab is open: Simpl's own
// screens first (the screen showing, by its name), then the tabs, each as wide as the others, the one in front raised.
// A tab's × shows as the pointer is over it, at its left, as Safari's; ⌘W closes the tab in front (⇧⌘W the window),
// ⇧⌘] and ⇧⌘[ go from tab to tab, and a press on a row of the sidebar shows Simpl's screens again. A tab keeps its page
// as it was while another is in front. Back, Forward and Reload in the toolbar are the page's in a page's tab.
// (1.4.2) A file from the school opens in a tab too (its preview window's Share, Open in its app and Download over it),
// and so does the feedback on a piece of work, with its files. (1.4.3) Popups stay popups: What's New, History and Help,
// the short forms. An assignment, a discussion or announcement, a page opens in a tab of its own, from wherever it is
// opened (a course's lists, To Do, Grades, the Dashboard, the search) — its Previous, Next and the rest in a bar at the
// tab's top, not the toolbar. An assignment's Feedback and Rubric tabs keep together right after its tab (or, its tab
// closed, after a label of its name: a press shows it, its × closes them); closing the assignment closes them too.
// (1.4.9) ⌘-click opens anything in a tab behind; a file's tab opens at the click, its progress along the tab's foot;
// tabs closed by their × keep their width a moment; ⌘W closes tabs, never the main window.

/// A window's tabs (each window of Simpl has its own: `Engine.tabs`).
@MainActor
final class AppTabs: ObservableObject {
    enum Kind: Hashable {
        /// An external tool, a page of the school's own, another site: a web page (as many as are opened).
        case page
        /// A quiz (`Engine.quiz`), Knewton Alta's assignment (`Engine.alta`), Macmillan's or ALEKS's
        /// (`Engine.lookTool`): (1.4.6) each in a tab of its own, (1.4.19) a quiz's too. Simpl's own tool (ToolsCenter):
        /// one at a time, as its popup was.
        case quiz, alta, look, tool
        /// (1.4.2) A file from the school, previewed (as many as are opened).
        case file
        /// (1.4.2) What a popup over the window showed, by the popup's key (`FloatingPopups.present`): an assignment's
        /// feedback, (1.4.3) its rubric.
        case view(String)
        /// (1.4.3) A screen of Simpl's own: an assignment, a discussion or announcement, a page.
        case screen(Route)
    }

    /// (1.4.3) What a tab belongs to — an assignment, for its Feedback and Rubric — shown as a label before its tabs.
    struct Group {
        /// The assignment ("course/id").
        let id: String
        /// Its name, on the label.
        let title: String
        /// Its screen, shown by a press on the label.
        let route: Route?
    }

    /// (1.4.2) A file's tab: the file (in Simpl's own folder), its name, and its copy in Downloads once it has one.
    /// (1.4.9) Its tab opens the moment the file is clicked, and the file comes into it: how far it has got shows in the
    /// tab bar, and several can come at once.
    @MainActor
    final class TabFile: ObservableObject {
        /// The file, once it is in (nil while it comes).
        @Published private(set) var file: URL? = nil
        /// Its name (a Canvas file's link: Canvas's own name for it, once Canvas says).
        @Published var name: String
        /// Where it was fetched from: a second click on the same file brings its tab forward.
        let source: URL?
        @Published var saved: URL? = nil
        /// How far it has come (0…1; nil while its size is not known).
        @Published var progress: Double? = nil
        /// Why it could not be fetched.
        @Published var failure: String? = nil
        /// Stops the fetch (its tab closed while it comes).
        var stop: (() -> Void)?
        /// Fetches it again (its tab's Try Again).
        var retry: (() -> Void)?
        /// Its tab closed.
        private(set) var gone = false

        init(file: URL, name: String, source: URL? = nil) {
            self.name = name
            self.source = source
            _file = Published(initialValue: file)
        }

        init(coming name: String, source: URL?) {
            self.name = name
            self.source = source
        }

        var coming: Bool { file == nil && failure == nil }

        func arrived(_ url: URL) {
            file = url
            progress = nil
            failure = nil
            stop = nil
        }

        func failed(_ why: String) {
            failure = why
            progress = nil
            stop = nil
        }

        func restarting() {
            failure = nil
            progress = nil
        }

        func closed() {
            gone = true
            stop?()
            stop = nil
        }
    }

    struct Tab: Identifiable {
        let id = UUID()
        let kind: Kind
        /// A page's launch and its web view's state.
        var launch: ToolLaunch?
        var browser: ToolBrowser?
        /// (1.4.2) A popup's title, in its tab.
        var title: String?
        /// (1.4.2) A file's tab: the file.
        var file: TabFile?
        /// (1.4.3) What it belongs to (an assignment's Feedback and Rubric).
        var group: Group?
        /// (1.4.5) The tab in front when it opened (nil: Simpl's own screens): closed while in front, that one comes back
        /// (or, closed since, the one it came from in turn).
        var from: UUID?
        /// (1.4.6) A Macmillan Learning or ALEKS assignment's tab: the assignment (each in a tab of its own).
        var look: LookLaunch?
        /// (1.4.6) A Knewton Alta assignment's tab: the assignment (each in a tab of its own).
        var alta: AltaLaunch?
        /// (1.4.19) A quiz's tab: the quiz (each in a tab of its own — another opened never takes its place).
        var quiz: QuizLaunch?
    }

    @Published private(set) var tabs: [Tab] = []
    /// The tab in front: nil while Simpl's own screens are.
    @Published private(set) var selected: UUID?
    /// Held open by what they show for now (Alta's dialog up): their × does nothing meanwhile.
    private var held: Set<UUID> = []
    /// (1.4.19) A quiz's tab in the middle of an attempt: the same quiz asked for again only brings it forward.
    private var busy: Set<UUID> = []
    /// What a tab's × asks first (a quiz's attempt: Leave the quiz?) — false keeps it open.
    private var asks: [UUID: () -> Bool] = [:]
    /// (1.4.2) What a popup's tab shows, and who put it up told when it closes.
    @Published private(set) var views: [UUID: AnyView] = [:]
    private var closers: [UUID: () -> Void] = [:]
    /// (1.4.13) Alta's, Macmillan's and ALEKS's tabs put back after a restart (WindowResume) that have not been in front
    /// since: each opens its tool only once it first comes to the front — five kept do not open five at once.
    @Published private(set) var waiting: Set<UUID> = []
    private weak var engine: Engine?
    /// (1.4.2) Every window's tabs, to find a window's own by the window (a file opened from it).
    private static let all = NSHashTable<AppTabs>.weakObjects()

    init(engine: Engine) {
        self.engine = engine
        Self.all.add(self)
        TabKeys.install() // (1.4.8: ⌃Tab and ⌃⇧Tab, as Safari's)
        Self.watchClicks() // (1.4.9: ⌘-click, a tab behind)
    }

    /// (1.4.9) The main window's tabs (not another window's of Simpl's): ⌘W never closes that window — only its tabs.
    var inMainWindow: Bool { engine?.primary == nil }

    // MARK: - (1.4.9) ⌘-click: a new tab behind the one in front, as Safari's

    /// When the last ⌘-click came (a plain click or a key since clears it): what it opens goes into a tab behind.
    private static var commandClickAt: Date?
    private static var clickWatch: Any?

    private static func watchClicks() {
        guard clickWatch == nil else { return }
        clickWatch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { e in
            let command = e.type == .leftMouseDown && e.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
            MainActor.assumeIsolated { AppTabs.commandClickAt = command ? Date() : nil }
            return e
        }
    }

    /// Whether what opens now was ⌘-clicked — the ⌘-click used up by it. (A file or a tool may take a moment to be
    /// asked for: ten seconds.)
    private static func takeBehind() -> Bool {
        guard let at = commandClickAt else { return false }
        commandClickAt = nil
        return Date().timeIntervalSince(at) < 10
    }

    /// The tab last opened behind, and the tab in front then: the next one opened behind goes after it.
    private var lastBehind: (from: UUID?, id: UUID)?

    /// (1.4.9) The tabs in the order they were last in front (the last, last): ⌘W on Simpl's own screens closes the one
    /// last in front.
    private var recent: [UUID] = []

    /// An existing tab asked for again: brought to the front — or, ⌘-clicked, left where it is.
    private func bring(_ id: UUID, behind: Bool) {
        if !behind { select(id) }
        lastOpened = Date()
    }

    /// (1.4.2) The window these tabs are in.
    var window: NSWindow? { engine?.hostView.window }

    /// (1.4.2) The tabs of the window of Simpl's that is `window` (nil: none is).
    static func of(_ window: NSWindow?) -> AppTabs? {
        guard let window else { return nil }
        return all.allObjects.first { $0.engine?.hostView.window === window }
    }

    var current: Tab? { selected.flatMap { id in tabs.first { $0.id == id } } }
    /// The page in front, if a page's tab is.
    var currentBrowser: ToolBrowser? { current?.browser }

    private static let motion = Animation.easeOut(duration: 0.18)

    func select(_ id: UUID?) {
        guard selected != id, id == nil || tabs.contains(where: { $0.id == id }) else { return }
        withAnimation(Self.motion) { setFront(id) }
    }

    /// The tab in front set — (1.4.5) and, one nested in a group, remembered as the group's piece in front.
    private func setFront(_ id: UUID?) {
        selected = id
        if let id, let t = tabs.first(where: { $0.id == id }), let g = t.group?.id, head(of: g) != nil { groupFront[g] = id }
        if let id, waiting.contains(id) {
            // (1.4.13) a tab put back, in front for the first time: its tool opened now, asked of the engine as when it
            // was first opened (Alta's session begun at once; refreshes held off while it is open)
            waiting.remove(id)
            let t = tabs.first { $0.id == id }
            if let a = t?.alta { engine?.alta = a }
            if let l = t?.look { engine?.lookTool = l }
            if OpenClock.verbose {
                NSLog("[Simpl] tabs: %@ opened as it came to the front, %d still waiting", t?.alta?.title ?? t?.look?.title ?? "", waiting.count)
            }
        }
        if let id {
            recent.removeAll { $0 == id }
            recent.append(id)
            if recent.count > 50 { recent.removeFirst(recent.count - 50) }
        }
    }

    // MARK: - (1.4.5) Groups nested under their tab

    /// The piece of each group last in front (its assignment's own screen, or a piece under it): the group's tab, pressed
    /// again, shows it.
    private var groupFront: [String: UUID] = [:]

    // MARK: - (1.4.8) Reopen Last Closed Tab

    /// What a closed tab showed, to open it again (⇧⌘T, as Safari's): screens, pages, files, Alta's, Macmillan's and
    /// ALEKS's assignments — not the quiz being taken, Feedback, a rubric or Simpl's own tools.
    struct Closed {
        let kind: Kind
        let title: String?
        let launch: ToolLaunch?
        let file: TabFile?
        let group: Group?
        let look: LookLaunch?
        let alta: AltaLaunch?
    }

    /// The tabs closed, the last closed last (twenty at most).
    @Published private(set) var closed: [Closed] = []

    private func remember(_ t: Tab) {
        switch t.kind {
        case .screen, .page, .file, .look, .alta: break
        default: return
        }
        closed.append(Closed(kind: t.kind, title: t.title, launch: t.launch, file: t.file, group: t.group, look: t.look, alta: t.alta))
        if closed.count > 20 { closed.removeFirst(closed.count - 20) }
    }

    /// File ▸ Reopen Last Closed Tab (⇧⌘T): the tab closed last, open again where it was — under its assignment's tab,
    /// if it was under one.
    func reopenClosed() {
        while let c = closed.popLast() {
            var t: Tab
            switch c.kind {
            case .screen(let r):
                open(route: r, title: c.title ?? "")
                return
            case .page:
                guard let l = c.launch else { continue }
                t = Tab(kind: .page, launch: ToolLaunch(title: l.title, args: l.args), browser: ToolBrowser())
            case .file:
                guard let f = c.file, let url = f.file, FileManager.default.fileExists(atPath: url.path) else { continue }
                t = Tab(kind: .file)
                t.file = TabFile(file: url, name: f.name, source: f.source)
            case .look:
                guard let l = c.look else { continue }
                t = Tab(kind: .look)
                t.look = l
            case .alta:
                guard let a = c.alta else { continue }
                t = Tab(kind: .alta)
                t.alta = a
            default:
                continue
            }
            t.group = c.group
            insert(t)
            // (Alta's or Macmillan's asked of the engine again, as when it was opened: its tab is the one just made)
            if let l = t.look { engine?.lookTool = l }
            if let a = t.alta { engine?.alta = a }
            return
        }
    }

    /// The assignment's own tab, at the head of its group (open).
    func head(of group: String) -> Tab? {
        tabs.first { $0.group?.id == group && isHead($0) }
    }

    /// One of a group's pieces — Feedback, the Rubric, a tool or a page opened from the assignment — under its open
    /// assignment's tab: not in the bar of tabs, but in the bar that hangs under that tab while it is in front.
    func isNested(_ t: Tab) -> Bool {
        guard let g = t.group?.id, !isHead(t) else { return false }
        return head(of: g) != nil
    }

    /// The tabs of the bar: each but those nested under their assignment's.
    var topLevel: [Tab] { tabs.filter { !isNested($0) } }

    /// The tab of the bar that stands for `t`: its assignment's, when it is nested.
    func top(of t: Tab) -> Tab {
        if isNested(t), let g = t.group?.id, let h = head(of: g) { return h }
        return t
    }

    /// The bar's tab in front (an assignment's, while one of its pieces is).
    var selectedTop: UUID? { current.map { top(of: $0).id } }

    /// What a press on a tab of the bar shows: an assignment's, its piece last in front.
    func front(of t: Tab) -> UUID {
        guard isHead(t), let g = t.group?.id, let id = groupFront[g], tabs.contains(where: { $0.id == id }) else { return t.id }
        return id
    }

    /// A group's pieces under its assignment, in order.
    func pieces(of group: String) -> [Tab] {
        tabs.filter { $0.group?.id == group && !isHead($0) }
    }

    /// The group in front, while it has pieces: its assignment's tab and them (the bar under the tab shows them).
    var nestedFront: (head: Tab, pieces: [Tab])? {
        guard let t = current, let g = t.group?.id, let h = head(of: g) else { return nil }
        let p = pieces(of: g)
        return p.isEmpty ? nil : (h, p)
    }

    /// Simpl's own screens in front.
    func showApp() { select(nil) }

    /// The window moved to another screen of its own (the sidebar, a link, the search): its screens in front — unless a
    /// tab has only just opened (a screen that opens one as it arrives).
    func moved() {
        guard Date().timeIntervalSince(lastOpened) > 0.6 else { return }
        showApp()
    }

    private var lastOpened = Date.distantPast

    /// A page in a tab: the tab showing the same launch brought to the front, else a new one after the tab in front.
    /// (1.4.9) ⌘-clicked, any of these opens a new tab behind the one in front instead (Safari's way), and leaves one
    /// already open where it is.
    func open(_ launch: ToolLaunch) {
        let behind = Self.takeBehind()
        if let t = tabs.first(where: { $0.kind == .page && $0.launch?.title == launch.title && $0.launch?.args == launch.args }) {
            bring(t.id, behind: behind)
            return
        }
        insert(Tab(kind: .page, launch: launch, browser: ToolBrowser()), behind: behind)
    }

    /// (1.4.2) A file in a tab: the tab already showing it brought to the front, else a new one after the tab in front.
    func open(file: URL, name: String, source: URL? = nil) {
        let behind = Self.takeBehind()
        if let t = tabs.first(where: { $0.kind == .file && ($0.file?.file == file || (source != nil && $0.file?.source == source)) }) {
            bring(t.id, behind: behind)
            return
        }
        var t = Tab(kind: .file)
        t.file = TabFile(file: file, name: name, source: source)
        insert(t, behind: behind)
    }

    /// (1.4.9) A file's tab, opened the moment the file is clicked, for the file to come into (FilePreview.fetch) — nil
    /// when a tab of that file is open already (brought forward; one that could not get it tries again).
    func openComing(_ name: String, source: URL?) -> TabFile? {
        let behind = Self.takeBehind()
        if let source, let t = tabs.first(where: { $0.kind == .file && $0.file?.source == source }) {
            if let f = t.file, f.failure != nil { f.retry?() }
            bring(t.id, behind: behind)
            return nil
        }
        let f = TabFile(coming: name, source: source)
        var t = Tab(kind: .file)
        t.file = f
        insert(t, behind: behind)
        return f
    }

    /// (1.4.9) The tab a file was coming into closed by what fetched it (the school's own page for it instead).
    static func closeTab(of file: TabFile) {
        for tabs in all.allObjects {
            if let t = tabs.tabs.first(where: { $0.file === file }) { tabs.close(t.id, force: true) }
        }
    }

    /// (1.4.6) A Macmillan Learning or ALEKS assignment in a tab of its own — never in place of another's — nested under
    /// the assignment it was opened from: the tab already showing that assignment brought to the front instead.
    func open(look l: LookLaunch) {
        let behind = Self.takeBehind()
        if let t = tabs.first(where: { t in t.look.map { $0.id == l.id || ($0.look == l.look && $0.course == l.course && $0.assignment == l.assignment && $0.moduleItem == l.moduleItem) } ?? false }) {
            // (1.4.13: one put back and not opened yet opens what is asked now)
            if waiting.contains(t.id), let i = tabs.firstIndex(where: { $0.id == t.id }) { tabs[i].look = l }
            bring(t.id, behind: behind)
            return
        }
        var t = Tab(kind: .look)
        t.look = l
        insert(t, behind: behind)
    }

    /// (1.4.6) A Knewton Alta assignment in a tab of its own, as a Macmillan one.
    func open(alta a: AltaLaunch) {
        let behind = Self.takeBehind()
        if let t = tabs.first(where: { t in t.alta.map { $0.id == a.id || ($0.course == a.course && $0.assignment == a.assignment) } ?? false }) {
            // (1.4.13: one put back and not opened yet takes this launch — the session the engine began for it)
            if waiting.contains(t.id), let i = tabs.firstIndex(where: { $0.id == t.id }) { tabs[i].alta = a }
            bring(t.id, behind: behind)
            return
        }
        var t = Tab(kind: .alta)
        t.alta = a
        insert(t, behind: behind)
    }

    /// (1.4.19) A quiz in a tab of its own, as Alta's and Macmillan's — never in place of another quiz's — nested under the
    /// assignment it was opened from. The tab already showing that quiz is brought to the front instead: shown what is
    /// asked now (its feedback, say) unless an attempt is under way in it. A quiz always opens in front, ⌘-clicked or not.
    func open(quiz q: QuizLaunch) {
        _ = Self.takeBehind()
        if let i = tabs.firstIndex(where: { t in t.quiz.map { $0.course == q.course && $0.quiz == q.quiz } ?? false }) {
            let t = tabs[i]
            if let old = t.quiz, !busy.contains(t.id), old.id != q.id,
               old.feedback != q.feedback || old.review != q.review || old.begin != q.begin || old.startAt != q.startAt {
                tabs[i].quiz = q
            }
            bring(t.id, behind: false)
            return
        }
        var t = Tab(kind: .quiz)
        t.quiz = q
        insert(t)
    }

    /// (1.4.3) A screen in a tab of its own: the tab already showing it brought to the front, else a new one after the
    /// tab in front — or in place of the tab whose Previous or Next asked for it (`replacing`; (1.4.9) ⌘-clicked, a new
    /// tab behind instead).
    func open(route: Route, title: String = "") {
        let behind = Self.takeBehind()
        if behind { replacing = nil }
        if let t = tabs.first(where: { $0.kind == .screen(route) }) {
            replacing = nil
            bring(t.id, behind: behind)
            return
        }
        var t = Self.screenTab(route, title: title)
        if let r = replacing, let i = tabs.firstIndex(where: { $0.id == r }) {
            replacing = nil
            let old = tabs[i]
            t.from = old.from // (1.4.5: closed, it goes back where the one it took the place of would have)
            withAnimation(Self.motion) {
                tabs[i] = t
                for j in tabs.indices where tabs[j].from == old.id { tabs[j].from = t.id }
                if selected == old.id { setFront(t.id) }
            }
            // (the assignment it took the place of: its Feedback and Rubric go with it)
            if let g = old.group?.id, g != t.group?.id { for c in tabs where c.group?.id == g { close(c.id) } }
            lastOpened = Date()
            return
        }
        insert(t, behind: behind)
    }

    /// (1.4.3) The tab whose Previous or Next is opening another screen: the next screen opened takes its place.
    var replacing: UUID?

    /// (1.4.4) A screen's tab as `open(route:title:)` makes it: an assignment's heads a group of its own.
    static func screenTab(_ route: Route, title: String?) -> Tab {
        var t = Tab(kind: .screen(route))
        if let title, !title.isEmpty { t.title = title }
        if case .assignment(let course, let id) = route {
            t.group = Group(id: "\(course)/\(id)", title: t.title ?? "Assignment", route: route)
        }
        return t
    }

    /// (1.4.4) The tabs the window had when Simpl last quit, put back as they were (Support/WindowResume.swift) — only
    /// into a window with none yet. (1.4.13) Alta's, Macmillan's and ALEKS's wait to open their tool until they come to
    /// the front (`waiting`): the one in front opens now.
    func restore(_ list: [Tab], selected index: Int?) {
        guard tabs.isEmpty, !list.isEmpty else { return }
        tabs = list
        waiting = Set(list.filter { $0.kind == .alta || $0.kind == .look }.map(\.id))
        setFront(index.flatMap { list.indices.contains($0) ? list[$0].id : nil })
        lastOpened = Date()
    }

    /// (1.4.3) A screen's name, told by the screen in its tab (its chip and the window's title; an assignment's, its
    /// group's label too).
    func setTitle(_ id: UUID, _ title: String) {
        guard let i = tabs.firstIndex(where: { $0.id == id }), tabs[i].title != title else { return }
        tabs[i].title = title
        if let g = tabs[i].group, isHead(tabs[i]) {
            let named = Group(id: g.id, title: title, route: g.route)
            for j in tabs.indices where tabs[j].group?.id == g.id { tabs[j].group = named }
        }
    }

    /// (1.4.3) The assignment's own tab, at the head of its group.
    func isHead(_ t: Tab) -> Bool {
        if case .screen = t.kind, t.group != nil { return true }
        return false
    }

    /// (1.4.2) What a popup would have shown, in a tab — or, one already showing under `key`, shown what is asked of it
    /// now and brought to the front. `onClose` is told when it closes, however it is closed.
    func present(_ key: String, title: String, view: AnyView, group: Group? = nil, onClose: (() -> Void)?) {
        let behind = Self.takeBehind()
        if let i = tabs.firstIndex(where: { $0.kind == .view(key) }) {
            var t = tabs[i]
            t.title = title
            views[t.id] = view
            closers[t.id] = onClose
            if t.group?.id != group?.id {
                // (another assignment's rubric in the one rubric tab: moved to that assignment's tabs)
                t.group = group
                withAnimation(Self.motion) {
                    tabs.remove(at: i)
                    tabs.insert(t, at: place(for: t))
                }
            } else {
                tabs[i] = t
            }
            bring(t.id, behind: behind)
            return
        }
        var t = Tab(kind: .view(key))
        t.title = title
        t.group = group
        views[t.id] = view
        if let onClose { closers[t.id] = onClose }
        // (1.4.5) its assignment's tab opened too, behind it, if it is not open: the piece nests under it
        if let g = group, head(of: g.id) == nil, let route = g.route {
            var h = Self.screenTab(route, title: g.title)
            h.from = selected
            withAnimation(Self.motion) { tabs.insert(h, at: place(for: h)) }
        }
        insert(t, behind: behind)
    }

    /// (1.4.3) Every tab of a group closed (its label's ×), each asked as its × would.
    func closeGroup(_ id: String) {
        for t in tabs where t.group?.id == id { close(t.id) }
    }

    /// (1.4.3) A group's label pressed: Simpl's screens in front, on the assignment.
    func showGroup(_ g: Group) {
        if let head = tabs.first(where: { $0.group?.id == g.id && isHead($0) }) {
            select(head.id)
        } else if let route = g.route {
            open(route: route, title: g.title)
        }
    }

    /// (1.4.2) What the tab under `key` shows, given afresh (nothing, when it is not open).
    func update(_ key: String, view: AnyView) {
        if let t = tabs.first(where: { $0.kind == .view(key) }) { views[t.id] = view }
    }

    func isOpen(_ key: String) -> Bool { has(.view(key)) }

    /// (1.4.2) The tab under `key` closed by what put it up (its popup let go): whoever put it up told.
    func closeView(_ key: String) {
        if let t = tabs.first(where: { $0.kind == .view(key) }) { close(t.id, force: true) }
    }

    /// (1.4.2) The tab under `key` brought to the front.
    func raise(_ key: String) {
        if let t = tabs.first(where: { $0.kind == .view(key) }) { select(t.id) }
    }

    /// The tab of a kind there is one of at a time (Simpl's own tool), brought to the front (made if there is none).
    func show(_ kind: Kind) {
        // (1.4.9: Simpl's own tool ⌘-clicked opens behind)
        let behind = Self.takeBehind() && kind == .tool
        if let t = tabs.first(where: { $0.kind == kind }) {
            bring(t.id, behind: behind)
            return
        }
        insert(Tab(kind: kind), behind: behind)
    }

    /// The tab of that kind taken away — what it showed is gone already (Simpl's own tool let go).
    func remove(_ kind: Kind) {
        if let t = tabs.first(where: { $0.kind == kind }) { drop(t.id) }
    }

    func has(_ kind: Kind) -> Bool { tabs.contains { $0.kind == kind } }

    /// A tab closed — its ×, ⌘W, its context menu — after asking what it shows, if that asks (`force`: by what it shows
    /// itself, not asked again); what it showed let go.
    func close(_ id: UUID, force: Bool = false) {
        guard let t = tabs.first(where: { $0.id == id }) else { return }
        if !force {
            if held.contains(id) { NSSound.beep(); return }
            if let ask = asks[id] {
                select(id) // (what it asks shows in it)
                if !ask() { return }
            }
        }
        let closer = closers[id]
        drop(id)
        if !isHead(t) { remember(t) } // (1.4.8: for Reopen Last Closed Tab — an assignment's after its pieces, below)
        switch t.kind {
        case .page: t.browser?.webView?.stopLoading()
        case .quiz: if !has(.quiz) { engine?.quiz = nil } // (1.4.19: each its own tab; the last closed lets it go)
        case .alta: if !has(.alta) { engine?.alta = nil } // (1.4.6: each its own tab; the last closed lets it go)
        case .look: if !has(.look) { engine?.lookTool = nil }
        case .tool: ToolsCenter.shared.tabClosed(from: engine)
        case .file: t.file?.closed() // (1.4.9: one still coming stops)
        case .screen: break
        case .view: closer?()
        }
        // (1.4.3) an assignment's tab closed: its Feedback and Rubric with it
        if isHead(t), let g = t.group?.id {
            for c in tabs where c.group?.id == g { close(c.id) }
        }
        if isHead(t) { remember(t) } // (opened again first, its pieces then nest under it)
    }

    /// ⌘W: the tab in front closed — (1.4.9) Simpl's own screens in front, the tab last in front (each ⌘W another, as
    /// Safari's), never the window while it has tabs.
    func closeCurrent() {
        if let selected {
            close(selected)
            return
        }
        let last = recent.last(where: { id in tabs.contains { $0.id == id } }) ?? topLevel.last?.id
        if let last { close(last) }
    }

    /// Every tab but this one closed (each asked, as its × would) — (1.4.5) those of its group kept with it.
    func closeOthers(than id: UUID) {
        guard let keep = tabs.first(where: { $0.id == id }).map({ top(of: $0).id }) else { return }
        for t in tabs where top(of: t).id != keep && t.id != keep { close(t.id) }
    }

    /// The next tab (`by` 1) or the one before (-1) of the bar, Simpl's own screens counted first, round from the last
    /// to them — (1.4.5) an assignment's showing its piece last in front.
    func step(_ by: Int) {
        let bar = topLevel
        guard !bar.isEmpty else { return }
        let order: [UUID?] = [nil] + bar.map { Optional($0.id) }
        let at = order.firstIndex(of: selectedTop) ?? 0
        let next = order[(at + by + order.count) % order.count]
        select(next.flatMap { id in bar.first { $0.id == id } }.map(front(of:)))
    }

    /// A page's tab taken out to a window of its own (Move Tab to New Window): its launch, to open there.
    func detach(_ id: UUID) -> ToolLaunch? {
        guard let t = tabs.first(where: { $0.id == id }), t.kind == .page, let launch = t.launch else { return nil }
        drop(id)
        return launch
    }

    func hold(_ id: UUID, _ on: Bool) {
        if on { held.insert(id) } else { held.remove(id) }
    }

    func setAsk(_ id: UUID, _ ask: (() -> Bool)?) {
        asks[id] = ask
    }

    /// (1.4.19) A quiz's tab is in an attempt (or no longer).
    func setBusy(_ id: UUID, _ on: Bool) {
        if on { busy.insert(id) } else { busy.remove(id) }
    }

    /// (Safari's way: a new tab next to the one it came from, in front.) (1.4.5) What opens from an assignment's tab or
    /// one of its pieces — a tool, a page, a quiz, a file — nests under it too; closed, the tab it came from comes back.
    /// (1.4.9) `behind` (⌘-clicked): the tab opens behind the one in front, which stays — one after another, each after
    /// the last opened behind from the same tab, as Safari's.
    private func insert(_ tab: Tab, behind: Bool = false) {
        var t = tab
        t.from = selected
        if t.group == nil, t.kind.nests, let g = current?.group, head(of: g.id) != nil { t.group = g }
        var at = place(for: t)
        if behind, t.group == nil, let b = lastBehind, b.from == selected,
           let i = tabs.firstIndex(where: { $0.id == b.id }), i + 1 > at, tabs[i].group == nil {
            at = i + 1
        }
        withAnimation(Self.motion) {
            tabs.insert(t, at: at)
            if !behind { setFront(t.id) }
        }
        lastBehind = behind ? (from: selected, id: t.id) : nil
        if !behind { lastOpened = Date() }
        if OpenClock.verbose { NSLog("[Simpl] tabs: %@ opened%@, %d open", Self.name(t.kind), behind ? " behind" : "", tabs.count) }
    }

    /// Where a new tab goes: (1.4.3) one of a group after the group's last; any other after the tab in front — past the
    /// end of a group it is inside, never splitting one.
    private func place(for t: Tab) -> Int {
        if let g = t.group?.id, isHead(t), let first = tabs.firstIndex(where: { $0.group?.id == g }) { return first }
        if let g = t.group?.id, let last = tabs.lastIndex(where: { $0.group?.id == g }) { return last + 1 }
        var at = selected.flatMap { id in tabs.firstIndex { $0.id == id } }.map { $0 + 1 } ?? tabs.count
        while at > 0, at < tabs.count, let g = tabs[at - 1].group?.id, tabs[at].group?.id == g { at += 1 }
        return at
    }

    /// (1.4.5) The tab in front closed: the one it was opened from comes back to the front — or, that one closed since,
    /// the one it came from in turn; opened from Simpl's own screens, they do.
    private func drop(_ id: UUID) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        let gone = tabs[i]
        withAnimation(Self.motion) {
            tabs.remove(at: i)
            // (those opened from it go back where it came from)
            for j in tabs.indices where tabs[j].from == id { tabs[j].from = gone.from }
            if selected == id {
                if let f = gone.from, tabs.contains(where: { $0.id == f }) {
                    setFront(f)
                } else if gone.from == nil {
                    setFront(nil)
                } else {
                    setFront(i < tabs.count ? tabs[i].id : (i > 0 ? tabs[i - 1].id : nil)) // (Safari's way)
                }
            }
        }
        if let g = gone.group?.id, groupFront[g] == id { groupFront[g] = nil }
        recent.removeAll { $0 == id }
        held.remove(id)
        busy.remove(id)
        waiting.remove(id)
        asks[id] = nil
        views[id] = nil
        closers[id] = nil
        if OpenClock.verbose { NSLog("[Simpl] tabs: one closed, %d open", tabs.count) }
    }

    private static func name(_ k: Kind) -> String {
        switch k {
        case .page: return "a page"
        case .quiz: return "a quiz"
        case .alta: return "Alta"
        case .look: return "Macmillan/ALEKS"
        case .tool: return "a tool"
        case .file: return "a file"
        case .view(let key): return key
        case .screen: return "a screen"
        }
    }
}

// MARK: - The tab bar

/// The bar of tabs under the toolbar: Simpl's own screens first, then each tab, as wide as one another.
struct AppTabBar: View {
    @ObservedObject var tabs: AppTabs
    @EnvironmentObject private var engine: Engine
    @ObservedObject private var tools = ToolsCenter.shared
    @Environment(\.openWindow) private var openWindow
    /// The chip the pointer is over ("app", or a tab's id): no line beside it, as beside the one in front.
    @State private var hovered: String?
    /// (1.4.5) Where each tab of the bar is: the bar of an assignment's pieces hangs under its tab.
    @State private var frames: [String: CGRect] = [:]
    private static let space = "simpl.tabbar"
    /// (1.4.6) The bar of an assignment's pieces is up: for a moment as the assignment comes to the front (or a piece
    /// opens), then while the pointer is over its tab or the bar itself — faded out otherwise.
    @State private var peek = false
    @State private var overNested = false
    @State private var hideSoon: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// (1.4.9) A tab closed by its ×: every tab keeps its width a moment (Safari's way) — the next tab's × comes under
    /// the pointer where the last one was, to close one after another without moving it — until the pointer leaves the
    /// bar or a moment goes by with none closed.
    @State private var held: CGFloat?
    @State private var release: Task<Void, Never>?

    var body: some View {
        let ids = Self.items(tabs)
        let front = tabs.selectedTop?.uuidString ?? "app"
        let nested = tabs.nestedFront
        let nestedKey = nested.map { "\($0.head.id)|\($0.pieces.count)|\(tabs.selected?.uuidString ?? "")" }
        Group {
            EqualRow(spacing: 2, held: held) {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    chip(id)
                        .layoutValue(key: TabFixedWidth.self, value: id.hasPrefix(Self.groupPrefix))
                        .background {
                            GeometryReader { g in
                                Color.clear.preference(key: TabFrames.self, value: [id: g.frame(in: .named(Self.space))])
                            }
                        }
                        .overlay(alignment: .leading) {
                            // (a hairline between two tabs neither of which is in front or under the pointer — none
                            // beside a group's label)
                            let quiet = hairline(at: i, in: ids, front: front)
                            Rectangle()
                                .fill(Color.primary.opacity(0.16))
                                .frame(width: 1, height: 14)
                                .offset(x: -1.5)
                                .opacity(quiet ? 1 : 0)
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .padding(3)
            .glassCard(radius: 12)
            .onHover { on in if !on { letGo(after: 0) } } // (1.4.9: the pointer off the bar, the tabs fill it again)
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 4)
        }
        // (1.4.5) the assignment in front's pieces — its Feedback, Rubric, a tool or page opened from it — in a bar of
        // their own under its tab: (1.4.6) floating over the page, the bar of tabs never taller for it, and faded out
        // but while the pointer is over the assignment's tab or over it
        .overlay {
            if let nested {
                // (1.4.7: below the bar of tabs, its top at the bar's foot — moved down by the bar's own height)
                GeometryReader { g in
                    HangUnder(x: frames[nested.head.id.uuidString]?.midX ?? 0) {
                        NestedBar(tabs: tabs, head: nested.head, pieces: nested.pieces, menu: { menu($0) })
                            .onHover { on in
                                overNested = on
                                peekChanged()
                            }
                    }
                    .offset(y: g.size.height + (peek || reduceMotion ? 0 : -4))
                    .opacity(peek ? 1 : 0)
                    .allowsHitTesting(peek)
                    .accessibilityHidden(!peek)
                    .animation(.easeOut(duration: peek ? 0.16 : 0.3), value: peek)
                }
            }
        }
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(TabFrames.self) { frames = $0 }
        .onChange(of: hovered) { _, _ in peekChanged() }
        .onChange(of: nestedKey) { _, key in if key != nil { flash() } else { hide(after: 0) } }
        .onAppear { if nestedKey != nil { flash() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    /// (1.4.9) A tab closed from the bar (its ×, a group label's): the tabs held at their width first.
    private func closeHeld(_ close: () -> Void) {
        if held == nil, let w = frames.first(where: { !$0.key.hasPrefix(Self.groupPrefix) })?.value.width, w > 0 { held = w }
        close()
        letGo(after: 1.4)
    }

    /// The tabs let go of their held width: at once (the pointer off the bar), or after `seconds` with none closed.
    private func letGo(after seconds: Double) {
        release?.cancel()
        guard held != nil else { return }
        release = Task { @MainActor in
            if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { held = nil }
        }
    }

    /// (1.4.6) The pointer onto the assignment's tab or the bar under it: up, and kept up; off both, faded out soon after
    /// (time enough to go from the tab down to the bar).
    private func peekChanged() {
        let head = tabs.nestedFront?.head.id.uuidString
        if overNested || (head != nil && hovered == head) {
            hideSoon?.cancel()
            hideSoon = nil
            if !peek { peek = true }
        } else if peek {
            hide(after: 0.45)
        }
    }

    /// (1.4.6) Up for a moment — the assignment come to the front, a piece opened or chosen — then faded out, unless
    /// the pointer is on it.
    private func flash() {
        peek = true
        hide(after: 1.6)
    }

    private func hide(after seconds: Double) {
        hideSoon?.cancel()
        hideSoon = Task { @MainActor in
            if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            let head = tabs.nestedFront?.head.id.uuidString
            if overNested || (head != nil && hovered == head) { return }
            peek = false
        }
    }

    /// Whether a hairline goes before the piece at `i`: between two tabs neither of which is in front or under the
    /// pointer — (1.4.3) none beside a group's label, nor between two tabs of one group.
    private func hairline(at i: Int, in ids: [String], front: String) -> Bool {
        guard i > 0 else { return false }
        let a = ids[i - 1], b = ids[i]
        if [a, b].contains(front) || [a, b].contains(hovered ?? "") { return false }
        if a.hasPrefix(Self.groupPrefix) || b.hasPrefix(Self.groupPrefix) { return false }
        let ga = tabs.tabs.first(where: { $0.id.uuidString == a })?.group?.id
        let gb = tabs.tabs.first(where: { $0.id.uuidString == b })?.group?.id
        return gb == nil || ga != gb
    }

    /// (1.4.3) The bar's pieces: Simpl's own screens, then each tab — (1.4.5) those nested under their assignment's
    /// tab left out (they hang under it); a group's label before the first of a group whose assignment is not open.
    static let groupPrefix = "group:"

    static func items(_ tabs: AppTabs) -> [String] {
        var out = ["app"]
        var last: String?
        for t in tabs.topLevel {
            if let g = t.group?.id, g != last, !(t.kind.isScreen) { out.append(groupPrefix + g) }
            last = t.group?.id
            out.append(t.id.uuidString)
        }
        return out
    }

    @ViewBuilder
    private func chip(_ id: String) -> some View {
        if id.hasPrefix(Self.groupPrefix) {
            let gid = String(id.dropFirst(Self.groupPrefix.count))
            if let g = tabs.tabs.first(where: { $0.group?.id == gid })?.group {
                GroupLabel(title: g.title, show: { tabs.showGroup(g) }, close: { closeHeld { tabs.closeGroup(gid) } })
                    .contextMenu {
                        Button("Show Assignment") { tabs.showGroup(g) }
                        Button("Close Tabs") { tabs.closeGroup(gid) }
                    }
            }
        } else if id == "app" {
            TabChip(title: AppTabBar.title(of: engine.nav.current.place, engine: engine), icon: .app,
                    selected: tabs.selected == nil, closable: false, hovered: $hovered, key: id,
                    select: { tabs.showApp() }, close: {})
        } else if let t = tabs.tabs.first(where: { $0.id.uuidString == id }) {
            let inFront = tabs.selectedTop == t.id
            let close: () -> Void = { closeHeld { tabs.close(t.id) } }
            Group {
                if let b = t.browser {
                    PageChip(tab: t, browser: b, selected: inFront, hovered: $hovered, tabs: tabs, close: close)
                } else if let f = t.file {
                    FileChip(tab: t, file: f, selected: inFront, hovered: $hovered, tabs: tabs, close: close)
                } else {
                    // (1.4.5) an assignment's: how many pieces hang under it, and a press shows the one last in front
                    let count = t.group.map { tabs.pieces(of: $0.id).count } ?? 0
                    TabChip(title: title(of: t), icon: icon(of: t), selected: inFront, closable: true,
                            hovered: $hovered, key: id, select: { tabs.select(tabs.front(of: t)) }, close: close,
                            member: t.group != nil && !t.kind.isScreen, nested: tabs.isHead(t) ? count : 0)
                }
            }
            .contextMenu { menu(t) }
        }
    }

    @ViewBuilder
    private func menu(_ t: AppTabs.Tab) -> some View {
        if let b = t.browser {
            Button("Reload Page") { b.reload() }
            if let u = b.current {
                Button("Copy Link") { copyToPasteboard(u.absoluteString) }
                Button("Open in Browser") { NSWorkspace.shared.open(u) }
            }
            Button("Move Tab to New Window") {
                if let launch = tabs.detach(t.id) { openWindow(id: "tool", value: launch) }
            }
            Divider()
        }
        if let f = t.file, f.file != nil {
            Button(FileKind.openTitle(for: f.name)) { FileTabActions.openInApp(f) }
            if let saved = f.saved {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
            } else {
                Button("Download") { FileTabActions.download(f) }
            }
            Divider()
        }
        Button("Close Tab") { tabs.close(t.id) }
        Button("Close Other Tabs") { tabs.closeOthers(than: t.id) }
            .disabled(tabs.tabs.count < 2)
    }

    private func title(of t: AppTabs.Tab) -> String { Self.kindTitle(t, engine: engine) }

    /// A tab's title by what it shows (a page's own title aside: PageChip).
    static func kindTitle(_ t: AppTabs.Tab, engine: Engine) -> String {
        let tools = ToolsCenter.shared
        switch t.kind {
        case .page: return t.launch?.title ?? "Page"
        case .quiz: return t.quiz?.title ?? "Quiz"
        case .alta: return t.alta?.title ?? "Knewton Alta"
        case .look: return t.look?.title ?? PageLook.named(t.look?.look ?? "").fullName
        case .tool: return tools.popup?.name ?? tools.community?.title ?? "Tool"
        case .file: return t.file?.name ?? "File"
        case .view: return t.title ?? "Simpl"
        case .screen(let r): return t.title ?? Self.screenName(r)
        }
    }

    private func icon(of t: AppTabs.Tab) -> TabChip.Icon {
        switch t.kind {
        case .page: return .symbol("globe", .secondary)
        case .quiz: return .symbol("questionmark.square.fill", Theme.accent)
        case .alta: return .symbol("brain.head.profile", .orange)
        case .look:
            let look = PageLook.named(t.look?.look ?? "")
            return .symbol(look.symbol, look.color)
        case .tool:
            if let k = tools.popup { return .symbol(k.symbol, k.color) }
            return .symbol("sparkles", Theme.accent)
        case .file: return .file(t.file?.name ?? "")
        case .view(let key): return Self.symbol(forPopup: key)
        case .screen(let r):
            switch r {
            case .assignment: return .symbol("doc.text.fill", Theme.accent)
            case .topic: return .symbol("bubble.left.and.bubble.right.fill", .green)
            case .page: return .symbol("doc.richtext.fill", .orange)
            default: return .symbol("square.on.square", .secondary)
            }
        }
    }

    /// (1.4.3) A screen's tab's name before the screen has its own.
    static func screenName(_ r: Route) -> String {
        switch r {
        case .assignment: return "Assignment"
        case .topic: return "Discussion"
        case .page: return "Page"
        default: return "Simpl"
        }
    }

    /// (1.4.2) A popup's tab's icon, by its key.
    static func symbol(forPopup key: String) -> TabChip.Icon {
        let kind = String(key.split(separator: ":", maxSplits: 1).first ?? Substring(key))
        switch kind {
        case "feedback": return .symbol("text.bubble.fill", Theme.accent)
        case "rubric": return .symbol("list.bullet.rectangle.fill", .purple)
        case "whatsnew": return .symbol("sparkles", Theme.accent)
        case "more": return .symbol("clock.arrow.circlepath", .secondary)
        default: return .symbol("square.on.square", .secondary)
        }
    }

    /// Simpl's own screens, by the name of the one showing (a course's, a group's own name).
    static func title(of place: Place, engine: Engine) -> String {
        switch place {
        case .dashboard: return "Dashboard"
        case .courses: return "All Courses"
        case .calendar: return "To Do & Calendar"
        case .grades: return "Grades"
        case .notifications: return "Notifications"
        case .inbox: return "Inbox"
        case .tools: return "Tools"
        case .externalTools: return "External Tools"
        case .groups: return "Groups"
        case .search: return "Search"
        case .home(let ctx), .section(let ctx, _):
            let parts = ctx.split(separator: "/").map(String.init)
            guard parts.count == 2 else { return "Simpl" }
            if parts[0] == "groups" { return engine.groups.first { $0.id == parts[1] }?.name ?? "Group" }
            let c = engine.courses.first { $0.id == parts[1] }
            return c?.nickname ?? c?.name ?? c?.code ?? "Course"
        }
    }
}

/// A page's tab: its title and its site's icon as the page has them, a spinner while it loads — (1.4.9) and how far it
/// has loaded along its foot.
private struct PageChip: View {
    let tab: AppTabs.Tab
    @ObservedObject var browser: ToolBrowser
    let selected: Bool
    @Binding var hovered: String?
    let tabs: AppTabs
    let close: () -> Void

    var body: some View {
        let title = !browser.title.isEmpty ? browser.title : !browser.name.isEmpty ? browser.name : (tab.launch?.title ?? "Page")
        TabChip(title: title, icon: browser.loading && browser.title.isEmpty ? .loading : .site(browser.current), selected: selected,
                closable: true, hovered: $hovered, key: tab.id.uuidString,
                select: { tabs.select(tab.id) }, close: close,
                loading: browser.loading, progress: browser.progress > 0 ? browser.progress : nil)
    }
}

/// (1.4.9) A file's tab: open from the click, how far the file has come along its foot until it is in; a warning in
/// place of its icon when it could not be fetched.
private struct FileChip: View {
    let tab: AppTabs.Tab
    @ObservedObject var file: AppTabs.TabFile
    let selected: Bool
    @Binding var hovered: String?
    let tabs: AppTabs
    let close: () -> Void

    var body: some View {
        TabChip(title: file.name, icon: file.failure != nil ? .symbol("exclamationmark.triangle.fill", .orange) : .file(file.name),
                selected: selected, closable: true, hovered: $hovered, key: tab.id.uuidString,
                select: { tabs.select(tab.id) }, close: close,
                member: tab.group != nil, loading: file.coming, progress: file.progress)
    }
}

/// One tab in the bar, as Safari draws one: its icon and title in its middle, raised on a light fill while in front, a
/// faint fill under the pointer, and its × at its left while the pointer is over it.
struct TabChip: View {
    enum Icon {
        case app
        case symbol(String, Color)
        case site(URL?)
        case loading
        /// (1.4.2) A file's own icon, as Finder draws it, by its name.
        case file(String)
    }

    let title: String
    let icon: Icon
    let selected: Bool
    let closable: Bool
    @Binding var hovered: String?
    let key: String
    let select: () -> Void
    let close: () -> Void
    /// (1.4.3) One of a group's (an assignment's Feedback or Rubric): a faint tint of the accent, as its label has.
    var member = false
    /// (1.4.5) How many pieces hang under it (an assignment's tab): shown beside its title.
    var nested = 0
    /// (1.4.9) What it shows still coming (a file on its way, a page loading): a line along its foot, filling as it
    /// comes (`progress`, 0…1), or running while how far is not known.
    var loading = false
    var progress: Double? = nil
    @State private var over = false
    @State private var overClose = false
    @Environment(\.colorScheme) private var scheme

    private static let radius: CGFloat = 9

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        ZStack {
            HStack(spacing: 6) {
                iconView
                    .frame(width: 16, height: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if nested > 0 {
                    // (1.4.5: its pieces, hanging under it while it is in front)
                    HStack(spacing: 2) {
                        Image(systemName: "square.stack.fill").font(.system(size: 8, weight: .semibold))
                        Text("\(nested)").font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .frame(height: 16)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                    .fixedSize()
                    .help(nested == 1 ? "1 more tab under it" : "\(nested) more tabs under it")
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .padding(.horizontal, 28) // (room for the × at either side: the title never under it)
            .frame(maxWidth: .infinity)
            if closable && over {
                HStack {
                    closeButton
                    Spacer(minLength: 0)
                }
                .padding(.leading, 5)
                .transition(.opacity)
            }
        }
        .frame(height: 28)
        .background {
            if selected {
                shape.fill(scheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.92))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.1), radius: 1.5, y: 0.5)
            } else if over {
                shape.fill(Color.primary.opacity(0.06))
            } else if member {
                shape.fill(Color.accentColor.opacity(0.08))
            }
        }
        .overlay(alignment: .bottom) {
            if loading {
                TabProgress(fraction: progress)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 2)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: loading)
        .contentShape(shape)
        // (1.4.9) a press where its × is closes it, drawn yet or not: a tab that has just come under the pointer (the one
        // there closed) closes as the last did, without the pointer moving
        .onTapGesture(coordinateSpace: .local) { at in
            if closable && at.x < 26 { close() } else { select() }
        }
        .onHover { on in
            withAnimation(.easeOut(duration: 0.12)) { over = on }
            if on { hovered = key } else if hovered == key { hovered = nil }
        }
        .help(title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(loading ? (progress.map { "Loading, \(Int($0 * 100)) percent" } ?? "Loading") : "")
        .accessibilityAddTraits(selected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
        .accessibilityAction { select() }
        .accessibilityAction(named: "Close Tab") { if closable { close() } }
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.primary.opacity(overClose ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { overClose = $0 }
        .help("Close Tab")
        .accessibilityLabel("Close Tab")
    }

    private var iconView: some View { TabIconView(icon: icon) }
}

/// (1.4.5) A tab's icon, as its chip and the bar under an assignment's tab draw it.
struct TabIconView: View {
    let icon: TabChip.Icon

    var body: some View {
        switch icon {
        case .app:
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
        case .symbol(let name, let color):
            Image(systemName: name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
        case .loading:
            ProgressView().controlSize(.mini)
        case .site(let url):
            SiteIcon(url: url)
        case .file(let name):
            FileIcon(name: name, size: 16)
        }
    }
}

/// (1.4.9) How far a tab's file or page has come: a thin line along the tab's foot, filling as it comes — or, while how
/// far is not known, a short stretch of it running across (still, with Reduce Motion on).
private struct TabProgress: View {
    let fraction: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                if let f = fraction {
                    Capsule().fill(Color.accentColor)
                        .frame(width: max(g.size.width * CGFloat(min(max(f, 0), 1)), 4))
                        .animation(.easeOut(duration: 0.25), value: f)
                } else if reduceMotion {
                    Capsule().fill(Color.accentColor.opacity(0.45))
                } else {
                    TimelineView(.animation) { tl in
                        let w = g.size.width * 0.3
                        let phase = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                        Capsule().fill(Color.accentColor)
                            .frame(width: w)
                            .offset(x: -w + (g.size.width + w) * CGFloat(phase))
                    }
                    .clipShape(Capsule())
                }
            }
        }
        .frame(height: 2.5)
        .accessibilityHidden(true)
    }
}

/// A site's own icon (its /favicon.ico), the globe until it comes or when it has none.
private struct SiteIcon: View {
    let url: URL?

    var body: some View {
        if let icon = SiteIcon.address(url) {
            AsyncImage(url: icon) { phase in
                if let image = phase.image {
                    image.resizable().interpolation(.high).clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                } else {
                    globe
                }
            }
            .id(icon)
        } else {
            globe
        }
    }

    private var globe: some View {
        Image(systemName: "globe")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
    }

    static func address(_ url: URL?) -> URL? {
        guard let url, let host = url.host, let scheme = url.scheme, ["http", "https"].contains(scheme.lowercased()) else { return nil }
        return URL(string: "\(scheme)://\(host)\(url.port.map { ":\($0)" } ?? "")/favicon.ico")
    }
}

/// (1.4.3) A piece of the bar as wide as it asks (a group's label), not a share of the room.
private struct TabFixedWidth: LayoutValueKey {
    static let defaultValue = false
}

/// (1.4.5) Where each tab of the bar is, by its id, in the bar's own space.
private struct TabFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// (1.4.5) Its one piece as wide as it asks, its middle under `x` — kept inside the bar's edges.
private struct HangUnder: Layout {
    var x: CGFloat
    private let inset: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: proposal.width ?? s.width, height: s.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let v = subviews.first else { return }
        let s = v.sizeThatFits(.unspecified)
        let w = min(s.width, max(bounds.width - inset * 2, 0))
        let left = min(max(bounds.minX + x - w / 2, bounds.minX + inset), bounds.maxX - inset - w)
        v.place(at: CGPoint(x: left, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: s.height))
    }
}

/// (1.4.5) The pieces of the assignment in front, under its tab: its own screen first, then its Feedback, Rubric and
/// whatever was opened from it — each a press away, the one in front raised, each but the first with its ×. Shown only
/// while the assignment's tab is in front; the piece last in front is what the tab shows when it comes back.
private struct NestedBar<M: View>: View {
    @ObservedObject var tabs: AppTabs
    let head: AppTabs.Tab
    let pieces: [AppTabs.Tab]
    let menu: (AppTabs.Tab) -> M
    @EnvironmentObject private var engine: Engine

    var body: some View {
        HStack(spacing: 2) {
            NestedChip(title: AppTabBar.screenName(routeOf(head)), icon: icon(head), selected: tabs.selected == head.id,
                       closable: false, select: { tabs.select(head.id) }, close: {})
                .help(AppTabBar.kindTitle(head, engine: engine))
            ForEach(pieces) { p in
                Group {
                    if let b = p.browser {
                        NestedPageChip(browser: b, fallback: p.launch?.title ?? "Page", selected: tabs.selected == p.id,
                                       select: { tabs.select(p.id) }, close: { tabs.close(p.id) })
                    } else if let f = p.file {
                        NestedFileChip(file: f, selected: tabs.selected == p.id,
                                       select: { tabs.select(p.id) }, close: { tabs.close(p.id) })
                    } else {
                        NestedChip(title: AppTabBar.kindTitle(p, engine: engine), icon: icon(p), selected: tabs.selected == p.id,
                                   closable: true, select: { tabs.select(p.id) }, close: { tabs.close(p.id) })
                    }
                }
                .contextMenu { menu(p) }
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .padding(3)
        .glassCard(radius: 11)
        .animation(.easeOut(duration: 0.18), value: pieces.map(\.id))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(AppTabBar.kindTitle(head, engine: engine))’s tabs")
    }

    private func routeOf(_ t: AppTabs.Tab) -> Route {
        if case .screen(let r) = t.kind { return r }
        return .groups
    }

    private func icon(_ t: AppTabs.Tab) -> TabChip.Icon {
        switch t.kind {
        case .screen: return .symbol("doc.text.fill", Theme.accent)
        case .page: return .symbol("globe", .secondary)
        case .quiz: return .symbol("questionmark.square.fill", Theme.accent)
        case .alta: return .symbol("brain.head.profile", .orange)
        case .look:
            let look = PageLook.named(t.look?.look ?? "")
            return .symbol(look.symbol, look.color)
        case .tool: return .symbol("sparkles", Theme.accent)
        case .file: return .file(t.file?.name ?? "")
        case .view(let key): return AppTabBar.symbol(forPopup: key)
        }
    }
}

/// (1.4.5) A page's piece: its title as the page has it.
private struct NestedPageChip: View {
    @ObservedObject var browser: ToolBrowser
    let fallback: String
    let selected: Bool
    let select: () -> Void
    let close: () -> Void

    var body: some View {
        let title = !browser.title.isEmpty ? browser.title : !browser.name.isEmpty ? browser.name : fallback
        NestedChip(title: title, icon: browser.loading && browser.title.isEmpty ? .loading : .site(browser.current),
                   selected: selected, closable: true, select: select, close: close)
    }
}

/// (1.4.9) A file's piece: a spinner while it comes.
private struct NestedFileChip: View {
    @ObservedObject var file: AppTabs.TabFile
    let selected: Bool
    let select: () -> Void
    let close: () -> Void

    var body: some View {
        NestedChip(title: file.name, icon: file.coming ? .loading : file.failure != nil ? .symbol("exclamationmark.triangle.fill", .orange) : .file(file.name),
                   selected: selected, closable: true, select: select, close: close)
    }
}

/// (1.4.5) One piece in the bar under an assignment's tab: as wide as its name asks (to a point), raised while in front,
/// its × at its left while the pointer is over it.
private struct NestedChip: View {
    let title: String
    let icon: TabChip.Icon
    let selected: Bool
    let closable: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var over = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        HStack(spacing: 5) {
            ZStack {
                if closable && over {
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Close Tab")
                    .accessibilityLabel("Close \(title)")
                    .transition(.opacity)
                } else {
                    TabIconView(icon: icon)
                        .transition(.opacity)
                }
            }
            .frame(width: 16, height: 16)
            Text(title)
                .font(.system(size: 12, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 180, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .frame(height: 24)
        .background {
            if selected {
                shape.fill(scheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.92))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.1), radius: 1.5, y: 0.5)
            } else if over {
                shape.fill(Color.primary.opacity(0.06))
            }
        }
        .contentShape(shape)
        .onTapGesture { select() }
        .onHover { on in withAnimation(.easeOut(duration: 0.12)) { over = on } }
        .help(title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
        .accessibilityAction { select() }
        .accessibilityAction(named: "Close Tab") { if closable { close() } }
    }
}

/// Its pieces side by side, each the same width — the room shared out evenly, as Safari's tabs are; (1.4.3) a group's
/// label as wide as its name asks (160 points at most), first. (1.4.9) `held`: none wider than that (tabs being closed
/// keep their width, the room left over empty for the moment).
private struct EqualRow: Layout {
    var spacing: CGFloat = 2
    var held: CGFloat? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? CGFloat(subviews.count) * 180, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let fixed = subviews.map { $0[TabFixedWidth.self] ? min($0.sizeThatFits(.unspecified).width, 160) : nil }
        let taken = fixed.compactMap { $0 }.reduce(0, +)
        let shared = CGFloat(fixed.filter { $0 == nil }.count)
        let room = bounds.width - spacing * CGFloat(subviews.count - 1) - taken
        let width = min(shared > 0 ? max(room / shared, 0) : 0, held ?? .greatestFiniteMagnitude)
        var x = bounds.minX
        for (i, v) in subviews.enumerated() {
            let w = fixed[i] ?? width
            v.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + spacing
        }
    }
}

/// (1.4.3) A group's label in the bar: the assignment's name on a faint tint of the accent, before its Feedback and
/// Rubric tabs. A press shows the assignment; its × (at its left, while the pointer is over it) closes its tabs.
private struct GroupLabel: View {
    let title: String
    let show: () -> Void
    let close: () -> Void
    @State private var over = false

    var body: some View {
        HStack(spacing: 4) {
            if over {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .frame(width: 14, height: 14)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Close Tabs")
                .accessibilityLabel("Close \(title)’s Tabs")
                .transition(.opacity)
            } else {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 14, height: 14)
            }
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Capsule().fill(Color.accentColor.opacity(over ? 0.2 : 0.13)))
        .frame(height: 28)
        .contentShape(Rectangle())
        .onTapGesture { show() }
        .onHover { on in withAnimation(.easeOut(duration: 0.12)) { over = on } }
        .help("Show \(title)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), tab group")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { show() }
        .accessibilityAction(named: "Close Tabs") { close() }
    }
}

// MARK: - What the tabs show

/// Every tab's page, the one in front shown: the others kept as they are, out of sight, until they come to the front.
struct AppTabPages: View {
    @ObservedObject var tabs: AppTabs
    @EnvironmentObject private var engine: Engine

    var body: some View {
        ZStack {
            ForEach(tabs.tabs) { t in
                let front = tabs.selected == t.id
                // (1.4.13: a tab put back that has not been in front yet shows nothing, its tool not opened)
                SwiftUI.Group { if !tabs.waiting.contains(t.id) { page(t, front: front) } }
                    .environment(\.popup, PopupHandle(tabs: tabs, tab: t.id))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(front ? 1 : 0)
                    .allowsHitTesting(front)
                    .accessibilityHidden(!front)
                    .zIndex(front ? 1 : 0)
            }
        }
    }

    @ViewBuilder
    private func page(_ t: AppTabs.Tab, front: Bool) -> some View {
        switch t.kind {
        case .page:
            if let b = t.browser { SitePage(launch: t.launch, browser: b, inTab: true) }
        case .quiz:
            if let q = t.quiz { // (1.4.19: each tab its own quiz)
                QuizScreen(launch: q)
                    .id(q.id)
                    .modifier(UpdateHold(quiz: true)) // (1.2.19: no update while a quiz is open — 1.3.207: not even a forced one)
            }
        case .alta:
            if let a = t.alta { // (1.4.6: each tab its own assignment)
                SizedPage { AltaQuizScreen(launch: a, engine: engine) }
                    .id(a.id)
                    .modifier(UpdateHold(quiz: true)) // (as a quiz: it can be a timed test)
            }
        case .look:
            if let l = t.look { // (1.4.6: each tab its own assignment)
                SizedPage { LookQuizScreen(launch: l) }
                    .id(l.id)
                    .modifier(UpdateHold(quiz: true))
            }
        case .tool:
            SizedPage { ToolTabPage() }
        case .file:
            if let f = t.file { FileTabPage(file: f, front: front) }
        case .screen(let route):
            RouteScreen(route: route)
                .background(PageGround())
                .environment(\.popup, PopupHandle()) // (a screen, not a popup in a tab)
                .environment(\.screenTab, ScreenTab(id: t.id, tabs: tabs))
                .environment(\.liveOnShow, front) // (checked live only while it is in front)
        case .view:
            if let v = tabs.views[t.id] {
                SizedPage { v }
                    .background(PageGround())
            }
        }
    }
}

/// What lays itself out by its popup's size, given its tab's.
private struct SizedPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { g in
            content
                .environment(\.popupSize, g.size)
                .frame(width: g.size.width, height: g.size.height)
        }
    }
}

/// Simpl's own tool in its tab (ToolsCenter.popUp): the tool, or Simpl Community's browser or a tool added from it.
private struct ToolTabPage: View {
    @ObservedObject private var tools = ToolsCenter.shared

    var body: some View {
        if tools.community != nil {
            CommunityPopupView()
        } else {
            ToolPopup()
        }
    }
}

/// (1.4.2) A file's tab: the file itself (QuickLookView: a PDF's pages to scroll, a picture, a film, a document's pages)
/// under a bar with its name, and Share, Open in its app and Download — the preview window's, now in the tab. Download
/// (⌘S, while its tab is in front) puts a copy in Downloads and then offers Show in Finder.
private struct FileTabPage: View {
    @ObservedObject var file: AppTabs.TabFile
    let front: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                FileIcon(name: file.name, size: 22)
                Text(file.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.name)
                Spacer(minLength: 12)
                if let url = file.file {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .help("Share")
                    .accessibilityLabel("Share \(file.name)")
                    Button(FileKind.openTitle(for: file.name)) { FileTabActions.openInApp(file) }
                        .help("A copy in Downloads, opened in its app")
                    if let saved = file.saved {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([saved])
                        } label: {
                            Label {
                                Text("Show in Finder")
                            } icon: {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                            .font(.system(size: 13, weight: .semibold))
                        }
                        .glassButton()
                        .help("Downloaded: show it in Finder")
                    } else {
                        Button { FileTabActions.download(file) } label: {
                            Label("Download", systemImage: "arrow.down.circle")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .glassButton(prominent: true, tint: .blue)
                        .modifier(FrontShortcut(on: front))
                        .help("Save it to your Downloads folder (⌘S)")
                    }
                }
            }
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 46)
            Divider()
            if let url = file.file {
                QuickLookView(file: url)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            } else if let why = file.failure {
                // (1.4.9) it could not be fetched: why, and Try Again — in its tab, not a toast
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.orange)
                    Text("\(file.name) couldn’t be opened")
                        .font(.system(size: 15, weight: .semibold))
                        .multilineTextAlignment(.center)
                    Text(why)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                    if file.retry != nil {
                        Button("Try Again") { file.retry?() }
                            .glassButton(prominent: true, tint: .blue)
                            .padding(.top, 4)
                    }
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // (1.4.9) on its way: its tab open from the click, the file coming into it
                VStack(spacing: 14) {
                    FileIcon(name: file.name, size: 64)
                    Text(file.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    Group {
                        if let p = file.progress {
                            ProgressView(value: p)
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                    }
                    .frame(width: 220)
                    Text("Opening…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.easeOut(duration: 0.2), value: file.file)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// ⌘S on Download only while its tab is in front (another file's tab, out of sight, never takes it).
    private struct FrontShortcut: ViewModifier {
        let on: Bool

        @ViewBuilder
        func body(content: Content) -> some View {
            if on { content.keyboardShortcut("s", modifiers: .command) } else { content }
        }
    }
}

/// (1.4.2) A file tab's Download and Open in its app (the preview window's own: FilePreview's copy in Downloads).
@MainActor
enum FileTabActions {
    /// Download: a copy in Downloads, under a name not yet taken.
    static func download(_ f: AppTabs.TabFile) {
        guard let file = f.file, let copy = FilePreview.shared.download(file, name: f.name) else { return }
        withAnimation(Motion.snappy) { f.saved = copy }
        if OpenClock.verbose { NSLog("[files] Tab: %@ downloaded", copy.lastPathComponent) }
    }

    /// Open in its app: the copy in Downloads (made now, if it has none) opened there.
    static func openInApp(_ f: AppTabs.TabFile) {
        if let saved = f.saved {
            NSWorkspace.shared.open(saved)
        } else if let file = f.file, let copy = FilePreview.shared.copyForApp(file, name: f.name) {
            f.saved = copy
            NSWorkspace.shared.open(copy)
        }
    }
}

extension AppTabs.Kind {
    var isScreen: Bool {
        if case .screen = self { return true }
        return false
    }

    /// (1.4.5) Opened from an assignment's tab, it nests under it: a page or tool of the web, a quiz, Alta's, Macmillan's
    /// or ALEKS's assignment, a file, a popup's view — not another screen (a tab of its own), nor Simpl's own tools.
    var nests: Bool {
        switch self {
        case .page, .quiz, .alta, .look, .file, .view: return true
        case .tool, .screen: return false
        }
    }
}

/// (1.4.3) A screen shown in a tab of its own, as the screen sees it (`@Environment(\.screenTab)`): its name told to the
/// tab, and its Previous and Next opening in place of it. Nil in Simpl's own screens.
struct ScreenTab {
    let id: UUID
    weak var tabs: AppTabs?

    @MainActor
    func named(_ title: String) { tabs?.setTitle(id, title) }

    /// What is opened next (Previous, Next) takes this tab's place.
    @MainActor
    func replaceNext() { tabs?.replacing = id }

    /// What was opened was not a screen (a tool, a file): the tab left as it is.
    @MainActor
    func keepTab() { tabs?.replacing = nil }
}

private struct ScreenTabKey: EnvironmentKey {
    static let defaultValue: ScreenTab? = nil
}

extension EnvironmentValues {
    var screenTab: ScreenTab? {
        get { self[ScreenTabKey.self] }
        set { self[ScreenTabKey.self] = newValue }
    }
}

extension View {
    /// (1.4.3) A screen's name and its actions: in Simpl's own screens, the window's title and the toolbar's buttons, as
    /// ever; in a tab of its own, its name told to the tab and its actions in a bar at the tab's top, its course's name
    /// beside them (a screen in a tab out of sight never puts buttons in the toolbar or its name on the window).
    func screenChrome<A: View>(title: String, subtitle: String, @ViewBuilder actions: () -> A) -> some View {
        modifier(ScreenChrome(title: title, subtitle: subtitle, actions: actions()))
    }
}

private struct ScreenChrome<A: View>: ViewModifier {
    let title: String
    let subtitle: String
    let actions: A
    @Environment(\.screenTab) private var tab

    @ViewBuilder
    func body(content: Content) -> some View {
        if let tab {
            content
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack(spacing: 10) {
                        Text(subtitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 12)
                        actions
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(.bar)
                    .overlay(alignment: .bottom) { Divider() }
                }
                .onChange(of: title, initial: true) { _, t in tab.named(t) }
        } else {
            content
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) { actions }
                }
        }
    }
}

// MARK: - The toolbar's part

/// (In a page's tab) the page's own Back and Forward, where the window's are.
struct PageBackForward: View {
    @ObservedObject var browser: ToolBrowser

    var body: some View {
        ControlGroup {
            Button { browser.back() } label: { Label("Back", systemImage: "chevron.left") }
                .disabled(!browser.canGoBack)
                .help("Back")
            Button { browser.forward() } label: { Label("Forward", systemImage: "chevron.right") }
                .disabled(!browser.canGoForward)
                .help("Forward")
        }
        .controlGroupStyle(.navigation)
    }
}

/// The window's title while a tab is in front: the tab's (a page's as it has it, its site under it); Simpl's own again
/// once its screens are. (Put on the window itself, from behind what the window shows: a title given by a view there
/// would have taken the place of the screens' own for good, and a view put there only while a tab is in front would have
/// made every tab's page afresh as it came and went.)
struct TabWindowTitle: ViewModifier {
    @ObservedObject var tabs: AppTabs
    @EnvironmentObject private var engine: Engine

    func body(content: Content) -> some View {
        content.background {
            if let t = tabs.current {
                if let b = t.browser {
                    PageTitle(browser: b, fallback: t.launch?.title ?? "Page")
                } else {
                    WindowTitler(title: AppTabBar.kindTitle(t, engine: engine), subtitle: t.group?.title ?? "")
                }
            } else {
                WindowTitler(title: nil, subtitle: "")
            }
        }
    }

    private struct PageTitle: View {
        @ObservedObject var browser: ToolBrowser
        let fallback: String

        var body: some View {
            WindowTitler(title: !browser.title.isEmpty ? browser.title : !browser.name.isEmpty ? browser.name : fallback,
                         subtitle: browser.current?.host ?? "")
        }
    }
}

/// Sets its window's title and the line under it while `title` is given, and puts back what it had once it is not. The
/// screens behind the tab set the window's title as they update (their navigationTitle): while the tab is in front, the
/// tab's is put back at once, and the screens' newest kept for when it goes.
private struct WindowTitler: NSViewRepresentable {
    let title: String?
    let subtitle: String

    @MainActor
    final class Coordinator {
        private var want: (String, String)?
        private var saved: (String, String)?
        private var watch: NSKeyValueObservation?
        private var putting = false

        func apply(_ next: (String, String)?, to w: NSWindow) {
            if let next {
                if want == nil { saved = (w.title, w.subtitle) }
                want = next
                put(w)
                if watch == nil {
                    watch = w.observe(\.title, options: [.new]) { [weak self] w, _ in
                        MainActor.assumeIsolated { self?.changed(w) }
                    }
                }
            } else if want != nil {
                want = nil
                watch = nil
                if let s = saved {
                    w.title = s.0
                    w.subtitle = s.1
                }
                saved = nil
            }
        }

        private func put(_ w: NSWindow) {
            guard let want else { return }
            putting = true
            if w.title != want.0 { w.title = want.0 }
            if w.subtitle != want.1 { w.subtitle = want.1 }
            putting = false
        }

        /// A screen behind the tab named the window: its name kept for later, the tab's put back.
        private func changed(_ w: NSWindow) {
            guard !putting, let want, w.title != want.0 else { return }
            saved = (w.title, w.subtitle)
            put(w)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }

    func updateNSView(_ v: NSView, context: Context) {
        let next = title.map { ($0, subtitle) }, c = context.coordinator
        DispatchQueue.main.async { [weak v] in
            guard let w = v?.window else { return }
            c.apply(next, to: w)
        }
    }
}

/// (In a page's tab) the page's ⋯: Share, Copy Link, Open in Browser, and — in Dark Mode — Dark Page; on Macmillan's
/// and ALEKS's pages, Simpl Look.
struct PageTabMenu: View {
    @ObservedObject var browser: ToolBrowser
    @AppStorage(ToolDarkPage.key) private var darkPage = false
    @AppStorage(PageLook.macmillan.key) private var macmillanLook = true
    @AppStorage(PageLook.aleks.key) private var aleksLook = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Menu {
            if let u = browser.current {
                ShareLink(item: u) { Label("Share…", systemImage: "square.and.arrow.up") }
                Button("Copy Link") { copyToPasteboard(u.absoluteString) }
                Button("Open in Browser") { NSWorkspace.shared.open(u) }
            }
            if let look = PageLook.applying(to: browser.current) {
                Divider()
                Toggle("Simpl Look", isOn: look.name == PageLook.aleks.name ? $aleksLook : $macmillanLook)
            }
            if scheme == .dark {
                Divider()
                Toggle("Dark Page", isOn: $darkPage)
            }
        } label: {
            Label("Page", systemImage: "ellipsis.circle")
        }
        .menuIndicator(.hidden)
        .help("Share, copy the link, or open the page in your browser")
    }
}

// MARK: - Commands

/// File ▸ Close Tab (⌘W) while the window in front has tabs, and Close Window (⇧⌘W); Close (⌘W) otherwise — a popup
/// or another window of Simpl's closed as ever. (1.4.9) ⌘W never puts the main window away: with Simpl's own screens in
/// front it closes the tab last in front, and with no tabs it does nothing there (⇧⌘W closes the window).
struct TabCloseCommands: View {
    @FocusedObject private var tabs: AppTabs?

    var body: some View {
        if let tabs, !tabs.tabs.isEmpty {
            Button("Close Tab") { Self.closeTab(tabs) }
                .keyboardShortcut("w")
            // (as Safari's: every tab but the one in front)
            Button("Close Other Tabs") { if let id = tabs.selected { tabs.closeOthers(than: id) } }
                .keyboardShortcut("w", modifiers: [.command, .option])
                .disabled(tabs.tabs.count < 2 || tabs.selected == nil)
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        } else if let tabs, tabs.inMainWindow {
            Button("Close Tab") { Self.closeTab(tabs) }
                .keyboardShortcut("w")
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        } else {
            Button("Close") {
                // (the menu a step behind, the main window in front after all: its tabs, never the window)
                if let tabs = AppTabs.of(NSApp.keyWindow) { Self.closeTab(tabs) } else { NSApp.keyWindow?.performClose(nil) }
            }
            .keyboardShortcut("w")
        }
        // (1.4.8, as Safari's)
        Button("Reopen Last Closed Tab") { tabs?.reopenClosed() }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(tabs?.closed.isEmpty ?? true)
    }

    /// ⌘W: a popup over the window, in front, closed first (as ⌘W always closed it); then the tabs of the window in front
    /// as it is now (the menu's may lag a step behind) — the tab in front, or the one last in front; none, in the main
    /// window, nothing; in another window of Simpl's, that window.
    @MainActor
    private static func closeTab(_ focused: AppTabs) {
        let key = NSApp.keyWindow
        if let key, key is NSPanel {
            key.performClose(nil)
            return
        }
        let tabs = AppTabs.of(key) ?? focused
        if !tabs.tabs.isEmpty {
            tabs.closeCurrent()
        } else if !tabs.inMainWindow {
            key?.performClose(nil)
        }
    }
}

/// Window ▸ Move Tab to New Window (as Safari's): the page's tab in front taken out to a window of its own.
struct TabWindowCommands: View {
    @FocusedObject private var tabs: AppTabs?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let front = tabs?.tabs.first(where: { $0.id == tabs?.selected })
        Button("Move Tab to New Window") {
            if let tabs, let front, let launch = tabs.detach(front.id) { openWindow(id: "tool", value: launch) }
        }
        .disabled(front?.kind != .page)
        Divider()
    }
}

/// View ▸ Show Previous Tab (⇧⌘[) and Show Next Tab (⇧⌘]) — (1.4.8) ⌃⇧Tab and ⌃Tab too, as Safari's (TabKeys).
struct TabStepCommands: View {
    @FocusedObject private var tabs: AppTabs?

    var body: some View {
        Button("Show Previous Tab") { tabs?.step(-1) }
            .keyboardShortcut("[", modifiers: [.command, .shift])
            .disabled(tabs?.tabs.isEmpty ?? true)
        Button("Show Next Tab") { tabs?.step(1) }
            .keyboardShortcut("]", modifiers: [.command, .shift])
            .disabled(tabs?.tabs.isEmpty ?? true)
    }
}

/// (1.4.8) ⌃Tab and ⌃⇧Tab: the next tab and the one before, in the window in front, as Safari's — wherever the
/// keyboard is in it (a page's field, a screen's), while it has tabs.
@MainActor
enum TabKeys {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard e.keyCode == 48, mods.contains(.control), !mods.contains(.command), !mods.contains(.option) else { return e }
            let back = mods.contains(.shift)
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let tabs = AppTabs.of(NSApp.keyWindow), !tabs.tabs.isEmpty else { return false }
                tabs.step(back ? -1 : 1)
                return true
            }
            return handled ? nil : e
        }
    }
}

// MARK: - Pages that went to the browser

/// (1.3.241) A site's page that went to the Mac's browser — a tool opened from its assignment's globe, a link in a tool,
/// Alta's or Sync's — opened in a tab of the window instead (`engine`: the window's, else the main window's); anything but
/// a web page (mail, an app's link) to the Mac as before.
@MainActor
enum InApp {
    static func open(_ url: URL, title: String = "", engine: Engine? = nil) {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https", let host = engine ?? AppModel.shared.engine else {
            NSWorkspace.shared.open(url)
            return
        }
        host.openBrowser(url, title: title)
    }
}
