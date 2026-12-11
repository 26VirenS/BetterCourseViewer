import Combine
import Foundation

/// (1.4.4) Right where you left off: where the main window was — its place in the sidebar, the screens on it, its tabs
/// and the one in front — kept as it changes, and put back the next time Simpl opens, after a restart, an update or a
/// crash. Kept for each school apart, on this Mac only, and forgotten when the student signs out.
///
/// Put back: the place and its screens, the tabs of screens (assignments, discussions, pages), of pages and of files
/// still on the Mac. Not put back: a quiz, an Alta, Macmillan or ALEKS assignment, a tool's popup, Feedback or a
/// rubric — each is opened afresh from where it belongs.
@MainActor
final class WindowResume {
    private struct Saved: Codable {
        var place: String
        var path: [[String]]
        var tabs: [SavedTab]
        var selected: Int?
    }

    private struct SavedTab: Codable {
        /// "screen", "page" or "file".
        var kind: String
        var route: [String]?
        var launch: ToolLaunch?
        var title: String?
        var file: String?
        var name: String?
        /// (1.4.5) The assignment a page or file was opened from ("course/id"), and its name: nested under it again.
        var group: String?
        var groupTitle: String?
    }

    private weak var engine: Engine?
    private let key: String
    private var started = false
    private var watch: Set<AnyCancellable> = []

    init(engine: Engine) {
        self.engine = engine
        key = "SimplResume.\(engine.host)"
    }

    /// Not in the screenshot suite and its walks (each run opens where it is told), nor with what was kept turned off.
    static var allowed: Bool {
        let d = UserDefaults.standard
        if d.bool(forKey: "SimplNoKept") || d.bool(forKey: "SimplNoResume") { return false }
        for k in ["SimplShotFile", "SimplWalk", "SimplPlace", "SimplPush", "SimplOpen"] where d.object(forKey: k) != nil {
            return false
        }
        return true
    }

    /// Where the window was, put back — once, as the window first shows the app's screens — and kept from then on.
    func restore() {
        guard !started, let engine, engine.primary == nil else { return }
        started = true
        guard Self.allowed else { return }
        if let data = UserDefaults.standard.data(forKey: key), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            apply(saved, to: engine)
        }
        keep(engine)
    }

    /// Signed out: nothing of where this account was is kept, and the next account's first look starts afresh.
    func forget() {
        watch = []
        started = false
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Kept now (Simpl quitting: an update's restart, Quit).
    func saveNow() {
        guard started, Self.allowed, let engine else { return }
        save(engine)
    }

    // MARK: - Putting back

    private func apply(_ s: Saved, to engine: Engine) {
        if let place = Engine.place(named: s.place), !place.isSearch {
            // (the screens on it, up to one that cannot be put back)
            var path: [Route] = []
            for parts in s.path {
                guard let r = Self.route(parts) else { break }
                path.append(r)
            }
            engine.resumeAt(place, path: path)
        }
        var tabs: [AppTabs.Tab] = []
        var selected: Int?
        for (i, saved) in s.tabs.enumerated() {
            guard let t = Self.tab(saved) else { continue }
            if i == s.selected { selected = tabs.count }
            tabs.append(t)
        }
        engine.tabs.restore(tabs, selected: selected)
        if OpenClock.verbose { NSLog("[Simpl] resume: %@, %d tab(s) put back", s.place, tabs.count) }
    }

    private static func tab(_ s: SavedTab) -> AppTabs.Tab? {
        guard var t = bare(s) else { return nil }
        if !t.kind.isScreen, let g = s.group {
            let parts = g.split(separator: "/").map(String.init)
            t.group = AppTabs.Group(id: g, title: s.groupTitle ?? "Assignment",
                                    route: parts.count == 2 ? .assignment(course: parts[0], id: parts[1]) : nil)
        }
        return t
    }

    private static func bare(_ s: SavedTab) -> AppTabs.Tab? {
        switch s.kind {
        case "screen":
            guard let parts = s.route, let r = route(parts) else { return nil }
            return AppTabs.screenTab(r, title: s.title)
        case "page":
            guard let launch = s.launch else { return nil }
            return AppTabs.Tab(kind: .page, launch: ToolLaunch(title: launch.title, args: launch.args), browser: ToolBrowser())
        case "file":
            // (a file kept only for a while — Quick Look's copy — may be gone since)
            guard let path = s.file, FileManager.default.fileExists(atPath: path) else { return nil }
            var t = AppTabs.Tab(kind: .file)
            let url = URL(fileURLWithPath: path)
            t.file = AppTabs.TabFile(file: url, name: s.name ?? url.lastPathComponent)
            return t
        default:
            return nil
        }
    }

    // MARK: - Keeping

    private func keep(_ engine: Engine) {
        watch = []
        let moved = engine.whereabouts.$nav.map { _ in () }
            .merge(with: engine.tabs.$tabs.map { _ in () }, engine.tabs.$selected.map { _ in () })
        moved
            .dropFirst()
            .debounce(for: .seconds(0.8), scheduler: RunLoop.main)
            .sink { [weak self, weak engine] _ in
                guard let self, let engine else { return }
                self.save(engine)
            }
            .store(in: &watch)
    }

    private func save(_ engine: Engine) {
        let here = engine.nav.current
        var path: [[String]] = []
        for r in here.path {
            guard let parts = Self.parts(r) else { break }
            path.append(parts)
        }
        var tabs: [SavedTab] = []
        var selected: Int?
        for t in engine.tabs.tabs {
            guard let s = Self.saved(t) else { continue }
            if t.id == engine.tabs.selected { selected = tabs.count }
            tabs.append(s)
        }
        let place = here.place.isSearch ? "dashboard" : Engine.name(of: here.place)
        let saved = Saved(place: place, path: here.place.isSearch ? [] : path, tabs: tabs, selected: selected)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private static func saved(_ t: AppTabs.Tab) -> SavedTab? {
        switch t.kind {
        case .screen(let r):
            guard let parts = parts(r) else { return nil }
            return SavedTab(kind: "screen", route: parts, title: t.title)
        case .page:
            guard let l = t.launch else { return nil }
            return SavedTab(kind: "page", launch: l, title: l.title, group: t.group?.id, groupTitle: t.group?.title)
        case .file:
            guard let f = t.file, let url = f.file else { return nil } // (1.4.9: one still coming is not kept)
            return SavedTab(kind: "file", file: url.path, name: f.name, group: t.group?.id, groupTitle: t.group?.title)
        default:
            return nil
        }
    }

    // MARK: - A screen, as words

    /// A screen as words to keep (a page of the web inside the app is not kept: it is opened afresh from its link).
    static func parts(_ r: Route) -> [String]? {
        switch r {
        case .web: return nil
        case .notifications: return ["notifications"]
        case .calendar: return ["calendar"]
        case .course(let id): return ["course", id]
        case .group(let id): return ["group", id]
        case .groups: return ["groups"]
        case .section(let ctx, let kind): return ["section", ctx, kind]
        case .topic(let ctx, let id): return ["topic", ctx, id]
        case .assignment(let course, let id): return ["assignment", course, id]
        case .page(let ctx, let slug): return ["page", ctx, slug]
        case .folder(let ctx, let id, let name): return ["folder", ctx, id, name]
        case .inbox: return ["inbox"]
        case .conversation(let id): return ["conversation", id]
        }
    }

    /// The screen the words kept for it name.
    static func route(_ p: [String]) -> Route? {
        guard let kind = p.first else { return nil }
        let n = p.count
        switch kind {
        case "notifications": return .notifications
        case "calendar": return .calendar
        case "course" where n == 2: return .course(id: p[1])
        case "group" where n == 2: return .group(id: p[1])
        case "groups": return .groups
        case "section" where n == 3: return .section(ctx: p[1], kind: p[2])
        case "topic" where n == 3: return .topic(ctx: p[1], id: p[2])
        case "assignment" where n == 3: return .assignment(course: p[1], id: p[2])
        case "page" where n == 3: return .page(ctx: p[1], slug: p[2])
        case "folder" where n == 4: return .folder(ctx: p[1], id: p[2], name: p[3])
        case "inbox": return .inbox
        case "conversation" where n == 2: return .conversation(id: p[1])
        default: return nil
        }
    }
}

private extension Place {
    var isSearch: Bool {
        if case .search = self { return true }
        return false
    }
}
