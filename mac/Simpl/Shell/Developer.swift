import AppKit
import SwiftUI

/// (1.3.72) Developer mode: hidden until it is asked for — seven clicks on the app's icon in Settings ▸ About, or
/// Control-Option-Shift-Command-D anywhere in the app (again to leave it); (1.3.241) or Simpl ▸ Developer Mode. Unlocked, the Simpl menu has a Developer
/// menu and the Developer window opens: what the app is running on, its updates, its engine (a console that calls it),
/// Knewton Alta (Save Page Code lives here now, and Alta's Error Logs), the interface's first-run steps
/// and its window, and every preference it keeps.
/// (1.3.109) And its live pages (Shell/DeveloperTools.swift): Logs — the app's own log, filtered, followed, copied or saved;
/// System — processor, memory and threads charted over two minutes, the Mac's thermal state, the storage the app uses;
/// Stats — every call the engine made, how often, how long, how many failed. Save Page Code is in Alta's
/// popup too while developer mode is on.
@MainActor
final class DevMode: ObservableObject {
    static let shared = DevMode()
    private static let key = "SimplDeveloperMode"

    @Published var unlocked: Bool = UserDefaults.standard.bool(forKey: DevMode.key) {
        didSet { UserDefaults.standard.set(unlocked, forKey: Self.key) }
    }
    /// Asks the app to open the Developer window (a window is opened from a view, which has `openWindow`).
    @Published var openAsked = 0
    private var taps: [Date] = []
    private var monitor: Any?

    /// A click on the icon in About: the seventh within four seconds unlocks.
    func tap() {
        let now = Date()
        taps = taps.filter { now.timeIntervalSince($0) < 4 } + [now]
        guard taps.count >= 7 else { return }
        taps = []
        if unlocked { openAsked += 1 } else { unlock() }
    }

    func unlock() {
        unlocked = true
        NSSound(named: "Glass")?.play()
        openAsked += 1
    }

    func lock() {
        unlocked = false
        for w in NSApp.windows where w.title == "Developer" { w.close() }
    }

    /// Control-Option-Shift-Command-D, wherever the app is: in, or out again.
    func watchKeys() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods == [.control, .option, .shift, .command], e.charactersIgnoringModifiers?.lowercased() == "d" else { return e }
            Task { @MainActor in
                let dev = DevMode.shared
                if dev.unlocked { dev.lock() } else { dev.unlock() }
            }
            return nil
        }
    }

    // MARK: What the menu and the window do

    /// Alta's page code (with its Error Logs, if asked), shown in Finder once saved.
    static func saveAltaCode(withLogs: Bool) {
        guard let s = AltaSession.current else { NSSound.beep(); return }
        Task { if let f = await s.savePageCode(withLogs: withLogs) { NSWorkspace.shared.activateFileViewerSelecting([f]) } else { NSSound.beep() } }
    }

    /// Everything about this copy and where it runs, for a bug report.
    static func diagnostics() -> String {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let e = AppModel.shared.engine
        let u = Updater.shared
        var lines = [
            "Simpl for Mac \(AppSession.version), interface \(AppSession.extensionVersion)",
            "macOS \(os), \(ProcessInfo.processInfo.processorCount) cores, \(ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))",
            "App: \(AppPlacement.runningURL.path)\(AppPlacement.isTranslocated ? " (translocated from \(AppPlacement.originalURL.path))" : "")",
            "Development run: \(Updater.isDevelopmentRun)",
            "Data: encrypted (AES-256), its key \(Vault.protection == .keychain ? "in the login Keychain" : "in vault.key itself (the Keychain would not take it)"); sign-in and cookies in the login Keychain", // (1.3.76, Support/Vault.swift)
            "Updates: feed \(u.feedURL.absoluteString), paused \(u.paused), put back from \(u.rolledBackFrom ?? "none"), state \(Self.describe(u.state)), last check \(u.lastCheck.map { $0.formatted(date: .abbreviated, time: .standard) } ?? "never")",
        ]
        if let e {
            lines.append("School: \(e.host) (\(e.lmsName)), phase \(e.phase), data version \(e.dataVersion), counts live \(e.countsLive), courses \(e.courses.count), groups \(e.groups.count)")
            lines.append("Where: \(e.nav.current.place)\(e.nav.current.path.isEmpty ? "" : " › \(e.nav.current.path.count) pushed")")
        }
        if let a = AltaSession.current {
            lines.append("Alta: \(a.focusState.isEmpty ? "opening" : a.focusState), shown \(a.pageShown), panels \(a.panels.count), graphs \(a.pics.count), \(a.errorLogs.count) error logs")
        }
        return lines.joined(separator: "\n")
    }

    static func describe(_ s: Updater.State) -> String {
        switch s {
        case .idle: return "idle"
        case .checking: return "checking"
        case .upToDate: return "up to date"
        case .available(let r): return "\(r.version) available\(r.critical ? " (Critical Update)" : r.beta ? " (beta)" : "")"
        case .downloading(let f): return "downloading \(Int(f * 100))%"
        case .installing: return "installing"
        case .failed(let why): return "failed: \(why)"
        }
    }
}

/// The Developer menu, under the Simpl menu while developer mode is on (under Simpl ▸ Developer Mode, 1.3.241).
struct DeveloperMenu: View {
    @ObservedObject var dev: DevMode
    let engine: Engine?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Menu("Developer") {
            Button("Developer Window…") { openWindow(id: "developer") }
                .keyboardShortcut("d", modifiers: [.command, .option, .shift])
            Divider()
            Button("Save Alta Page Code") { DevMode.saveAltaCode(withLogs: false) }
            Button("Save Alta Page Code with Error Logs") { DevMode.saveAltaCode(withLogs: true) }
            Divider()
            Button("Refresh Data") { engine?.refresh() }.disabled(engine == nil)
            Button("Reload \(engine?.lmsName ?? "School") Page") { engine?.reload() }.disabled(engine == nil)
            Button("Check for Updates Now") { Updater.shared.check() }
            Button("Copy Diagnostics") { copyToPasteboard(DevMode.diagnostics()) }
            // (1.3.241: left by Simpl ▸ Developer Mode, the checkmark over this menu — Shell/Commands.swift)
        }
    }
}

// MARK: - The Developer window

struct DeveloperView: View {
    @EnvironmentObject private var model: AppModel
    /// (1.3.134: -SimplDevPage logs opens on a page of its own, for the pictures)
    @State private var page: Page? = UserDefaults.standard.string(forKey: "SimplDevPage").flatMap(Page.init(rawValue:)) ?? .overview

    enum Page: String, CaseIterable, Identifiable {
        case overview, logs, crashes, system, stats, updates, engine, popups, interface, preferences // (1.3.109: logs, system, stats; 1.3.146: crashes)
        var id: String { rawValue }
        var title: String {
            switch self {
            case .overview: return "Overview"
            case .logs: return "Logs"
            case .crashes: return "Crashes"
            case .system: return "System"
            case .stats: return "Stats"
            case .updates: return "Updates"
            case .engine: return "Engine"
            case .popups: return "Knewton Alta"
            case .interface: return "Interface"
            case .preferences: return "Preferences"
            }
        }
        var symbol: String {
            switch self {
            case .overview: return "info.circle"
            case .logs: return "text.alignleft"
            case .crashes: return "exclamationmark.octagon"
            case .system: return "gauge.with.dots.needle.33percent"
            case .stats: return "chart.bar.xaxis"
            case .updates: return "arrow.down.circle"
            case .engine: return "terminal"
            case .popups: return "brain.head.profile"
            case .interface: return "macwindow"
            case .preferences: return "list.bullet.rectangle"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { p in
                Label(p.title, systemImage: p.symbol).tag(p)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            Group {
                switch page ?? .overview {
                case .overview: DevOverview()
                case .logs: DevLogsPage()
                case .crashes: DevCrashesPage()
                case .system: DevSystemPage()
                case .stats: DevStatsPage()
                case .updates: DevUpdates(engine: model.engine)
                case .engine: DevEngine(engine: model.engine)
                case .popups: DevPopups()
                case .interface: DevInterface(engine: model.engine)
                case .preferences: DevDefaults()
                }
            }
            .navigationTitle("Developer") // (the title DevMode.lock() finds it by)
            .navigationSubtitle((page ?? .overview).title)
        }
        .frame(minWidth: 760, minHeight: 520)
    }
}

private struct DevOverview: View {
    @State private var text = DevMode.diagnostics()
    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("This copy") {
                LabeledContent("Version", value: AppSession.version)
                LabeledContent("Interface", value: AppSession.extensionVersion)
                LabeledContent("Bundle", value: Bundle.main.bundleIdentifier ?? "?")
                LabeledContent("Development run", value: Updater.isDevelopmentRun ? "Yes" : "No")
                // (1.3.210) where this Mac's updates come from: everyone's feed, or the test channel's (Updates ▸ Test builds)
                LabeledContent("Updates from", value: TestChannel.channel != nil ? "The test channel" : "Everyone's feed")
                LabeledContent("Translocated", value: AppPlacement.isTranslocated ? "Yes" : "No")
                // (1.3.146) the newest crash kept (Crashes has them all)
                LabeledContent("Last crash", value: CrashLog.all().first.map { "\($0.at.formatted(date: .abbreviated, time: .shortened)) — \($0.title)" } ?? "None kept")
            }
            Section("Diagnostics") {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Button("Copy") { copyToPasteboard(text) }
                    Button("Show App in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppPlacement.runningURL]) }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(tick) { _ in text = DevMode.diagnostics() }
    }
}

private struct DevUpdates: View {
    let engine: Engine?
    @ObservedObject private var u = Updater.shared
    @ObservedObject private var rehearsal = UpdateRehearsal.shared
    @AppStorage("SimplUpdateFeedOverride") private var feed = ""
    // (1.3.189) an update played through, as from any earlier version (UpdateRehearsal)
    @State private var from = MacWhatsNew.older.first ?? ""
    @State private var critical = false
    @State private var restart = true
    // (1.3.209) the test channel (TestChannel, Updater.swift)
    @State private var testCode = ""
    @State private var testJoined = TestChannel.channel != nil
    @State private var testNote: String?
    @State private var testFeed = ""

    var body: some View {
        Form {
            Section {
                LabeledContent("Channel", value: testJoined ? "Test builds" : "Everyone's")
                    .foregroundStyle(testJoined ? Color.orange : Color.primary)
                if testJoined {
                    if !testFeed.isEmpty { LabeledContent("Test feed", value: testFeed) }
                    Button("Leave the Test Channel") {
                        TestChannel.leave()
                        testJoined = false
                        testFeed = ""
                        testNote = "Left. A test build this Mac is on stays until a newer version comes out."
                        u.check()
                    }
                } else {
                    HStack {
                        SecureField("Code", text: $testCode)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { joinTest() }
                        Button("Join") { joinTest() }
                            .disabled(testCode.isEmpty)
                    }
                }
                if let note = testNote {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Test builds")
            } footer: {
                Text("Test builds come only to Macs that joined with the code. The code is never kept: the app checks it against a one-way hash, and keeps the channel's key sealed in Simpl's vault, in your Keychain.")
            }
            .task(id: testJoined) {
                guard testJoined, let p = await TestChannel.peek() else { return }
                testFeed = p.test ? "\(p.version) (test build)" : "\(p.version) (no test build newer)"
            }
            // (1.3.241) the canary channel: builds before the betas, for this Mac alone — found here and nowhere else
            Section {
                Toggle("Get canary updates", isOn: $u.canary)
            } header: {
                Text("Canary")
            } footer: {
                Text("Builds published before the betas, as soon as they are made. They may not work. Turned off, Simpl stays on a canary it has until a newer beta or release comes.")
            }
            Section {
                LabeledContent("State", value: DevMode.describe(u.state))
                LabeledContent("Last check", value: u.lastCheck.map { $0.formatted(date: .abbreviated, time: .standard) } ?? "never")
                LabeledContent("Feed", value: u.feedURL.absoluteString)
                if let held = u.heldBack { LabeledContent("Held back", value: held) }
                // (1.3.86) a version put back: the version it replaced, and any up to it, wait for Install Now
                if let from = u.rolledBackFrom { LabeledContent("Put back from", value: from) }
            }
            Section {
                Toggle("Pause updates", isOn: $u.paused)
            } footer: {
                Text("Paused: no hourly check acts and nothing installs by itself — for testing; otherwise updates always install by themselves. A Critical Update still installs at once — nothing here holds one back, only a quiz under way.")
            }
            Section {
                TextField("Feed address (empty: the site's)", text: $feed)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Use Stable Feed") { feed = Updater.stableFeed.absoluteString }
                    Button("Use Beta Feed") { feed = Updater.betaFeed.absoluteString }
                    Button("Use Canary Feed") { feed = Updater.canaryFeed.absoluteString }
                    Button("Clear") { feed = "" }
                }
            } header: {
                Text("Update feed")
            }
            Section {
                HStack {
                    Button("Check Now") { u.check() }
                    Button("Install Now") { u.install() }
                        .disabled({ if case .available = u.state { return false }; return true }())
                    Button("Forget Last Check") { UserDefaults.standard.removeObject(forKey: "lastUpdateCheck") }
                }
            }
            Section {
                Picker("From version", selection: $from) {
                    ForEach(MacWhatsNew.older, id: \.self) { Text($0).tag($0) }
                }
                Toggle("As a Critical Update", isOn: $critical)
                Toggle("Restart Simpl, as an update does", isOn: $restart)
                HStack {
                    Text(stepText).foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                    // (1.4.10) the window an update shows while Simpl is away, played over this copy, which stays
                    Button("Preview Update Window") { UpdateWindow.show(for: AppPlacement.runningURL, preview: true) }
                    Button("Simulate Update") { play() }
                        .disabled(rehearsal.step != nil || from.isEmpty)
                }
            } header: {
                Text("Simulate an update")
            } footer: {
                Text(brings)
            }
        }
        .formStyle(.grouped)
    }

    private func joinTest() {
        if let why = TestChannel.join(testCode) {
            testNote = why
            return
        }
        testCode = ""
        testJoined = true
        testNote = "Joined. This Mac now takes test builds; looking for one now."
        u.check()
    }

    private var stepText: String {
        switch rehearsal.step {
        case .downloading(let f)?: return "Downloading \(Int(f * 100))%"
        case .installing?: return restart ? "Installing — Simpl opens again in a moment" : "Installing"
        case nil: return ""
        }
    }

    /// What the update played through brings, in a line.
    private var brings: String {
        let what = "Simpl acts as if it was just updated from that version to this one; nothing is downloaded or installed. Over the window, as for a real update, only a Critical Update shows a notice. With Restart off, the popups come up at once."
        guard !from.isEmpty else { return "This copy has no earlier version to play an update from." }
        let since = MacWhatsNew.since(from)
        guard let newest = since.first, let oldest = since.last else { return what + " Then: nothing new to show." }
        let versions = since.count == 1 ? newest.version : "\(since.count) versions, \(oldest.version) to \(newest.version)"
        return what + (MergedIntro.comesAfter(from) ? " Then: To Do & Calendar's intro, in place of What's New (\(versions))." : " Then: What's New with \(versions).")
    }

    private func play() {
        engine?.hostView.window?.makeKeyAndOrderFront(nil) // (the main window in front: its notice and its popups are what is played)
        rehearsal.play(from: from, critical: critical, restart: restart, engine: engine)
    }
}

/// (1.3.189) An update played through from Developer ▸ Updates, as from any earlier version to this one, with what a
/// student sees: the download (its progress on that page — over the window, nothing for an update that comes by itself,
/// and a Critical Update's notice with its progress when it is one), Simpl quitting and opening again as an update opens
/// it, and what that version brings: What's New with every version since it, or (from before 1.3.182) To Do & Calendar's
/// intro in its place. Nothing is downloaded or installed, and no real update goes in meanwhile. With Restart off, the
/// popups come up at once.
@MainActor
final class UpdateRehearsal: ObservableObject {
    static let shared = UpdateRehearsal()

    enum Step: Equatable {
        case downloading(Double)
        case installing
    }

    /// The step under way (nil: none).
    @Published private(set) var step: Step?
    /// It is played as a Critical Update.
    @Published private(set) var critical = false

    func play(from: String, critical: Bool, restart: Bool, engine: Engine?) {
        guard step == nil else { return }
        self.critical = critical
        NSLog("[Simpl] update rehearsal: from \(from) to \(MacWhatsNew.current)\(critical ? ", a Critical Update" : "")\(restart ? "" : ", in place")")
        Task { @MainActor in
            for i in 0...40 {
                step = .downloading(Double(i) / 40)
                try? await Task.sleep(nanoseconds: 60_000_000)
            }
            step = .installing
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            MacWhatsNew.pretend(from: from)
            MergedIntro.pretend(from: from)
            if restart {
                NSLog("[Simpl] update rehearsal: quitting, to open again")
                AppPlacement.relaunch(AppPlacement.runningURL, updating: true)
                return
            }
            step = nil
            self.critical = false
            engine?.popupsAfterUpdate()
        }
    }
}

/// The engine as it stands, and a console: any call the page answers, its answer as JSON.
private struct DevEngine: View {
    let engine: Engine?
    @State private var name = "snapshot"
    @State private var args = "{}"
    @State private var answer = ""
    @State private var busy = false
    private static let names = ["snapshot", "courses", "groups", "grades", "todo", "externalTools", "courseGrades", "settings"]

    var body: some View {
        Form {
            if let e = engine {
                Section("Engine") {
                    LabeledContent("School", value: "\(e.host) · \(e.lmsName)")
                    LabeledContent("Phase", value: "\(e.phase)")
                    LabeledContent("Data version", value: "\(e.dataVersion)")
                    LabeledContent("Courses / groups", value: "\(e.courses.count) / \(e.groups.count)")
                    HStack {
                        Button("Refresh Data") { e.refresh() }
                        Button("Reload Page") { e.reload() }
                        Button("Forget Kept Answers") { e.answers.clear() }
                    }
                }
                Section("Console") {
                    HStack {
                        TextField("Call", text: $name).textFieldStyle(.roundedBorder)
                        Menu("Calls") { ForEach(Self.names, id: \.self) { n in Button(n) { name = n } } }
                            .fixedSize()
                    }
                    TextField("Arguments (JSON)", text: $args).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
                    HStack {
                        Button(busy ? "Calling…" : "Call") { run(e) }
                            .keyboardShortcut(.return, modifiers: .command)
                            .disabled(busy || name.isEmpty)
                        Button("Copy Answer") { copyToPasteboard(answer) }.disabled(answer.isEmpty)
                    }
                    ScrollView {
                        Text(answer.isEmpty ? "—" : answer)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 200)
                }
            } else {
                Text("No school is open.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func run(_ e: Engine) {
        let parsed = (try? JSONSerialization.jsonObject(with: Data(args.utf8))) as? [String: Any]
        guard args.trimmingCharacters(in: .whitespaces).isEmpty || parsed != nil else { answer = "The arguments are not a JSON object."; return }
        busy = true
        Task {
            do {
                let text = try await e.callText(name, parsed ?? [:])
                if let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
                   let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]) {
                    answer = String(data: pretty, encoding: .utf8) ?? text
                } else {
                    answer = text
                }
            } catch {
                answer = "Error: \(error.localizedDescription)"
            }
            busy = false
        }
    }
}

/// Knewton Alta's popup: its page code, its state and Error Logs.
private struct DevPopups: View {
    @AppStorage("SimplAltaGraphsLight") private var graphsLight = false
    @State private var now = Date()
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let alta = AltaSession.current
        Form {
            Section("Knewton Alta") {
                if let a = alta {
                    LabeledContent("Assignment", value: a.launch.title)
                    LabeledContent("Page", value: a.focusState.isEmpty ? "opening" : a.focusState)
                    LabeledContent("Shown", value: a.pageShown ? "Yes" : "No (skeleton)")
                    LabeledContent("Panels / graphs / buttons", value: "\(a.panels.count) / \(a.pics.count) / \(a.buttons.count)")
                } else {
                    Text("No Alta assignment is open.").foregroundStyle(.secondary)
                }
                HStack {
                    Button("Save Page Code") { DevMode.saveAltaCode(withLogs: false) }
                    Button("Save with Error Logs") { DevMode.saveAltaCode(withLogs: true) }
                }
                .disabled(alta == nil)
                Toggle("Graphs in light colours (dark mode)", isOn: $graphsLight)
                if let a = alta, !a.errorLogs.isEmpty {
                    ScrollView {
                        Text(a.errorLogText)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 180)
                    HStack {
                        Button("Copy Error Logs") { copyToPasteboard(a.errorLogText) }
                        Button("Clear Error Logs") { a.clearErrorLogs() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(tick) { now = $0 } // (the popups open and close: looked at again each second)
        .id(now.timeIntervalSince1970.rounded())
    }
}

/// The interface's first-run steps, its look and the main window.
private struct DevInterface: View {
    let engine: Engine?
    @State private var look = 0

    var body: some View {
        Form {
            Section("First-run steps") {
                HStack {
                    Button("Show What's New") { engine?.whatsNew = WhatsNewSheetItem(data: MacWhatsNew.recent) }
                    Button("Take the Tour") { MacTour.shared.start() }
                    Button("Open the Setup") { engine?.setup = true }
                }
                .disabled(engine == nil)
                HStack {
                    Button("Reset What's New") { UserDefaults.standard.removeObject(forKey: "macWhatsNewSeen") }
                    Button("Reset the Tour") { UserDefaults.standard.removeObject(forKey: "tour:done") }
                }
            }
            // (1.3.80) the four chemistry tools the Periodic Table was split into: each opened over the main window, the
            // table's tour offered again, and what they keep (ChemPrefs) forgotten
            Section("Chemistry tools") {
                HStack {
                    ForEach(ChemTools.kinds) { k in
                        Button(k.name) { if let engine { ToolsCenter.shared.popUp(k, engine: engine) } }
                    }
                }
                .disabled(engine == nil)
                HStack {
                    Button("Reset Periodic Table Tour") { UserDefaults.standard.removeObject(forKey: "simpl.ptTourSeen") }
                    Button("Forget What They Keep") { ChemPrefs.forgetAll() }
                        .help("The Periodic Table's colouring and last element, the Lewis maker's and the Molecule Builder's molecules, Atoms & Orbitals' element and view, the calculators' last inputs")
                }
            }
            // (tools) the physics tools: each opened over the main window, and what they keep (PhysPrefs) forgotten
            Section("Physics tools") {
                HStack {
                    ForEach(PhysTools.kinds) { k in
                        Button(k.name) { if let engine { ToolsCenter.shared.popUp(k, engine: engine) } }
                    }
                    Button("Forget What They Keep") { PhysPrefs.forgetAll() }
                        .help("Each physics tool's page and the numbers in its fields")
                }
                .disabled(engine == nil)
            }
            // (tools) the study and maths tools: each opened over the main window, and what they keep (StudyPrefs) forgotten
            Section("Study and maths tools") {
                HStack {
                    ForEach([ToolKind.words, .stats, .matrix]) { k in
                        Button(k.name) { if let engine { ToolsCenter.shared.popUp(k, engine: engine) } }
                    }
                }
                .disabled(engine == nil)
                Button("Forget What They Keep") { StudyPrefs.forgetAll() }
                    .help("The Word Counter's text and target, Statistics' page and what is typed on each, the Matrix Calculator's matrices and operation")
            }
            Section("Look") {
                Picker("Appearance (this run)", selection: $look) {
                    Text("System").tag(0)
                    Text("Light").tag(1)
                    Text("Dark").tag(2)
                }
                .pickerStyle(.segmented)
                .onChange(of: look) { _, v in
                    NSApp.appearance = v == 0 ? nil : NSAppearance(named: v == 1 ? .aqua : .darkAqua)
                }
            }
            Section("Main window") {
                HStack {
                    ForEach([(940, 820), (1280, 800), (1440, 900), (1680, 1050)], id: \.0) { s in
                        Button("\(s.0) × \(s.1)") { resize(CGSize(width: s.0, height: s.1)) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func resize(_ size: CGSize) {
        guard let w = engine?.hostView.window else { NSSound.beep(); return }
        var f = w.frame
        f.origin.y += f.height - size.height
        f.size = size
        w.setFrame(f, display: true, animate: true)
    }
}

/// Every preference the app keeps, to read, filter and remove one by one; and where the app keeps its files.
private struct DevDefaults: View {
    @State private var filter = ""
    @State private var rows: [(String, String)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Filter", text: $filter).textFieldStyle(.roundedBorder)
                Button("Reload") { load() }
                Menu("Folders") {
                    Button("Preferences") { reveal(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/\(Bundle.main.bundleIdentifier ?? "").plist")) }
                    Button("Application Support") { reveal(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) }
                    Button("Caches") { reveal(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]) }
                    Button("Temporary Files") { reveal(FileManager.default.temporaryDirectory) }
                }
                .fixedSize()
            }
            let shown = rows.filter { filter.isEmpty || $0.0.localizedCaseInsensitiveContains(filter) || $0.1.localizedCaseInsensitiveContains(filter) }
            List {
                ForEach(shown, id: \.0) { row in
                    let k = row.0, v = row.1
                    HStack(alignment: .top) {
                        Text(k).font(.system(size: 11.5, weight: .semibold, design: .monospaced)).frame(width: 220, alignment: .leading)
                        Text(v).font(.system(size: 11, design: .monospaced)).lineLimit(3).textSelection(.enabled)
                        Spacer(minLength: 4)
                        Button { UserDefaults.standard.removeObject(forKey: k); load() } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help("Remove this preference")
                    }
                }
            }
            Text("\(shown.count) of \(rows.count) preferences. Some take effect only after Simpl is opened again.")
                .font(.sFootnote)
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .onAppear { load() }
    }

    private func load() {
        let all = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        rows = all.keys.sorted().map { k in
            let v = all[k]
            let text: String
            if let d = v as? Data { text = "<\(d.count) bytes>" } else { text = String(describing: v ?? "").replacingOccurrences(of: "\n", with: " ") }
            return (k, String(text.prefix(400)))
        }
    }

    private func reveal(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.activateFileViewerSelecting([url]) } else { NSSound.beep() }
    }
}

/// While a Critical Update installs: a notice over the window — Simpl restarts on it in a moment.
struct CriticalUpdateNotice: View {
    @ObservedObject private var u = Updater.shared
    @ObservedObject private var rehearsal = UpdateRehearsal.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The version the notice is up for: a Critical Update's under way, or (1.3.189) this one, played through as one from
    /// Developer ▸ Updates — (1.3.207) or one going in, its half hour up after a day's wait (`Updater.forcing`).
    private var shown: String? {
        u.criticalNotice ?? (rehearsal.critical && rehearsal.step != nil ? MacWhatsNew.current : nil) ?? forced
    }

    /// (1.3.207) The update going in, its half hour up, while it downloads and goes in.
    private var forced: String? {
        switch u.state {
        case .downloading, .installing: return u.forcing
        default: return nil
        }
    }

    /// How far its download has come, while it downloads.
    private var fraction: Double? {
        if u.criticalNotice != nil || forced != nil {
            if case .downloading(let f) = u.state { return f }
            return nil
        }
        if case .downloading(let f)? = rehearsal.step { return f }
        return nil
    }

    var body: some View {
        ZStack {
            if let v = shown {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(u.criticalNotice == nil && forced != nil ? "Installing an Update" : "Installing a Critical Update").font(.sCallout.weight(.semibold))
                        Text(status(v)).font(.sFootnote).foregroundStyle(.secondary)
                    }
                    if let f = fraction {
                        ProgressView(value: f).frame(width: 90)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassCard(radius: 18)
                .padding(.top, 12)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .top).combined(with: .opacity))
            }
        }
        // (1.3.76: outside the if, as the quiz's banner has it — Updater sets the notice plainly, so the transition
        // never ran and the capsule cut in. It comes down from the top and goes back up; under Reduce Motion it fades)
        .animation(reduceMotion ? Animation.easeInOut(duration: 0.2) : Motion.gentle, value: shown)
    }

    private func status(_ v: String) -> String {
        if u.criticalNotice != nil, case .failed = u.state { return "Simpl \(v) could not be installed yet; it will try again shortly." }
        // (1.3.207: a quiz under way holds it, even a Critical Update)
        if u.criticalNotice != nil, u.heldByQuiz { return "Simpl \(v) — it goes in once your quiz is closed." }
        return "Simpl \(v) — Simpl restarts on it in a moment."
    }
}

/// (1.3.207) An update kept waiting a day by what is open, put to the student over the window: it goes in at its time,
/// half an hour on, whatever is open then — but a quiz, which it waits for. Update Now puts it in now; Later (its ×,
/// Escape) puts this away, and it comes back once, five minutes before. In the window in front of Simpl's alone (`show`).
struct ForcedUpdatePrompt: View {
    let prompt: Updater.ForcePrompt
    @Environment(\.popup) private var popup

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                IconTile(symbol: "arrow.down.circle.fill", color: Theme.accent, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Simpl Needs to Update").font(.sTitle3)
                    Text("Simpl \(prompt.version) is ready").font(.sCallout).foregroundStyle(.secondary)
                }
            }
            Text("It has waited a day for open windows to close. Save your work: when the time is up, Simpl restarts on the new version, whatever is open. A quiz is never interrupted.")
                .font(.sBody)
                .fixedSize(horizontal: false, vertical: true)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Label(Self.left(until: prompt.at, from: context.date), systemImage: "clock")
                    .font(.sCallout.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Later") {
                    Updater.shared.dismissForcePrompt()
                    popup.close()
                }
                .glassButton()
                .keyboardShortcut(.cancelAction)
                Button("Update Now") {
                    popup.close()
                    Updater.shared.installFromPrompt()
                }
                .glassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(22)
        .frame(width: 400)
    }

    /// "Updates in 29:41", counting down.
    static func left(until at: Date, from now: Date) -> String {
        let s = max(0, Int(at.timeIntervalSince(now).rounded(.up)))
        return s == 0 ? "Updating now" : "Updates in \(s / 60):\(String(format: "%02d", s % 60))"
    }

    static let key = "forceupdate"

    /// The prompt put up over the window `engine` is in when that is the window in front of Simpl's own (one prompt,
    /// not one a window) — tried again a moment on while the window is still coming up — or taken down (nil).
    @MainActor
    static func show(_ prompt: Updater.ForcePrompt?, over engine: Engine, tries: Int = 8) {
        guard let prompt else {
            engine.popups.close(key)
            return
        }
        guard let window = engine.hostView.window, window === front else {
            if engine.hostView.window == nil, tries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    guard Updater.shared.forcePrompt == prompt else { return }
                    show(prompt, over: engine, tries: tries - 1)
                }
            }
            return
        }
        NSLog("[Simpl] update: the prompt is up (%@)", prompt.version)
        engine.popups.present(key, title: "Update Simpl", onClose: { Updater.shared.dismissForcePrompt() }) {
            ForcedUpdatePrompt(prompt: prompt)
        }
    }

    /// The window in front of those that show Simpl (each holds an engine's view), on screen or in the Dock.
    @MainActor
    private static var front: NSWindow? {
        NSApp.orderedWindows.first { w in (w.isVisible || w.isMiniaturized) && hasEngine(w.contentView) }
    }

    @MainActor
    private static func hasEngine(_ view: NSView?) -> Bool {
        guard let view else { return false }
        if view is EngineView { return true }
        return view.subviews.contains { hasEngine($0) }
    }
}
