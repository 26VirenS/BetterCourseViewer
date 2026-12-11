import AppKit
import SwiftUI

/// The menu bar. (1.3.241) Put in order around what Simpl does, as a Mac app's menus are:
/// - Simpl: About, Check for Updates…, Settings…, Change School…, Sign Out…, then Developer Mode (a checkmark: on, the
///   Developer menu under it), Services, Hide and Quit.
/// - File: New Window, New Task, New Message; Close Tab (⌘W), Close Other Tabs (⌥⌘W) and Close Window (⇧⌘W) while a
///   tab is in front, Close (⌘W) otherwise.
/// - Edit: the Mac's own, and Search… (⌘K: the search field on "/").
/// - View: Reload and Reload <school> Page; the sidebar's and the toolbar's items; Show Previous and Next Tab;
///   Appearance… and Silent Mode; Enter Full Screen.
/// - Go: Back and Forward; each place by number; each course; the school's own Profile, Settings and Notification
///   Settings, and the school in the browser.
/// - Tools: the pinned tools, then every tool by its kind (the Tools page's sections), and Simpl Community.
/// - Window: the Mac's own, and Move Tab to New Window for a page's tab.
/// - Help: Take the Tour, What's New, Report a Bug….
/// Each acts on the focused window's engine.
struct SimplCommands: Commands {
    @ObservedObject var session: AppSession
    @FocusedObject private var focused: Engine?
    @ObservedObject private var model = AppModel.shared
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var dev = DevMode.shared
    @ObservedObject private var tools = ToolsCenter.shared

    /// The main window's engine: the focused one, else the one the app keeps (a menu used from Settings or a tool's window).
    private var engine: Engine? { focused ?? model.engine }
    private var ready: Bool { engine?.phase == .native }
    private var canvas: Bool { !(engine?.onBrightspace ?? false) }

    var body: some Commands {
        SidebarCommands()
        ToolbarCommands()

        // (SwiftUI takes ten at most in a row: the menus in two groups, in their order in the bar)
        Group {
            // MARK: Simpl

            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton()
            }

            CommandGroup(after: .appSettings) {
                Button("Change School…") { session.changeSchool() }
                    .disabled(session.host == nil)
                Button("Sign Out…") { signOut() }
                    .disabled(session.host == nil)
                Divider()
                // (1.3.241) developer mode from the menu bar, as well as by its secret entrances (Developer.swift)
                Toggle("Developer Mode", isOn: Binding(get: { dev.unlocked }, set: { $0 ? dev.unlock() : dev.lock() }))
                if dev.unlocked {
                    DeveloperMenu(dev: dev, engine: engine)
                }
            }

            // MARK: File

            CommandGroup(replacing: .newItem) {
                // (1.3.69) another window of Simpl, on the place this one shows (⌘N stays New Task, as it has been)
                Button("New Window") { openWindow(id: "window", value: Engine.name(of: engine?.nav.current.place ?? .dashboard)) }
                    .keyboardShortcut("n", modifiers: [.command, .option])
                    .disabled(!ready)
                Divider()
                Button("New Task") { engine?.newTask() } // (1.3.170: To Do & Calendar, its composer open)
                    .keyboardShortcut("n")
                    .disabled(!ready)
                if canvas {
                    Button("New Message") { engine?.newMessage = true }
                        .keyboardShortcut("n", modifiers: [.command, .shift])
                        .disabled(!ready)
                }
            }

            // (1.3.241) Close Tab, Close Other Tabs and Close Window while a tab is in front; Close otherwise
            CommandGroup(replacing: .saveItem) {
                TabCloseCommands()
            }

            // MARK: Edit

            // (1.2) the search field from the keyboard, on "/": every command listed (Shell/SearchCommands.swift)
            CommandGroup(after: .textEditing) {
                Divider()
                Button("Search…") {
                    if let engine { SearchPalette.summon(engine) }
                }
                .keyboardShortcut("k")
                .disabled(!ready)
            }
        }

        Group {
            // MARK: View

            CommandGroup(before: .sidebar) {
                // (1.3.241: a page's tab in front — the page loaded again)
                Button("Reload") {
                    if let page = engine?.tabs.currentBrowser { page.reload() } else { engine?.refresh() }
                }
                .keyboardShortcut("r")
                .disabled(!ready)
                Button("Reload \(session.lmsName) Page") { engine?.reload() }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                    .disabled(engine == nil)
                Divider()
            }

            CommandGroup(after: .sidebar) {
                Divider()
                TabStepCommands()
                Divider()
                // (1.3.113) the theme, the photos and the courses' colours, over the window itself; (1.3.192) Silent mode
                Button("Appearance…") { if let engine { AppearanceMode.shared.begin(engine) } }
                    .disabled(!ready)
                SilentModeToggle()
            }

            // MARK: Go

            CommandMenu("Go") {
                GoBackForward(whereabouts: engine?.whereabouts ?? Whereabouts.nowhere, engine: engine)
                Divider()
                place("Dashboard", .dashboard, key: "1")
                place("To Do & Calendar", .calendar, key: "2") // (1.3.170: one place)
                place("All Courses", .courses, key: "3") // (1.3.241: the number that was free)
                place("Grades", .grades, key: "4")
                place("Notifications", .notifications, key: "5")
                if canvas { place("Inbox", .inbox, key: "6") }
                place("Tools", .tools, key: "7") // (1.2)
                if canvas {
                    place("External Tools", .externalTools, key: nil) // (1.3.67)
                    place("Groups", .groups, key: nil)
                }
                Divider()
                Menu("Courses") {
                    ForEach(engine?.courses ?? []) { c in
                        Button(c.code) { engine?.go(.home("courses/\(c.id)")) }
                    }
                }
                .disabled(!ready || (engine?.courses.isEmpty ?? true))
                Divider()
                // the school's own pages (the account ⋯ menu's), and the school in the browser
                Button("\(session.lmsName) Profile") { engine?.openWebScreen("/profile", title: "Profile") }
                    .disabled(!ready)
                if canvas {
                    Button("\(session.lmsName) Settings") { engine?.openWebScreen("/profile/settings", title: "\(session.lmsName) Settings") }
                        .disabled(!ready)
                    Button("Notification Settings") { engine?.openWebScreen("/profile/communication", title: "Notification Settings") }
                        .disabled(!ready)
                }
                Button("Open \(session.lmsName) in Browser") {
                    if let u = engine?.web.baseURL { NSWorkspace.shared.open(u) }
                }
                .disabled(engine == nil)
            }

            // MARK: Tools

            // (1.3.241) every tool from the menu bar: the pinned first, then each by its kind, as the Tools page has them;
            // each opens in its tab (Tools/Tools.swift)
            CommandMenu("Tools") {
                if !tools.pinned.isEmpty {
                    ForEach(tools.pinned) { k in tool(k) }
                    Divider()
                }
                ForEach(ToolGroup.allCases, id: \.self) { g in
                    Menu(g.title) {
                        ForEach(g.kinds) { k in tool(k) }
                    }
                    .disabled(!ready)
                }
                Divider()
                Button("Simpl Community…") { ToolsCenter.shared.popUpCommunity(.browse, engine: engine) }
                    .disabled(!ready)
                Button("All Tools") { engine?.go(.tools) }
                    .disabled(!ready)
            }

            // MARK: Window

            CommandGroup(before: .windowArrangement) {
                TabWindowCommands()
            }

            // MARK: Help

            CommandGroup(replacing: .help) {
                Button("Take the Tour") { MacTour.shared.start() } // (1.2, Shell/Tour.swift)
                    .disabled(!ready)
                Button("What’s New in Simpl for Mac") {
                    engine?.whatsNew = WhatsNewSheetItem(data: MacWhatsNew.recent) // (1.3.3: the Mac app's own notes; M16: its newest highlights)
                }
                .disabled(!ready)
                Divider()
                Button("Report a Bug…") { ReportBug.open() } // (1.2.1)
            }
        }
    }

    @ViewBuilder
    private func place(_ title: String, _ place: Place, key: KeyEquivalent?) -> some View {
        if let key {
            Button(title) { engine?.go(place) }
                .keyboardShortcut(key)
                .disabled(!ready)
        } else {
            Button(title) { engine?.go(place) }
                .disabled(!ready)
        }
    }

    @MainActor
    private func tool(_ k: ToolKind) -> some View {
        Button(k.name) { ToolsCenter.shared.popUp(k, engine: engine) }
            .disabled(!ready)
    }

    /// Simpl ▸ Sign Out… — asked first, as the account ⋯ menu asks (MainShell).
    @MainActor
    private func signOut() {
        let lms = session.lmsName
        let alert = NSAlert()
        alert.messageText = "Sign out of \(lms) on this Mac?"
        alert.informativeText = "Your \(lms) session and any saved sign-in are cleared; settings stay."
        alert.addButton(withTitle: "Sign Out")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { session.signOut() }
    }
}

/// View ▸ Silent Mode (1.3.192): a checkmark, on from any screen and off again (Screens/DashboardSilent.swift).
private struct SilentModeToggle: View {
    @ObservedObject private var silent = SilentMode.shared

    var body: some View {
        Toggle("Silent Mode", isOn: Binding(get: { silent.on }, set: { on in
            withAnimation(Motion.gentle) { silent.on = on }
        }))
    }
}

/// Simpl ▸ Check for Updates… (1.2): the update feed read now. A newer version, a check that failed, or an update
/// already on its way opens Settings on Updates (Update Now is there); up to date, a short alert says so. Off in a
/// development run, which never updates.
private struct CheckForUpdatesButton: View {
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Button("Check for Updates…") {
            Task { await check() }
        }
        .disabled(Updater.isDevelopmentRun || updater.state == .checking)
    }

    @MainActor
    private func check() async {
        let found = await updater.checkNow()
        switch found {
        case .idle, .checking:
            break
        case .upToDate:
            let alert = NSAlert()
            alert.messageText = "Simpl is up to date"
            alert.informativeText = "Version \(updater.currentVersion) is the newest." + (updater.heldBack.map { " " + $0 } ?? "")
            alert.runModal()
        default:
            updater.revealPane = true
            openSettings()
        }
    }
}

/// (1.3.78) The Go menu's Back and Forward, enabled as the window in front can go back or forward — its whereabouts
/// watched on their own (Engine/Navigator.swift), as the engine no longer says when the window moves.
private struct GoBackForward: View {
    @ObservedObject var whereabouts: Whereabouts
    let engine: Engine?

    @FocusedObject private var tabs: AppTabs?

    var body: some View {
        // (1.3.241) a page's tab in front: the page's own Back and Forward; another tab's: none to go
        let page = tabs?.currentBrowser
        let tabFront = tabs?.selected != nil
        Button("Back") { if let page { page.back() } else if !tabFront { engine?.goBack() } }
            .keyboardShortcut("[")
            .disabled(engine == nil || (page == nil && (tabFront || !whereabouts.nav.canGoBack)))
        Button("Forward") { if let page { page.forward() } else if !tabFront { engine?.goForward() } }
            .keyboardShortcut("]")
            .disabled(engine == nil || (page == nil && (tabFront || !whereabouts.nav.canGoForward)))
    }
}
