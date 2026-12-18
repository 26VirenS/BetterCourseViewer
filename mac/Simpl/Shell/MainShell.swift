import AppKit
import SwiftUI

/// The window once Canvas is ready: the sidebar (Simpl's own — Dashboard, To Do & Calendar, Grades, Notifications, the
/// Inbox, each course with its sections, the groups, and the account at its foot), the screen chosen there with what
/// is pushed on it, and the toolbar: Back and Forward (a browser's, across the whole window), the screen's own title and
/// buttons, and Search (whose suggestions run commands, 1.2). The tour, the first time, goes over all of it.
struct MainShell: View {
    /// (1.3.241) The window's tabs (Shell/AppTabs.swift): their bar under the toolbar, their pages over the screen.
    @ObservedObject var tabs: AppTabs
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var whereabouts: Whereabouts // (1.3.78: Back and Forward follow the window's moves)
    @ObservedObject private var tools = ToolsCenter.shared
    @ObservedObject private var focus = FocusTimer.shared
    /// (1.3.79) How many pins the toolbar has room for, measured as it is laid out (Tools/PinnedTools.swift): the search
    /// field gives its room first.
    @StateObject private var fit = ToolbarFit(searching: true)
    // (the screenshot suite: -SimplSidebar hidden opens the window with the sidebar folded away)
    @State private var columns: NavigationSplitViewVisibility = UserDefaults.standard.string(forKey: "SimplSidebar") == "hidden" ? .detailOnly : .all
    /// (1.3) The window was last wide enough for the sidebar beside the screen: crossing below folds it away, crossing
    /// back brings it out again (a sidebar opened by hand on a narrow window stays until the window narrows again).
    @State private var wasWide: Bool?
    @StateObject private var palette = SearchPalette()
    @ObservedObject private var appearance = AppearanceStore.shared
    /// (home-28) While the tour is on, the toolbar's buttons rest — dimmed with the window, and not to be pressed past it.
    @ObservedObject private var tour = MacTour.shared
    /// (1.3.113) Appearance on: the toolbar's buttons rest, as for the tour.
    @ObservedObject private var appearanceMode = AppearanceMode.shared
    /// (1.3.190) Silent mode, up while the Dashboard is the screen showing: the sidebar goes black, in words alone.
    /// (1.3.192) Silent mode is the whole app's: on, the sidebar stays quiet on every screen, and every screen has less
    /// colour — the courses' own colours a quiet hint of each (`quietColors`), what a colour means kept; the Dashboard
    /// alone has its large Next and Then, and the dark window.
    @ObservedObject private var silent = SilentMode.shared
    /// The courses' colours were last made quiet (so turning Silent off reads every screen again in its own colours).
    @State private var quietWas = false
    /// (1.3.232) The sidebar folded to its rail: the pointer on it opens the whole sidebar out over the screen (SidebarRail).
    @StateObject private var rail = RailHover()

    var body: some View {
        let touring = tour.step != nil || appearanceMode.on
        let silentUp = silent.shown && engine.nav.current.place == .dashboard && engine.nav.current.path.isEmpty
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(tabs: tabs)
                .environment(\.silentUp, silent.shown) // (1.3.192: quiet on every screen while Silent mode is on)
                .id(appearance.revision) // (1.3.1: a colour worn, the sidebar drawn again in it — never the whole split view)
                .tourSpot(.sidebar)
                .navigationSplitViewColumnWidth(min: 210, ideal: 270, max: 360)
        } detail: {
            // (1.3.232) folded by its button (or a narrow window), the sidebar is a rail of its icons at the screen's left,
            // the screen keeping its width; the pointer on it opens the whole sidebar out over the screen (SidebarRail)
            // (1.3.241) the tabs: their bar under the toolbar, clear of the sidebar (and of its rail, folded); the page of
            // the tab in front over the screen, which stays as it was under it until Simpl's own screens are in front
            ZStack {
                let appFront = tabs.selected == nil
                DetailStack()
                    .id(appearance.revision)
                    .opacity(appFront ? 1 : 0)
                    .allowsHitTesting(appFront)
                    .accessibilityHidden(!appFront)
                AppTabPages(tabs: tabs)
            }
            .background { if !tabs.tabs.isEmpty { PageGround().ignoresSafeArea() } }
            .safeAreaInset(edge: .top, spacing: 0) {
                if !tabs.tabs.isEmpty {
                    AppTabBar(tabs: tabs)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .modifier(TabWindowTitle(tabs: tabs))
                .safeAreaInset(edge: .leading, spacing: 0) {
                    if columns == .detailOnly { Color.clear.frame(width: SidebarRail.width) }
                }
                .overlay(alignment: .leading) {
                    if columns == .detailOnly {
                        SidebarRailPanel(hover: rail)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .focusedSceneObject(tabs) // (1.3.241: File ▸ Close Tab and View ▸ Show Next Tab reach this window's tabs)
        .animation(.easeOut(duration: 0.2), value: tabs.tabs.isEmpty)
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { fit(g.size.width) }
                    .onChange(of: g.size.width) { _, w in fit(w) }
            }
        }
        // (1.3.153, 1.3.155) New Window, while a large popup is up: a little black tab hanging from the menu bar in full
        //  screen, a black button beside the window's buttons otherwise (Shell/MenuBarTab.swift)
        .background { MenuBarTabProbe(sidebarShown: columns != .detailOnly, engine: engine) }
        // (1.3.190) Silent mode up: the window dark — its toolbar over the black — and its own look again after; (the tour
        //  and Appearance show the whole Dashboard: Silent mode is put by while they are on, its choice kept)
        // (1.3.192) and the courses' colours quiet while Silent mode is on (on the unseen view: the window's own chain is
        //  as long as the type checker takes)
        .background {
            SilentWindowLook(on: silentUp)
                .task(id: silent.shown) { await quietColors(silent.shown) }
        }
        .onAppear { if silent.held != touring { silent.held = touring } }
        .onChange(of: touring) { _, now in withAnimation(Motion.gentle) { silent.held = now } }
        .overlay { TourOverlay(columns: $columns) } // (1.2) the Mac tour (Shell/Tour.swift)
        .overlay { AppearanceOverlay(columns: $columns) } // (1.3.113) Appearance, from the ⋯ menu (Shell/AppearanceMode.swift)
        .overlay { WorkPreviewOverlay() } // (1.2.3) a piece of work's quick look, grown out of its row (Shell/WorkPreviewOverlay.swift)
        // (1.3.79) a tool opened whole, the rubric ring, Hand In and the rest are popups over the window that never block
        // it (Shell/FloatingPopup.swift: ToolsCenter.popUp, RubricPopup.show, EngineSheets)
        // (1.3.152) the search as the web's box afloat: the toolbar's pill (or ⌘K) brings a large field over the window
        // with its results under it — what the field finds and does is the web box's (Shell/SearchCommands.swift) — and
        // no screen of its own (Shell/FloatingSearch.swift)
        .overlay { FloatingSearchOverlay(palette: palette) }
        // (1.3.154) the toolbar's own search field, as before 1.3.152: pressed or typed in, the floating search comes up
        //  and takes the typing on (ToolbarSearchWatch). Its prompt short enough to show whole on every school (home-29).
        .searchable(text: $engine.query, placement: .toolbar, prompt: "Search or type /")
        .onChange(of: engine.query) { _, q in
            if !FloatingSearch.shared.shown, !q.isEmpty { SearchField.focus(engine) }
        }
        .background { ToolbarSearchWatch { SearchField.focus(engine) } }
        .onAppear {
            FloatingSearch.shared.palette = palette
            palette.launch(engine)
            engine.popups.sidebarMoved(shown: columns != .detailOnly) // (1.3.79: whether a tool's popup keeps clear of it)
            if engine.primary == nil { tools.openLaunchTool(engine) } // (the screenshot suite's -SimplTool, over the main window)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                // (1.3.241) a page's tab in front: its own Back and Forward; another tab's: none to go
                if let page = tabs.currentBrowser {
                    PageBackForward(browser: page)
                } else {
                    ControlGroup {
                        Button {
                            engine.goBack()
                        } label: {
                            Label("Back", systemImage: "chevron.left")
                        }
                        .disabled(!engine.nav.canGoBack || touring || tabs.selected != nil)
                        .help("Back")
                        Button {
                            engine.goForward()
                        } label: {
                            Label("Forward", systemImage: "chevron.right")
                        }
                        .disabled(!engine.nav.canGoForward || touring || tabs.selected != nil)
                        .help("Forward")
                    }
                    .controlGroupStyle(.navigation)
                }
            }
            // (1.3.2) Refresh: everything asked of the school afresh, whatever screen this is (View ▸ Reload, ⌘R);
            // (1.3.241) a page's tab in front: the page loaded again
            // (1.4.12) Its arrow is where loading shows: it turns while Refresh goes, while the sign-in behind the screens
            // goes, and while a tab's page loads (ReloadLabel); (1.4.15) and while a screen is loading anything in from the
            // school (Engine.loadingIn), in the toolbar's own colour — no purple
            ToolbarItem(placement: .navigation) {
                if let page = tabs.currentBrowser {
                    Button {
                        page.reload()
                    } label: {
                        PageReloadLabel(browser: page)
                    }
                    .help("Reload this page")
                } else {
                    Button {
                        engine.refresh()
                    } label: {
                        RefreshLabel(status: engine.signIn, loadingIn: engine.loadingIn, refreshing: engine.refreshing, behind: engine.background && engine.phase == .native)
                    }
                    .disabled(engine.phase != .native || touring || tabs.selected != nil)
                    .help("Refresh (⌘R): everything read from \(engine.lmsName) again")
                }
            }
            // (1.3.241) a page's tab in front: its ⋯ — Share, Copy Link, Open in Browser (AppTabs.swift)
            if let page = tabs.currentBrowser {
                ToolbarItem(placement: .primaryAction) {
                    PageTabMenu(browser: page)
                        .toolbarFit(fit, .own)
                }
            }
            // (1.2) the tools pinned to the toolbar, on every screen: a press opens the tool's quick version in a popover;
            // a running focus timer shows its minutes here (mac/Simpl/Tools/PinnedTools.swift). (tools-6) The pins past
            // the toolbar's room in a Tools pull-down, so the screen's own buttons keep theirs — (1.3.79) every pin that
            // fits shown, measured (ToolbarFit), not three at most whatever the room.
            if !tools.toolbarPins(timerActive: focus.active).isEmpty {
                ToolbarItemGroup(placement: .primaryAction) {
                    ForEach(fit.split(timerActive: focus.active).shown) { kind in
                        PinnedToolButton(kind: kind, engine: engine)
                            .disabled(touring)
                            .toolbarFit(fit, .pin, kind)
                    }
                    if !fit.split(timerActive: focus.active).more.isEmpty {
                        MorePinsMenu(kinds: fit.split(timerActive: focus.active).more, engine: engine)
                            .disabled(touring)
                            .toolbarFit(fit, .more)
                    }
                }
            }
        }
        // (1.3.79) another screen (its own toolbar buttons) or the sidebar shown or hidden: the pins' room measured afresh
        .onChange(of: engine.nav.current) { _, _ in
            fit.reset()
            tabs.moved() // (1.3.241: a move of the window's own — the sidebar, a link, the search — shows Simpl's screens)
        }
        .onChange(of: tabs.selected) { _, _ in fit.reset() }
        .onChange(of: columns) { _, now in
            if now != .detailOnly { rail.fold() }
            fit.reset()
            engine.popups.sidebarMoved(shown: now != .detailOnly) // (1.3.79: a tool's popup kept in the screen's side of the window)
        }
    }
}

/// (1.4.12) The toolbar's reload arrow, where loading shows. (1.4.15) In the toolbar's own colour, as every other symbol
/// in it — it was purple while it turned (the owner: "it should be like the regular bar colors"). (1.4.16) As a browser's:
/// while something loads the arrow morphs into a quick loading circle — the arrow swings round and shrinks away as the
/// circle grows in its place, its arc spinning a turn every 0.6 seconds and breathing longer and shorter — and back to the
/// arrow once it is done (the owner: "a fast, animated spinner", not a turning arrow). Held for half a second at least, so
/// a read that is over at once never flickers it. Under Reduce Motion the circle stands still, and nothing swings; it
/// says Loading to VoiceOver either way.
struct ReloadLabel: View {
    let title: String
    let loading: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var spinning = false
    @State private var since = Date.distantPast
    @State private var settle: Task<Void, Never>?
    /// (1.4.17) The screenshots' -SimplReloadSpinner still: the circle shown, three quarters round and still, so its place
    /// can be measured. (Read, never written.)
    private static let shot = UserDefaults.standard.string(forKey: "SimplReloadSpinner")

    var body: some View {
        Label {
            Text(title)
        } icon: {
            ZStack {
                Image(systemName: "arrow.clockwise")
                    .opacity(spinning ? 0 : 1)
                    .scaleEffect(spinning ? 0.5 : 1)
                    .rotationEffect(.degrees(spinning && !reduceMotion ? 140 : 0))
                // (there only while it shows: its clock never ticks for a circle no one sees)
                if spinning {
                    // (1.4.17) on a Retina screen a point lower than the middle of the arrow's box: there the toolbar
                    // sets the box a point high in the button (measured: the circle's middle 2 pixels above the
                    // button's), while on a screen of single pixels it sits in the middle (measured in the screenshots)
                    LoadingCircle(still: reduceMotion || Self.shot == "still")
                        .offset(y: displayScale >= 2 ? 1 : 0)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.4)))
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 0.86), value: spinning)
        }
        .accessibilityValue(loading ? "Loading" : "")
        .onAppear { if loading || Self.shot != nil { begin() } }
        .onChange(of: loading) { _, now in
            if now { begin() } else { end() }
        }
    }

    private func begin() {
        settle?.cancel()
        if !spinning { since = Date() }
        spinning = true
    }

    /// (out once it has shown half a second at least)
    private func end() {
        settle?.cancel()
        let wait = max(0, 0.5 - Date().timeIntervalSince(since))
        settle = Task { @MainActor in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled, !loading, Self.shot == nil else { return }
            spinning = false
        }
    }
}

/// (1.4.16) A browser's loading circle in the toolbar's own colour: an arc spinning a turn every 0.6 seconds, growing and
/// shrinking as it goes (every 1.3 seconds); still, three quarters round, under Reduce Motion.
/// (1.4.19) Drawn and turned by Core Animation (LoadingArcView), never by SwiftUI frame by frame. As a TimelineView it
/// redrew the toolbar's own content each frame, and each redraw asked the window to lay its toolbar out again: while
/// the window was laying itself out for long — the quiz's receipt coming in after Submit, the work read again behind it
/// — every pass asked for another, until AppKit gave up and Simpl quit (NSWindow's "more Update Constraints in Window
/// passes than there are views").
private struct LoadingCircle: View {
    let still: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        LoadingArc(still: still, dim: !enabled)
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
    }
}

private struct LoadingArc: NSViewRepresentable {
    let still: Bool
    let dim: Bool

    func makeNSView(context: Context) -> LoadingArcView {
        let v = LoadingArcView()
        v.still = still
        v.dim = dim
        return v
    }

    func updateNSView(_ v: LoadingArcView, context: Context) {
        v.still = still
        v.dim = dim
    }
}

/// (1.4.19) The loading circle's arc as a shape layer: Core Animation turns it and makes it breathe on its own, so the
/// view never changes while it spins.
final class LoadingArcView: NSView {
    private let arc = CAShapeLayer()
    var still = false { didSet { if still != oldValue { animate() } } }
    var dim = false { didSet { if dim != oldValue { color() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        arc.fillColor = nil
        arc.lineWidth = 1.9
        arc.lineCap = .round
        arc.strokeStart = 0
        layer?.addSublayer(arc)
        setAccessibilityElement(false)
        color()
        animate()
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: 14, height: 14) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.frame = bounds
        let r = max(0, (min(bounds.width, bounds.height) - arc.lineWidth) / 2)
        // (a whole circle from twelve o'clock, clockwise — the layer's y goes up — trimmed by strokeEnd)
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: r, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
        arc.path = path
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        color()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { animate() } // (put back in the toolbar — its » menu and back: turning again)
    }

    /// The toolbar's own colour, as its symbols' (dimmer while the button is off).
    private func color() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            arc.strokeColor = (dim ? NSColor.tertiaryLabelColor : NSColor.labelColor).cgColor
        }
    }

    private func animate() {
        arc.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.setAffineTransform(.identity)
        arc.strokeEnd = still ? 0.75 : 0.22
        CATransaction.commit()
        guard !still else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = -2 * Double.pi // (clockwise: the layer's y goes up)
        turn.duration = 0.6
        turn.repeatCount = .infinity
        turn.isRemovedOnCompletion = false
        arc.add(turn, forKey: "turn")
        let breath = CABasicAnimation(keyPath: "strokeEnd")
        breath.fromValue = 0.22
        breath.toValue = 0.72
        breath.duration = 0.65
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.isRemovedOnCompletion = false
        arc.add(breath, forKey: "breath")
    }
}

/// (1.4.12) Simpl's own screens: Refresh, turning while it goes or while the sign-in goes on behind the screens (the
/// sign-in's state is an object of its own, watched here so the arrow follows it); (1.4.15) and while a screen is
/// loading something in from the school — its list, a page of it, an assignment — (LoadingIn, an object of its own too,
/// so a read starting or ending redraws the arrow alone, never the window).
private struct RefreshLabel: View {
    @ObservedObject var status: SignInStatus
    @ObservedObject var loadingIn: LoadingIn
    let refreshing: Bool
    let behind: Bool

    var body: some View {
        ReloadLabel(title: "Refresh", loading: refreshing || loadingIn.busy || (behind && status.link == .signingIn))
    }
}

/// (1.4.12) A page's tab in front: Reload Page, turning while its page loads.
private struct PageReloadLabel: View {
    @ObservedObject var browser: ToolBrowser

    var body: some View {
        ReloadLabel(title: "Reload Page", loading: browser.loading)
    }
}

extension MainShell {
    /// (1.3) The sidebar folded away below `MainShell.narrow` points across, and out again above it — only as the window
    /// crosses the line, so the sidebar's own button still opens and closes it at any width.
    static let narrow: CGFloat = 880

    /// (1.3.80) The screenshot suite's -SimplSidebar hidden: the picture is of the window with its sidebar folded away.
    private static let launchFolded = UserDefaults.standard.string(forKey: "SimplSidebar") == "hidden"

    /// (1.3.192) Silent mode's quiet colours, as the web's (2.99.128): the engine draws the courses' own colours as a
    /// hint of each while it is on — what a colour means (late, done, a grade, a button) keeps its own — and every screen
    /// reads again in them, or in their own colours once it is off.
    @MainActor fileprivate func quietColors(_ on: Bool) async {
        guard await engine.act("quietColors", ["on": on]) else { return }
        if on || quietWas { engine.changed() }
        quietWas = on
    }

    fileprivate func fit(_ width: CGFloat) {
        let wide = width >= Self.narrow
        guard wide != wasWide else { return }
        let first = wasWide == nil
        wasWide = wide
        if first && wide { return } // (a wide window opens as it was)
        // (a window laid out first at its default size, under the line, and only then given its picture's size, over it,
        // kept its sidebar folded: brought out by the crossing, it was pictured out — dark-58z-dna-plain-1024-folded)
        if wide && Self.launchFolded { return }
        withAnimation(Motion.gentle) { columns = wide ? .all : .detailOnly }
    }
}

/// The screen chosen in the sidebar, with what is pushed on it (an assignment, a discussion, a page, a folder, a
/// conversation). (1.3.78) Each screen arrives the way the window moved (PageArrival), and a place left goes the same
/// way (PageExit): one motion language for a push, Back and a place picked. The Dashboard, once opened, is kept over the
/// stack — its cards, its pictures, where it was scrolled — shown again as it was when the window comes back to it,
/// its answers refreshed in place; its title and toolbar stay in the stack where every screen's are (DashboardChrome).
struct DetailStack: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var whereabouts: Whereabouts // (1.3.78: drawn again as the window moves)
    @State private var dashboardKept = false
    /// (1.3.78) The place whose stack is up. A stack is made with nothing pushed on it and given its place's screens once
    /// it is there, as a push: made with screens already on it (an assignment opened from Grades, To Do or the
    /// Dashboard; Back or Forward to one), it set them away itself as it appeared, and showed its place's list.
    @State private var standing: Place?

    var body: some View {
        let place = engine.nav.current.place
        let path = engine.nav.current.path
        let dashboardUp = place == .dashboard && path.isEmpty
        ZStack {
            // (1.3.78) the stack's path is its own place's: a stack on its way out, as another place's comes in, keeps
            // the path it had — it never takes up the new place's — and one coming in has none until it is up
            NavigationStack(path: Binding(get: {
                guard engine.nav.current.place.identity == place.identity else { return path }
                return standing == place.identity ? engine.nav.current.path : []
            }, set: { p in
                guard engine.nav.current.place.identity == place.identity, standing == place.identity else { return }
                // (in the screenshot suite and developer mode the console says so: only the stack's own Back does this)
                if OpenClock.verbose, p != engine.nav.current.path {
                    NSLog("[Simpl] stack: %@ set its own path, %d screens to %d", Engine.name(of: place), engine.nav.current.path.count, p.count)
                }
                engine.nav.setPath(p)
            })) {
                PlaceScreen(place: place)
                    .background(PageGround().ignoresSafeArea())
                    .modifier(RootUnseen(top: path.isEmpty))
                    .modifier(PageArrival(move: engine.move, top: path.isEmpty && place != .dashboard))
                    .environment(\.liveOnShow, path.isEmpty) // (1.3.80: checked live only while nothing is pushed over it)
                    .navigationDestination(for: Route.self) { route in
                        RouteScreen(route: route)
                            .navigationBarBackButtonHidden(true) // (the toolbar's own Back and Forward walk the history)
                            // (1.2.3) its own ground, up under the toolbar: the screen it was opened from never shows through
                            .background(PageGround().ignoresSafeArea())
                            .modifier(PageArrival(move: engine.move, top: engine.nav.current.path.last == route))
                            .environment(\.liveOnShow, engine.nav.current.path.last == route) // (1.3.80: the one on top)
                    }
            }
            .onAppear {
                // (each place's stack, as it is made: up on the run loop's next turn, its screens put on it at once —
                // the one on top arrives by itself)
                let id = place.identity
                DispatchQueue.main.async {
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) { standing = id }
                }
            }
            .id(place.identity)
            .transition(.page)
            .background(PageGround().ignoresSafeArea())
            if dashboardKept || dashboardUp {
                DashboardView(active: dashboardUp, version: engine.dataVersion, brightspace: engine.onBrightspace)
                    .background(PageGround().ignoresSafeArea())
                    .modifier(PageArrival(move: engine.move, top: dashboardUp))
                    .modifier(PageExit(gone: dashboardUp ? 0 : 1))
                    // (coming back, it arrives by itself: only its going is on the move's spring)
                    .transaction(value: dashboardUp) { t in if dashboardUp { t.animation = nil } }
                    .allowsHitTesting(dashboardUp)
                    .accessibilityHidden(!dashboardUp)
            }
        }
        .background { LiveWindowProbe(live: engine.live) } // (1.3.80: the window the live checks watch)
        .onAppear { if dashboardUp && !Engine.plain { dashboardKept = true } }
        .onChange(of: dashboardUp) { _, up in if up && !Engine.plain { dashboardKept = true } }
    }
}

/// (1.3.78) A place's own page in a stack made with screens due on it: not shown until it is the one on top (Back to
/// it), so it never shows between the page left and the screen arriving over it. One that has been on top stays under
/// the screens pushed on it, as it was.
private struct RootUnseen: ViewModifier {
    let top: Bool
    @State private var seen: Bool

    init(top: Bool) {
        self.top = top
        _seen = State(initialValue: top)
    }

    func body(content: Content) -> some View {
        content
            .opacity(seen ? 1 : 0)
            .onChange(of: top) { _, now in if now { seen = true } }
    }
}

/// The screen for a place.
struct PlaceScreen: View {
    let place: Place

    var body: some View {
        switch place {
        case .dashboard: DashboardChrome() // (1.3.78: the Dashboard itself is kept over the stack, DetailStack)
        case .courses: CoursesView()
        case .calendar: CalendarView()
        case .grades: GradesView()
        case .notifications: NotificationsView()
        case .inbox: InboxView()
        case .tools: ToolsView()
        case .externalTools: ExternalToolsView()
        case .groups: GroupsView()
        case .search(let q): SearchView(query: q)
        case .home(let ctx): ContextHome(ctx: ctx)
        case .section(let ctx, let kind): SectionScreen(ctx: ctx, kind: kind)
        }
    }
}

/// The screen for something pushed on a place.
struct RouteScreen: View {
    let route: Route

    var body: some View {
        switch route {
        case .assignment(let course, let id): AssignmentView(course: course, id: id)
        case .topic(let ctx, let id): TopicView(ctx: ctx, id: id)
        case .page(let ctx, let slug): PageView(ctx: ctx, slug: slug)
        case .folder(let ctx, let id, let name): FilesView(ctx: ctx, folder: id, name: name)
        case .conversation(let id): ConversationView(id: id)
        case .course(let id): ContextHome(ctx: "courses/\(id)")
        case .group(let id): ContextHome(ctx: "groups/\(id)")
        case .section(let ctx, let kind): SectionScreen(ctx: ctx, kind: kind)
        case .groups: GroupsView()
        case .inbox: InboxView()
        case .notifications: NotificationsView()
        case .calendar: CalendarView()
        case .web(let url, let title): WebFallback(url: url, title: title)
        }
    }
}

/// An address handed on as a web screen (none should be on a Mac): opened in Canvas's window instead.
struct WebFallback: View {
    let url: String
    let title: String
    @EnvironmentObject private var engine: Engine

    var body: some View {
        ContentUnavailableView {
            Label(title.isEmpty ? engine.lmsName : title, systemImage: "safari")
        } description: {
            Text("This opens in a window of its own.")
        } actions: {
            Button("Open") { engine.openWebScreen(url, title: title) }
        }
        .onAppear { engine.openWebScreen(url, title: title) }
    }
}

// MARK: - The sidebar

struct Sidebar: View {
    /// (1.3.241) While a tab is in front, no row is chosen: a press on any — the screen's own too — shows Simpl's screens.
    @ObservedObject var tabs: AppTabs
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var whereabouts: Whereabouts // (1.3.78: its selection follows the window's moves)
    @Environment(\.openWindow) private var openWindow
    @State private var open: Set<String> = []
    @ObservedObject private var appearanceMode = AppearanceMode.shared
    /// (1.3.190) Silent mode is up: words alone, in black, white and grey — no glyphs, no course colours, no photo, no
    /// picture of anyone — the rows where they were and pressed as before (the web's, 2.99.126).
    @Environment(\.silentUp) private var silent
    @Environment(\.colorScheme) private var scheme

    /// A course's sections before its home has said which it has.
    static let defaultSections: [SectionLink] = [
        SectionLink(kind: "announcements", label: "Announcements"),
        SectionLink(kind: "assignments", label: "Assignments"),
        SectionLink(kind: "discussions", label: "Discussions"),
        SectionLink(kind: "grades", label: "Grades"),
        SectionLink(kind: "modules", label: "Modules"),
        SectionLink(kind: "pages", label: "Pages"),
        SectionLink(kind: "files", label: "Files"),
        SectionLink(kind: "quizzes", label: "Quizzes"),
        SectionLink(kind: "people", label: "People"),
        SectionLink(kind: "syllabus", label: "Syllabus"),
    ]

    private var selection: Binding<Place?> {
        Binding(get: { tabs.selected == nil ? engine.nav.current.place : nil }, set: { p in
            // (the list says its selection again as its rows change — a course's sections arriving: the place showing,
            // said again, is not a new step, and must not take away what is pushed on it. 1.3.102: its row pressed
            // again does, as a click of its own — PressedAgain)
            guard let p else { return }
            tabs.showApp() // (1.3.241)
            guard p != engine.nav.current.place else { return }
            engine.go(p)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            SchoolHeader() // (1.3.8) the school at the top, as the web's sidebar has it; Dashboard under it
            // (1.3.78) the row of the place showing kept in sight: a window opened on a course's section far down the
            // list (a window more, on its Grades) shows it, and so does a move to a place whose row is scrolled away
            ScrollViewReader { proxy in
                list
                    .scrollContentBackground(.hidden) // (the sidebar's glass is the column's own)
                    .task {
                        try? await Task.sleep(nanoseconds: 250_000_000) // (once the course's sections are in the list)
                        proxy.scrollTo(whereabouts.nav.current.place)
                    }
                    .onChange(of: whereabouts.nav.current.place) { was, p in
                        // (1.3.107) a course chosen — its home or a section of another course than before — has its row
                        // scrolled to the top of the list, its sections opening under it in sight; elsewhere, the row
                        // of the place only kept in sight, as before
                        if let ctx = p.ctx, ctx.hasPrefix("courses/"), ctx != was.ctx {
                            // (once its sections are in the list under it, so the scroll ends where they show)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                withAnimation(Motion.gentle) { proxy.scrollTo(Place.home(ctx), anchor: .top) }
                            }
                        } else {
                            proxy.scrollTo(p)
                        }
                    }
                    .task(id: "\(engine.more?.items.last?.id ?? "")|\(engine.courses.count)|\(engine.groups.count)") {
                        // (the screenshot suite: -SimplSidebarScroll more — the list scrolled to its last section, once
                        // that is in, and again as the rows above it change, for the section's picture)
                        guard UserDefaults.standard.string(forKey: "SimplSidebarScroll") == "more", let last = engine.more?.items.last?.id else { return }
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        proxy.scrollTo(last, anchor: .bottom)
                    }
            }
            AccountBar()
        }
        // (1.3.164; M22) its photo's Ink off: the photo frosted under the words (SidebarGround), which keep their usual
        // colours — no longer dark words with a hard white ring round every letter. (1.3.190) The list's own words, drawn
        // natively, in the dark look while Silent mode is up: the window's own dark look never reached the sidebar's column
        .background { ColumnAppearance(dark: silent) }
        .environment(\.colorScheme, silent ? .dark : scheme)
        .background {
            // (1.3.1) the sidebar's photo, frosted, behind its rows; (1.3.190) black while Silent mode is up
            if silent { Color.black.ignoresSafeArea() } else { SidebarGround() }
        }
        // (1.3.113) Appearance on: its photo button, in its middle (1.3.166: none while a photo is being placed)
        .overlay {
            if appearanceMode.on && appearanceMode.editing == nil {
                ZStack {
                    PhotoPlaceCatch(slot: .side) // (1.3.174: a press anywhere on it uploads a photo)
                    PhotoBadge(slot: .side)
                }
            }
        }
    }

    private var list: some View {
        List(selection: selection) {
            // (1.3.188) the web's order: the Dashboard, then All Courses with the courses under it — each named in its
            // colour, its chevron at the right, its sections opening under it — and the groups, then the places of every
            // day: To Do and the calendar, Grades, Notifications, the Inbox, the Tools
            Section {
                Label("Dashboard", systemImage: "square.grid.2x2")
                    .tourSpot(.dashboardRow)
                    .tag(Place.dashboard)
                    .windowMenu(Place.dashboard)
                Label("All Courses", systemImage: "books.vertical")
                    .tag(Place.courses)
                    .windowMenu(Place.courses)
                ForEach(engine.courses) { course in
                    courseRow(course)
                    if isOpen("courses/\(course.id)") {
                        ForEach(sections("courses/\(course.id)")) { s in
                            Label(s.label, systemImage: Glyph.section(s.kind))
                                .padding(.leading, Self.nest)
                                .tag(Place.section("courses/\(course.id)", s.kind))
                                .windowMenu(Place.section("courses/\(course.id)", s.kind))
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
                if !engine.onBrightspace, !engine.groups.isEmpty {
                    // (1.2) the groups under one row of their own, as a course's sections are under it: a press opens all
                    // of them, the chevron lists them here — never each one pinned to the sidebar
                    groupsRow
                    if open.contains("groups") {
                        ForEach(engine.groups) { g in
                            HStack(spacing: 9) {
                                if !silent {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(Color(hex: g.color))
                                        .frame(width: 13, height: 13)
                                }
                                Text(g.name).lineLimit(1).foregroundStyle(silent ? Color.secondary : Color.primary)
                            }
                            .padding(.leading, Self.nest)
                            .tag(Place.home("groups/\(g.id)"))
                            .windowMenu(Place.home("groups/\(g.id)"))
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
                // (1.3.170) To Do and the Calendar, one place — To Do beside the calendar — with To Do's count
                Label("To Do & Calendar", systemImage: "calendar")
                    .badge(engine.countsLive ? (engine.snapshot?.todoOpen ?? 0) : 0)
                    .tag(Place.calendar)
                    .windowMenu(Place.calendar)
                Label("Grades", systemImage: "chart.bar.xaxis")
                    .tourSpot(.gradesRow)
                    .tag(Place.grades)
                    .windowMenu(Place.grades)
                Label("Notifications", systemImage: "bell")
                    .badge(engine.countsLive ? (engine.snapshot?.notifUnread ?? 0) : 0) // (1.2: never a count from before)
                    .tag(Place.notifications)
                    .windowMenu(Place.notifications)
                if !engine.onBrightspace { // (Brightspace has no Inbox or groups here, 2.99.22)
                    Label("Inbox", systemImage: "tray")
                        .badge(engine.countsLive ? (engine.snapshot?.inboxUnread ?? 0) : 0)
                        .tag(Place.inbox)
                        .windowMenu(Place.inbox)
                }
                Label("Tools", systemImage: "wrench.and.screwdriver") // (1.2)
                    .tourSpot(.toolsRow)
                    .tag(Place.tools)
                    .windowMenu(Place.tools)
                if !engine.onBrightspace { // (1.3.67: Canvas's external tools)
                    Label("External Tools", systemImage: "puzzlepiece.extension")
                        .tag(Place.externalTools)
                        .windowMenu(Place.externalTools)
                }
            }
            // what the school added to Canvas's own navigation — its tools, History, Help — under the app's own, as the
            // web's sidebar has it; none when it adds nothing (Shell/MoreFromCanvas.swift)
            if let more = engine.more, !more.items.isEmpty {
                MoreSection(more: more)
            }
        }
        .listStyle(.sidebar)
        .labelStyle(SidebarThemeLabel()) // (home-16) a colour worn: the row chosen's glyph in it, the words as the Mac's
        .environment(\.sidebarPlace, engine.nav.current.place)
        .environment(\.sidebarRowSize, .large)
        .animation(Motion.gentle, value: open)
        .animation(Motion.gentle, value: engine.courses)
        .animation(Motion.gentle, value: engine.more)
    }

    private var groupsRow: some View {
        HStack(spacing: 8) {
            Label("Groups", systemImage: "person.2")
                .pressedAgain(Place.groups) // (1.3.102: all but the chevron)
            Spacer(minLength: 4)
            if !silent { // (1.3.190: no glyphs while Silent mode is up)
                Button {
                    withAnimation(Motion.gentle) {
                        if open.contains("groups") { open.remove("groups") } else { open.insert("groups") }
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open.contains("groups") ? 90 : 0))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(open.contains("groups") ? "Hide groups" : "Show groups")
            }
        }
        .tag(Place.groups)
        .modifier(WindowMenu(place: Place.groups))
        .sidebarRow(Place.groups)
    }

    private func courseRow(_ c: CourseRow) -> some View {
        let ctx = "courses/\(c.id)"
        let expanded = isOpen(ctx)
        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                // (1.3.188) named in its colour where All Courses' own name starts, as the web's sidebar names it
                CourseName(text: c.code, hex: c.color)
                    .lineLimit(1)
                    .padding(.leading, Self.nest)
                Spacer(minLength: 4)
                if engine.coursesLive, let n = c.unread, n > 0 {
                    // (home-14) a count, as the Notifications row's, that says what it counts when the pointer rests on it
                    let said = PreviewFormat.text(c.unreadLabel) ?? "\(n) unread \(n == 1 ? "announcement" : "announcements")"
                    Text("\(n)")
                        .font(.sCaption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help(said)
                        .accessibilityLabel(said)
                }
            }
            .pressedAgain(Place.home(ctx)) // (1.3.102: all but the chevron, which only folds the sections)
            if !silent { // (1.3.190: no glyphs while Silent mode is up)
                Button {
                    withAnimation(Motion.gentle) {
                        if open.contains(ctx) { open.remove(ctx) } else { open.insert(ctx) }
                    }
                    Task { await engine.loadSections(ctx) }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(expanded ? "Hide sections" : "Show sections")
            }
        }
        .tourSpot(c.id == engine.courses.first?.id ? .firstCourse : nil)
        .onHover { on in if on { MacTour.shared.did(.courseHover) } } // (the tour's "Hover over a course")
        .readsAhead { engine.readAhead(.home(ctx)) } // (1.3.78: its home, read ahead)
        .tag(Place.home(ctx))
        .id(Place.home(ctx)) // (1.3.78: the list scrolls to it)
        .contextMenu {
            Button("Open in New Window") { openWindow(id: "window", value: Engine.name(of: .home(ctx))) } // (1.3.69)
            Divider()
            Button("Open in \(engine.lmsName)") { if let u = engine.canvasURL(for: .home(ctx)) { engine.openWebScreen(u.absoluteString, title: c.code) } }
            Button("Copy Link") { if let u = engine.canvasURL(for: .home(ctx)) { copyToPasteboard(u.absoluteString) } }
        }
    }

    /// (1.3.188) How far a row under All Courses (a course), or under a course or Groups (a section, a group), sits in: to
    /// where a row's name starts past its glyph.
    static let nest: CGFloat = 32

        private func isOpen(_ ctx: String) -> Bool {
        open.contains(ctx) || engine.nav.current.place.ctx == ctx
    }

    private func sections(_ ctx: String) -> [SectionLink] {
        (engine.sections[ctx] ?? Sidebar.defaultSections).filter { $0.kind != "home" }
    }
}

/// (1.3.188) A course's name in its own colour, as the web's sidebar names it — lifted toward white in the dark look and
/// deepened in the light (the web's 72% and 80%), so it reads on the sidebar; over a photo and under a theme too, the
/// colours that tell the courses apart are never washed out.
struct CourseName: View {
    let text: String
    let hex: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.silentUp) private var silent

    var body: some View {
        // (1.3.190: in grey while Silent mode is up, no course colours)
        Text(text).foregroundStyle(silent ? Color.secondary : Self.ink(hex, dark: scheme == .dark))
    }

    static func ink(_ hex: String?, dark: Bool) -> Color {
        let base = NSColor(Color(hex: hex)).usingColorSpace(.sRGB) ?? .systemGray
        return Color(nsColor: base.blended(withFraction: dark ? 0.28 : 0.2, of: dark ? .white : .black) ?? base)
    }
}

/// (1.3.69) A sidebar row's menu: its place in a window of its own. (1.3.78) And what the row opens, read ahead while
/// the pointer rests on it; and its place as its name in the list, for the list to scroll to it.
private struct WindowMenu: ViewModifier {
    let place: Place
    @EnvironmentObject private var engine: Engine
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .id(place)
            .contextMenu {
                Button("Open in New Window") { openWindow(id: "window", value: Engine.name(of: place)) }
            }
            .readsAhead { engine.readAhead(place) }
    }
}

/// (1.3.102) A sidebar row pressed, told to the engine (`Engine.rowPressed`): the place showing, its row pressed again
/// with a screen pushed on it — an assignment opened on the Dashboard — goes back to its root. Seen beside the list's
/// own click (a simultaneous tap), so the row is still chosen as before, its menu still opens on a right-click and the
/// arrow keys still only move the selection; and only ever a click — the list saying its selection again as its rows
/// change never comes here. The row's whole width takes it, the space past its words too.
private struct PressedAgain: ViewModifier {
    let place: Place
    @EnvironmentObject private var engine: Engine

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded {
                guard !NSEvent.modifierFlags.contains(.control) else { return } // (a Control-click opens the row's menu)
                engine.rowPressed(place)
            })
    }
}

private extension View {
    /// A sidebar row's menu and read-ahead, and (home-16) whether it is the row chosen, for its glyph's colour; (1.3.102)
    /// and its press again (`PressedAgain`).
    func windowMenu(_ place: Place) -> some View { pressedAgain(place).modifier(WindowMenu(place: place)).sidebarRow(place) }

    /// (1.3.102) The row's place, pressed again, back to its root.
    func pressedAgain(_ place: Place) -> some View { modifier(PressedAgain(place: place)) }
}

/// Who is signed in, at the sidebar's foot — (home-31) their name and the address they sign in with (the school is named
/// once, at the sidebar's head) — with what was under the avatar on the web: Settings, What's New, the Canvas profile,
/// Report a Bug and Sign Out.
struct AccountBar: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var session: AppSession
    @State private var confirmSignOut = false
    /// (1.3.190) Silent mode is up: no picture of anyone, and ⋯ in words.
    @Environment(\.silentUp) private var silent

    var body: some View {
        let me = engine.snapshot?.me
        HStack(spacing: 10) {
            if !silent { Avatar(person: me, size: 30) }
            VStack(alignment: .leading, spacing: 1) {
                Text(me?.name ?? "Account")
                    .font(.sCallout.weight(.semibold))
                    .lineLimit(1)
                if engine.countsLive {
                    Text(PreviewFormat.text(me?.email) ?? engine.snapshot?.site ?? engine.host)
                        .font(.sCaption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    // (1.2) the screens are showing what was kept from last time while the live answers come in
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini)
                        Text("Updating…")
                    }
                    .font(.sCaption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Menu {
                SettingsLink { Text("Settings…") }
                // (1.3.113) the theme, the photos and the courses' colours, over the window itself
                Button("Appearance…") { AppearanceMode.shared.begin(engine) }
                // (1.3.192) Silent mode from any screen, and the way out of it off the Dashboard (the web's 2.99.127)
                Button(SilentMode.shared.on ? "Exit Silent Mode" : "Silent Mode") {
                    withAnimation(Motion.gentle) { SilentMode.shared.on.toggle() }
                }
                // (1.3.231) no What's New here (Settings has it); the school's own profile and settings a press away
                Divider()
                Button("\(engine.lmsName) Profile") { engine.openWebScreen("/profile", title: "Profile") }
                if !engine.onBrightspace {
                    Button("\(engine.lmsName) Settings") { engine.openWebScreen("/profile/settings", title: "\(engine.lmsName) Settings") }
                    Button("Notification Settings") { engine.openWebScreen("/profile/communication", title: "Notification Settings") }
                }
                Divider()
                Button("Report a Bug…") { ReportBug.open() } // (1.2.1: the web's purple button)
                Divider()
                Button("Sign Out…") { confirmSignOut = true }
            } label: {
                if silent {
                    Text("⋯").font(.system(size: 18, weight: .semibold)).foregroundStyle(.secondary)
                } else {
                    Image(systemName: "ellipsis.circle")
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Account, and Report a Bug")
            .tourSpot(.account)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Divider() }
        .confirmationDialog("Sign out of \(engine.lmsName) on this Mac?", isPresented: $confirmSignOut) {
            Button("Sign Out", role: .destructive) { session.signOut() }
        } message: {
            Text("Your \(engine.lmsName) session and any saved sign-in are cleared; settings stay.")
        }
    }
}

/// Text on the pasteboard (Copy Link).
func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// Report a Bug (1.2.1): the site's form, as the web's purple button opens it.
enum ReportBug {
    static let url = URL(string: "https://simplcourses.com/report/")!

    @MainActor
    static func open() { NSWorkspace.shared.open(url) }
}
